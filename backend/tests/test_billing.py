"""Phase 5: subscriptions, entitlements, payments and platform billing tools.

Every test goes through the real API and the real migrated database. Payments
use the built-in sandbox gateway, whose signed events pass through the same
verification and idempotent processing a real provider's webhooks would.
Time moves by running the billing cycle with a later `now`.
"""

import hashlib
import hmac
import json
import time
from datetime import datetime, timedelta, timezone

import httpx
import pytest
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.models import (
    BillingCustomer,
    Invoice,
    Notification,
    PaymentTransaction,
    PaymentWebhookEvent,
    User,
    WorkspaceSubscription,
)
from app.platform import billing, payment_gateways
from app.platform.payment_gateways import (
    GatewayError,
    SandboxGateway,
    StripeGateway,
    WebhookVerificationError,
)
from tests.conftest import Actor, accept, create_workspace, invite, membership, onboard

pytestmark = pytest.mark.billing

UTC = timezone.utc


# ------------------------------------------------------------------ helpers


@pytest.fixture
def db(engine):
    session = Session(bind=engine, expire_on_commit=False)
    yield session
    session.close()


def cycle(db: Session, now: datetime) -> dict:
    result = billing.run_billing_cycle(db, now)
    db.commit()
    return result


def sub_of(db: Session, ws_id: str) -> WorkspaceSubscription:
    db.expire_all()
    return db.scalar(select(WorkspaceSubscription).where(WorkspaceSubscription.workspace_id == ws_id))


def as_utc(v: datetime) -> datetime:
    return v if v.tzinfo else v.replace(tzinfo=UTC)


def iso(v: str) -> datetime:
    return datetime.fromisoformat(v)


def new_solo(actor, uid="coach", name="Casey Coach"):
    person = actor(uid, name)
    onboard(person, "personal_trainer")
    ws = create_workspace(person, "solo", f"{name} Training")
    return person, ws


def new_gym(actor, uid="gymowner", name="Gina Owner"):
    person = actor(uid, name)
    onboard(person, "gym_owner")
    ws = create_workspace(person, "gym", f"{name} Gym")
    return person, ws


def trial(person, ws, plan, interval="month"):
    r = person.post(f"/workspaces/{ws['id']}/billing/trial", {"plan_code": plan, "interval": interval})
    assert r.status_code == 201, r.text
    return r.json()


def checkout(person, ws, plan, interval="month"):
    r = person.post(f"/workspaces/{ws['id']}/billing/checkout", {"plan_code": plan, "interval": interval})
    assert r.status_code == 201, r.text
    return r.json()


def pay(person, ws, tx, outcome="succeed"):
    r = person.post(f"/workspaces/{ws['id']}/billing/sandbox/{tx['id']}/complete", {"outcome": outcome})
    assert r.status_code == 200, r.text
    return r.json()


def subscribe(person, ws, plan, outcome="succeed", interval="month"):
    tx = checkout(person, ws, plan, interval)
    return pay(person, ws, tx, outcome)


def bill(person, ws):
    r = person.get(f"/workspaces/{ws['id']}/billing")
    assert r.status_code == 200, r.text
    return r.json()


def make_admin(db: Session, person: Actor) -> None:
    person.me()  # make sure the user row exists
    user = db.scalar(select(User).where(User.email == person.email))
    user.is_platform_admin = True
    db.commit()


def set_limit(admin: Actor, plan: str, **limits):
    r = admin.patch(f"/admin/plans/{plan}", {"limits": limits})
    assert r.status_code == 200, r.text


def detail(r) -> dict:
    return r.json()["detail"]


def client_joins(owner, ws, person):
    accept(person, invite(owner, ws["id"], person.email, "client")["id"])


def owner_notifications(db: Session, person: Actor, kind: str) -> int:
    user = db.scalar(select(User).where(User.email == person.email))
    return db.scalar(select(func.count()).select_from(Notification).where(
        Notification.user_id == user.id, Notification.kind == kind)) or 0


# ============================================================ A. registration


def test_trainer_selects_plan_and_starts_trial(actor):
    coach, ws = new_solo(actor)

    # A new workspace has no plan yet: reading works, creating does not.
    b = bill(coach, ws)
    assert b["subscription"] is None and b["trial"]["eligible"] is True
    assert b["entitlements"]["access"] == "none"
    r = coach.post(f"/workspaces/{ws['id']}/invitations", {"email": "c1@example.com", "role": "client"})
    assert r.status_code == 402 and detail(r)["code"] == "subscription_required"

    plans = coach.get("/billing/plans?segment=trainer").json()
    assert [(p["code"], p["monthly_price_cents"]) for p in plans["plans"]] == [
        ("trainer_solo", 4900), ("trainer_pro", 8900), ("trainer_pro_plus", 12900)]
    assert plans["plans"][0]["limits"] == {"max_clients": 10, "max_trainers": 1, "max_branches": 1}
    assert plans["trial"]["days"] == 14

    out = trial(coach, ws, "trainer_solo")
    sub = out["subscription"]
    assert sub["status"] == "trialing" and sub["plan"]["code"] == "trainer_solo"
    assert 13.9 < (iso(sub["trial_ends_at"]) - iso(sub["trial_started_at"])).total_seconds() / 86400 < 14.1
    assert out["entitlements"]["access"] == "full"
    r = coach.post(f"/workspaces/{ws['id']}/invitations", {"email": "c1@example.com", "role": "client"})
    assert r.status_code == 201, r.text


def test_gym_owner_selects_gym_plan(actor):
    owner, ws = new_gym(actor)
    r = owner.post(f"/workspaces/{ws['id']}/billing/trial", {"plan_code": "trainer_pro"})
    assert r.status_code == 422 and detail(r)["code"] == "wrong_segment"
    out = trial(owner, ws, "gym_growth", "year")
    assert out["subscription"]["plan"]["code"] == "gym_growth"
    assert out["subscription"]["interval"] == "year"
    assert "attendance_tracking" in out["entitlements"]["features"]
    # Trainers can be invited now that the gym has a plan.
    t = actor("t1", "Tara Trainer")
    accept(t, invite(owner, ws["id"], t.email, "trainer")["id"])


def test_one_trial_per_person_even_with_email_tricks(actor, client):
    first = Actor(client, "alice", "Alice")
    first.email = "a.lice+gym@gmail.com"
    first.headers = {"X-Test-User": f"alice|{first.email}|Alice"}
    onboard(first, "gym_owner")
    ws1 = create_workspace(first, "gym", "Alice Gym")
    trial(first, ws1, "gym_starter")

    # Same person, second gym: no second trial.
    ws2 = create_workspace(first, "gym", "Alice Gym Two")
    r = first.post(f"/workspaces/{ws2['id']}/billing/trial", {"plan_code": "gym_starter"})
    assert r.status_code == 409 and detail(r)["code"] == "trial_not_available"

    # A new account with the same Gmail address written differently.
    second = Actor(client, "alice2", "Alice Again")
    second.email = "alice@gmail.com"
    second.headers = {"X-Test-User": f"alice2|{second.email}|Alice Again"}
    onboard(second, "gym_owner")
    ws3 = create_workspace(second, "gym", "Alice Gym Three")
    assert bill(second, ws3)["trial"]["eligible"] is False
    r = second.post(f"/workspaces/{ws3['id']}/billing/trial", {"plan_code": "gym_starter"})
    assert r.status_code == 409
    # They can still subscribe by paying.
    assert subscribe(second, ws3, "gym_starter")["status"] == "succeeded"


def test_payment_during_trial_activates_and_keeps_trial_days(actor, db):
    coach, ws = new_solo(actor)
    t = trial(coach, ws, "trainer_solo")["subscription"]
    tx = checkout(coach, ws, "trainer_pro")
    assert tx["status"] == "pending" and tx["amount_cents"] == 8900
    assert tx["checkout_url"].startswith("sandbox://checkout/")
    # Opening checkout changes nothing until the provider confirms.
    assert bill(coach, ws)["subscription"]["status"] == "trialing"

    assert pay(coach, ws, tx)["status"] == "succeeded"
    sub = bill(coach, ws)["subscription"]
    assert sub["status"] == "active" and sub["plan"]["code"] == "trainer_pro"
    trial_end = iso(t["trial_ends_at"])
    assert iso(sub["current_period_end"]) > trial_end + timedelta(days=27)
    assert sub["next_billing_at"] == sub["current_period_end"]
    invoices = coach.get(f"/workspaces/{ws['id']}/billing/invoices").json()
    assert len(invoices) == 1 and invoices[0]["amount_cents"] == 8900
    inv = coach.get(f"/workspaces/{ws['id']}/billing/invoices/{invoices[0]['id']}").json()
    assert inv["billed_to_email"] == coach.email and inv["seller"] == "CoachRing"
    assert owner_notifications(db, coach, "payment_succeeded") == 1


def test_trial_length_and_availability_are_configurable(actor, db):
    admin = actor("root", "Root Admin")
    make_admin(db, admin)
    r = admin.put("/admin/billing/settings", {"trial": {"enabled": True, "days": 30}})
    assert r.status_code == 200 and r.json()["trial"]["days"] == 30
    coach, ws = new_solo(actor)
    sub = trial(coach, ws, "trainer_solo")["subscription"]
    assert 29.9 < (iso(sub["trial_ends_at"]) - iso(sub["trial_started_at"])).days + 0.5 < 30.6

    admin.put("/admin/billing/settings", {"trial": {"enabled": False, "days": 30}})
    _, ws2 = new_gym(actor)
    owner2 = actor("gymowner")
    r = owner2.post(f"/workspaces/{ws2['id']}/billing/trial", {"plan_code": "gym_starter"})
    assert r.status_code == 409 and "not available" in detail(r)["message"]
    r = admin.put("/admin/billing/settings", {"grace": {"days": -1}})
    assert r.status_code == 422


# ===================================================== B. subscription management


def test_upgrade_charges_prorated_difference_then_switches(actor, db):
    coach, ws = new_solo(actor)
    subscribe(coach, ws, "trainer_solo")
    r = coach.post(f"/workspaces/{ws['id']}/billing/change-plan", {"plan_code": "trainer_pro"})
    assert r.status_code == 200, r.text
    out = r.json()
    assert out["effective"] == "after_payment"
    tx = out["transaction"]
    assert tx["kind"] == "upgrade" and 3800 <= tx["amount_cents"] <= 4000  # nearly a full month of RM40
    assert bill(coach, ws)["subscription"]["plan"]["code"] == "trainer_solo"  # not before payment
    period_end = bill(coach, ws)["subscription"]["current_period_end"]

    pay(coach, ws, tx)
    sub = bill(coach, ws)["subscription"]
    assert sub["plan"]["code"] == "trainer_pro" and sub["current_period_end"] == period_end
    kinds = [p["kind"] for p in coach.get(f"/workspaces/{ws['id']}/billing/payments").json()]
    assert kinds == ["upgrade", "initial"]


def test_downgrade_waits_for_period_end_and_keeps_records(actor, db):
    admin = actor("root", "Root Admin")
    make_admin(db, admin)
    set_limit(admin, "trainer_solo", max_clients=2)
    coach, ws = new_solo(actor)
    subscribe(coach, ws, "trainer_pro")
    for i in range(3):
        client_joins(coach, ws, actor(f"cl{i}", f"Client {i}"))

    r = coach.post(f"/workspaces/{ws['id']}/billing/change-plan", {"plan_code": "trainer_solo"})
    out = r.json()
    assert out["effective"] == "period_end"
    assert out["over_limits"] == [{"limit": "max_clients", "label": "Clients", "used": 3, "allowed": 2}]
    sub = out["billing"]["subscription"]
    assert sub["plan"]["code"] == "trainer_pro" and sub["scheduled_change"]["plan_code"] == "trainer_solo"
    assert sub["next_billing_amount_cents"] == 4900

    end = as_utc(sub_of(db, ws["id"]).current_period_end)
    cycle(db, end + timedelta(minutes=1))
    s = sub_of(db, ws["id"])
    assert s.plan.code == "trainer_solo" and s.status == "active"
    renewal = db.scalar(select(PaymentTransaction).where(
        PaymentTransaction.subscription_id == s.id, PaymentTransaction.kind == "renewal"))
    assert renewal.amount_cents == 4900 and renewal.status == "succeeded"

    # Nothing was deleted; adding more is blocked until usage is under the limit.
    assert len(coach.get(f"/workspaces/{ws['id']}/clients").json()) == 3
    r = coach.post(f"/workspaces/{ws['id']}/invitations", {"email": "x@example.com", "role": "client"})
    assert r.status_code == 409 and detail(r)["code"] == "plan_limit_reached" and detail(r)["upgrade"]
    ent = coach.get(f"/workspaces/{ws['id']}/entitlements").json()
    assert ent["over_limits"][0]["used"] == 3
    members = coach.get(f"/workspaces/{ws['id']}/members?role=client").json()
    for m in members[:2]:  # removing usage is always allowed
        assert coach.delete(f"/workspaces/{ws['id']}/members/{m['member_id']}").status_code == 204
    r = coach.post(f"/workspaces/{ws['id']}/invitations", {"email": "x@example.com", "role": "client"})
    assert r.status_code == 201


def test_cancel_keeps_access_until_period_end_then_expires(actor, db):
    coach, ws = new_solo(actor)
    subscribe(coach, ws, "trainer_solo")
    client_joins(coach, ws, actor("dina", "Dina Client"))
    r = coach.post(f"/workspaces/{ws['id']}/billing/cancel", {"reason": "Taking a break"})
    sub = r.json()["subscription"]
    assert sub["status"] == "cancelled" and sub["access_until"] == sub["current_period_end"]
    assert r.json()["entitlements"]["access"] == "full"
    assert sub["next_billing_at"] is None
    # Resume before the end.
    assert coach.post(f"/workspaces/{ws['id']}/billing/resume").json()["subscription"]["status"] == "active"
    coach.post(f"/workspaces/{ws['id']}/billing/cancel", {})

    end = as_utc(sub_of(db, ws["id"]).current_period_end)
    cycle(db, end + timedelta(seconds=1))
    assert sub_of(db, ws["id"]).status == "expired"
    # No renewal was charged for a cancelled subscription.
    assert db.scalar(select(func.count()).select_from(PaymentTransaction).where(
        PaymentTransaction.kind == "renewal")) == 0
    # Read-only, data kept.
    assert len(coach.get(f"/workspaces/{ws['id']}/clients").json()) == 1
    r = coach.post(f"/workspaces/{ws['id']}/invitations", {"email": "n@example.com", "role": "client"})
    assert r.status_code == 402 and detail(r)["code"] == "subscription_inactive"
    # Coming back: choose a plan and pay.
    subscribe(coach, ws, "trainer_pro")
    assert bill(coach, ws)["subscription"]["status"] == "active"
    assert coach.post(f"/workspaces/{ws['id']}/invitations",
                      {"email": "n@example.com", "role": "client"}).status_code == 201


def test_renewal_charges_saved_card(actor, db):
    coach, ws = new_solo(actor)
    subscribe(coach, ws, "trainer_solo", interval="year")
    s = sub_of(db, ws["id"])
    end = as_utc(s.current_period_end)
    assert 364 <= (end - as_utc(s.current_period_start)).days <= 366
    assert s.plan.annual_price_cents == 49000

    cycle(db, end + timedelta(minutes=5))
    s = sub_of(db, ws["id"])
    assert s.status == "active" and as_utc(s.current_period_start) == end
    assert 364 <= (as_utc(s.current_period_end) - end).days <= 366
    assert db.scalar(select(func.count()).select_from(Invoice)) == 2
    # Running the cycle again does nothing more.
    cycle(db, end + timedelta(minutes=10))
    assert db.scalar(select(func.count()).select_from(Invoice)) == 2


def test_failed_renewal_grace_retries_then_suspension_then_recovery(actor, db):
    coach, ws = new_solo(actor)
    subscribe(coach, ws, "trainer_solo", outcome="succeed_then_decline")
    end = as_utc(sub_of(db, ws["id"]).current_period_end)

    cycle(db, end + timedelta(minutes=1))
    s = sub_of(db, ws["id"])
    assert s.status == "past_due"
    assert as_utc(s.grace_ends_at) == as_utc(s.past_due_since) + timedelta(days=7)
    assert as_utc(s.next_retry_at) == as_utc(s.past_due_since) + timedelta(days=1)
    assert owner_notifications(db, coach, "payment_failed") == 1
    # Still full access inside the grace period.
    b = bill(coach, ws)
    assert b["entitlements"]["access"] == "full" and b["subscription"]["grace_ends_at"]
    assert coach.post(f"/workspaces/{ws['id']}/invitations",
                      {"email": "g@example.com", "role": "client"}).status_code == 201

    cycle(db, end + timedelta(days=1, minutes=2))  # first retry, declines again
    s = sub_of(db, ws["id"])
    assert s.status == "past_due" and s.retry_count == 1
    assert as_utc(s.next_retry_at) == as_utc(s.past_due_since) + timedelta(days=3)
    failed = db.scalar(select(func.count()).select_from(PaymentTransaction).where(
        PaymentTransaction.kind == "renewal", PaymentTransaction.status == "failed"))
    assert failed == 2

    cycle(db, end + timedelta(days=8))  # grace over
    s = sub_of(db, ws["id"])
    assert s.status == "suspended" and s.next_retry_at is None
    assert owner_notifications(db, coach, "subscription_suspended") == 1
    r = coach.post(f"/workspaces/{ws['id']}/invitations", {"email": "h@example.com", "role": "client"})
    assert r.status_code == 402 and detail(r)["code"] == "subscription_inactive"
    assert coach.get(f"/workspaces/{ws['id']}/clients").status_code == 200  # still readable

    # Paying again reactivates immediately.
    tx = checkout(coach, ws, "trainer_solo")
    assert tx["kind"] == "reactivation"
    pay(coach, ws, tx)
    assert bill(coach, ws)["subscription"]["status"] == "active"
    assert coach.post(f"/workspaces/{ws['id']}/invitations",
                      {"email": "h@example.com", "role": "client"}).status_code == 201


def test_suspended_expires_after_retention_period(actor, db):
    coach, ws = new_solo(actor)
    subscribe(coach, ws, "trainer_solo", outcome="succeed_then_decline")
    end = as_utc(sub_of(db, ws["id"]).current_period_end)
    cycle(db, end + timedelta(minutes=1))
    cycle(db, end + timedelta(days=8))
    assert sub_of(db, ws["id"]).status == "suspended"
    cycle(db, end + timedelta(days=8 + 29))
    assert sub_of(db, ws["id"]).status == "suspended"
    cycle(db, end + timedelta(days=8 + 31))
    assert sub_of(db, ws["id"]).status == "expired"


def test_trial_reminders_and_expiration(actor, db):
    coach, ws = new_solo(actor)
    trial(coach, ws, "trainer_pro")
    end = as_utc(sub_of(db, ws["id"]).trial_ends_at)
    assert cycle(db, end - timedelta(days=5))["trial_reminders"] == 0
    assert cycle(db, end - timedelta(days=3))["trial_reminders"] == 1
    assert cycle(db, end - timedelta(days=2, hours=12))["trial_reminders"] == 0  # once only
    assert cycle(db, end - timedelta(hours=20))["trial_reminders"] == 1  # the 1-day reminder
    assert owner_notifications(db, coach, "trial_ending") == 2

    assert cycle(db, end + timedelta(seconds=1))["trials_expired"] == 1
    assert sub_of(db, ws["id"]).status == "expired"
    assert owner_notifications(db, coach, "trial_ended") == 1


def test_access_ends_at_trial_end_even_before_the_cycle_runs(actor, db):
    coach, ws = new_solo(actor)
    trial(coach, ws, "trainer_pro")
    s = sub_of(db, ws["id"])
    s.trial_ends_at = datetime.now(UTC) - timedelta(minutes=1)
    db.commit()
    r = coach.post(f"/workspaces/{ws['id']}/invitations", {"email": "c@example.com", "role": "client"})
    assert r.status_code == 402 and detail(r)["reason"] == "trial_ended"


# ============================================================ C. usage limits


def test_trainer_client_limit_counts_pending_and_blocks_acceptance(actor, db):
    admin = actor("root", "Root Admin")
    make_admin(db, admin)
    set_limit(admin, "trainer_solo", max_clients=2)
    coach, ws = new_solo(actor)
    trial(coach, ws, "trainer_solo")
    a, b = actor("ca", "Client A"), actor("cb", "Client B")
    inv_a = invite(coach, ws["id"], a.email, "client")
    inv_b = invite(coach, ws["id"], b.email, "client")
    r = coach.post(f"/workspaces/{ws['id']}/invitations", {"email": "c3@example.com", "role": "client"})
    assert r.status_code == 409
    d = detail(r)
    assert d["code"] == "plan_limit_reached" and d["limit"] == "max_clients" and d["allowed"] == 2
    assert d["upgrade"] is True and "Upgrade" in d["message"]

    set_limit(admin, "trainer_solo", max_clients=1)  # limit lowered while invitations were out
    accept(a, inv_a["id"])
    r = b.post(f"/me/invitations/{inv_b['id']}/accept")
    assert r.status_code == 409 and detail(r)["upgrade"] is False
    assert "Casey Coach Training" in detail(r)["message"]


def test_gym_trainer_limit(actor):
    owner, ws = new_gym(actor)
    trial(owner, ws, "gym_starter")  # 3 trainers
    for i in range(3):
        t = actor(f"tr{i}", f"Trainer {i}")
        accept(t, invite(owner, ws["id"], t.email, "trainer")["id"])
    r = owner.post(f"/workspaces/{ws['id']}/invitations", {"email": "t4@example.com", "role": "trainer"})
    assert r.status_code == 409 and detail(r)["limit"] == "max_trainers"
    ent = owner.get(f"/workspaces/{ws['id']}/entitlements").json()
    assert ent["usage"]["trainers"] == 3 and ent["limits"]["max_trainers"] == 3


def test_gym_client_limit_on_request_approval(actor, db):
    admin = actor("root", "Root Admin")
    make_admin(db, admin)
    set_limit(admin, "gym_starter", max_clients=1)
    owner, ws = new_gym(actor)
    trial(owner, ws, "gym_starter")
    t = actor("tr", "Tom Trainer")
    accept(t, invite(owner, ws["id"], t.email, "trainer")["id"])
    code = membership(t.me(), ws["id"], "trainer")["trainer_code"]
    requests = []
    for uid in ("p1", "p2"):
        person = actor(uid, uid.upper())
        r = person.post("/connections", {"trainer_code": code})
        assert r.status_code == 201, r.text
        requests.append(r.json()["id"])
    assert t.post(f"/workspaces/{ws['id']}/connection-requests/{requests[0]}/approve").status_code == 200
    r = t.post(f"/workspaces/{ws['id']}/connection-requests/{requests[1]}/approve")
    assert r.status_code == 409 and detail(r)["code"] == "plan_limit_reached"
    assert detail(r)["upgrade"] is False  # a trainer cannot upgrade the gym's plan


def test_branch_limits_come_from_the_plan(actor, db):
    owner, ws = new_gym(actor)
    trial(owner, ws, "gym_starter")
    assert owner.get(f"/workspaces/{ws['id']}/entitlements").json()["limits"]["max_branches"] == 1
    workspace = sub_of(db, ws["id"]).workspace
    billing.check_limit(db, workspace, "max_branches", adding=0)  # the main branch fits
    with pytest.raises(Exception) as err:
        billing.check_limit(db, workspace, "max_branches")  # a second branch does not
    assert err.value.detail["code"] == "plan_limit_reached"

    owner.post(f"/workspaces/{ws['id']}/billing/change-plan", {"plan_code": "gym_enterprise"})
    db.expire_all()
    billing.check_limit(db, workspace, "max_branches", adding=4)  # enterprise: 5 branches
    with pytest.raises(Exception):
        billing.check_limit(db, workspace, "max_branches", adding=5)


def test_feature_restrictions_follow_the_plan(actor, db):
    coach, ws = new_solo(actor)
    trial(coach, ws, "trainer_solo")
    dina = actor("dina", "Dina Client")
    client_joins(coach, ws, dina)
    cid = membership(dina.me(), ws["id"], "client")["member_id"]
    base = f"/workspaces/{ws['id']}/clients/{cid}/progress"

    # Basic progression is in Solo.
    r = coach.post(f"{base}/measurements", {"measured_on": "2026-12-01", "weight_kg": 80})
    assert r.status_code == 201, r.text
    # Photos and strength analytics are not.
    dina.put(f"{base}/consent", {"granted": True})
    r = dina.post(f"{base}/photos", {"view": "front", "taken_on": "2026-12-01", "image_base64": "AAAA"})
    assert r.status_code == 403 and detail(r)["code"] == "feature_not_in_plan"
    assert detail(r)["upgrade"] is False  # the client cannot upgrade the trainer's plan
    r = coach.get(f"{base}/exercises/anything")
    assert r.status_code == 403 and detail(r)["feature"] == "advanced_analytics"
    assert detail(r)["upgrade"] is True
    r = coach.post(f"/workspaces/{ws['id']}/training-sessions/none/missed")
    assert r.status_code == 403 and detail(r)["feature"] == "attendance_tracking"

    # Upgrading during the trial unlocks them at once.
    coach.post(f"/workspaces/{ws['id']}/billing/change-plan", {"plan_code": "trainer_pro"})
    r = dina.post(f"{base}/photos", {"view": "front", "taken_on": "2026-12-01", "image_base64": "AAAA"})
    assert r.status_code != 403 or detail(r)["code"] != "feature_not_in_plan"
    assert coach.get(f"{base}/exercises/anything").status_code != 403


def test_gym_analytics_needs_growth(actor):
    owner, ws = new_gym(actor)
    trial(owner, ws, "gym_starter")
    r = owner.get(f"/workspaces/{ws['id']}/progress-analytics")
    assert r.status_code == 403 and detail(r)["feature"] == "advanced_analytics"
    owner.post(f"/workspaces/{ws['id']}/billing/change-plan", {"plan_code": "gym_growth"})
    assert owner.get(f"/workspaces/{ws['id']}/progress-analytics").status_code == 200


# ================================================================ D. payments


def test_failed_checkout_changes_nothing(actor, db):
    coach, ws = new_solo(actor)
    trial(coach, ws, "trainer_solo")
    tx = pay(coach, ws, checkout(coach, ws, "trainer_pro"), "fail")
    assert tx["status"] == "failed" and "declined" in tx["failure_reason"]
    sub = bill(coach, ws)["subscription"]
    assert sub["status"] == "trialing" and sub["plan"]["code"] == "trainer_solo"
    assert coach.get(f"/workspaces/{ws['id']}/billing/invoices").json() == []
    assert owner_notifications(db, coach, "payment_failed") == 1


def test_pending_payment_then_confirmed(actor):
    coach, ws = new_solo(actor)
    tx = pay(coach, ws, checkout(coach, ws, "trainer_solo"), "pending")
    assert tx["status"] == "pending"
    b = bill(coach, ws)
    assert b["subscription"]["status"] == "expired"  # nothing granted on a pending payment
    assert b["pending_payment"]["id"] == tx["id"]
    pay(coach, ws, tx, "succeed")
    assert bill(coach, ws)["subscription"]["status"] == "active"


def _post_webhook(client, provider, raw):
    return client.post(f"/api/v1/billing/webhooks/{provider}", content=raw.body, headers=raw.headers)


def test_duplicate_webhook_is_processed_once(actor, client, db):
    coach, ws = new_solo(actor)
    tx = checkout(coach, ws, "trainer_solo")
    db_tx = db.get(PaymentTransaction, tx["id"])
    raw = SandboxGateway().checkout_outcome(db_tx, "succeed")
    first = _post_webhook(client, "sandbox", raw)
    second = _post_webhook(client, "sandbox", raw)
    assert first.json() == {"status": "processed"} and second.json() == {"status": "duplicate"}
    db.expire_all()
    assert db.scalar(select(func.count()).select_from(Invoice)) == 1
    assert db.scalar(select(func.count()).select_from(PaymentWebhookEvent)) == 1
    assert len(coach.get(f"/workspaces/{ws['id']}/billing/payments").json()) == 1


def test_invalid_or_stale_signatures_are_rejected(actor, client, db):
    coach, ws = new_solo(actor)
    tx = checkout(coach, ws, "trainer_solo")
    gateway = SandboxGateway()
    raw = gateway.checkout_outcome(db.get(PaymentTransaction, tx["id"]), "succeed")

    tampered = payment_gateways.RawEvent(raw.headers, raw.body.replace(b"4900", b"0490"))
    r = _post_webhook(client, "sandbox", tampered)
    assert r.status_code == 400 and detail(r)["code"] == "invalid_signature"
    r = _post_webhook(client, "sandbox", payment_gateways.RawEvent({}, raw.body))
    assert r.status_code == 400
    forged = SandboxGateway(secret="not-the-real-secret").checkout_outcome(db.get(PaymentTransaction, tx["id"]), "succeed")
    assert _post_webhook(client, "sandbox", forged).status_code == 400
    old = gateway.event("payment.succeeded", {"transaction_id": tx["id"]},
                        now=datetime.now(UTC) - timedelta(minutes=10))
    assert _post_webhook(client, "sandbox", old).status_code == 400

    db.expire_all()
    assert bill(coach, ws)["subscription"]["status"] == "expired"
    assert db.scalar(select(func.count()).select_from(PaymentWebhookEvent)) == 0


def test_amount_mismatch_never_activates(actor, client, db):
    coach, ws = new_solo(actor)
    tx = checkout(coach, ws, "trainer_pro")
    raw = SandboxGateway().event("payment.succeeded", {"transaction_id": tx["id"], "amount_cents": 100,
                                                       "currency": "MYR"})
    assert _post_webhook(client, "sandbox", raw).json() == {"status": "rejected"}
    assert bill(coach, ws)["subscription"]["status"] == "expired"


def test_refunds_full_partial_and_idempotent(actor, db, client):
    admin = actor("root", "Root Admin")
    make_admin(db, admin)
    coach, ws = new_solo(actor)
    tx = subscribe(coach, ws, "trainer_pro")
    r = admin.post(f"/admin/transactions/{tx['id']}/refund", {"amount_cents": 1000})
    assert r.status_code == 200 and r.json()["status"] == "partially_refunded"
    assert r.json()["refunded_cents"] == 1000
    r = admin.post(f"/admin/transactions/{tx['id']}/refund", {"amount_cents": 9000})
    assert r.status_code == 422
    r = admin.post(f"/admin/transactions/{tx['id']}/refund", {})
    assert r.json()["status"] == "refunded" and r.json()["refunded_cents"] == 8900
    inv = coach.get(f"/workspaces/{ws['id']}/billing/invoices").json()[0]
    assert inv["status"] == "refunded" and inv["refunded_cents"] == 8900
    # A repeated refund notice with an older total changes nothing.
    stale = SandboxGateway().event("payment.refunded", {"transaction_id": tx["id"], "refunded_total_cents": 1000})
    assert _post_webhook(client, "sandbox", stale).json() == {"status": "processed"}
    db.expire_all()
    assert db.get(PaymentTransaction, tx["id"]).refunded_cents == 8900
    assert admin.post(f"/admin/transactions/{tx['id']}/refund", {}).status_code == 409


# ------------------------------------------------------------- stripe adapter

WHSEC = "whsec_test_secret"


def stripe_signed(payload: dict, secret=WHSEC, at: int | None = None) -> payment_gateways.RawEvent:
    body = json.dumps(payload).encode()
    t = at or int(time.time())
    sig = hmac.new(secret.encode(), f"{t}.".encode() + body, hashlib.sha256).hexdigest()
    return payment_gateways.RawEvent({"Stripe-Signature": f"t={t},v1={sig}"}, body)


def fake_stripe():
    calls = []

    def handler(request: httpx.Request) -> httpx.Response:
        calls.append(request)
        if request.url.path == "/v1/customers":
            return httpx.Response(200, json={"id": "cus_test_1"})
        if request.url.path == "/v1/checkout/sessions":
            return httpx.Response(200, json={"id": "cs_test_1", "url": "https://checkout.stripe.com/c/pay/cs_test_1"})
        if request.url.path == "/v1/payment_intents":
            return httpx.Response(200, json={"id": "pi_renew_1"})
        return httpx.Response(404, json={"error": {"message": "unexpected"}})

    client = httpx.Client(base_url="https://api.stripe.com", transport=httpx.MockTransport(handler))
    return StripeGateway(secret_key="sk_test_123", webhook_secret=WHSEC, client=client), calls


def test_stripe_refuses_live_keys_without_live_mode():
    with pytest.raises(GatewayError):
        StripeGateway(secret_key="sk_live_abc", webhook_secret=WHSEC)


def test_stripe_signature_verification():
    gateway, _ = fake_stripe()
    event = {"id": "evt_1", "type": "payment_intent.succeeded",
             "data": {"object": {"id": "pi_1", "amount_received": 4900, "currency": "myr",
                                 "payment_method": "pm_1", "metadata": {"transaction_id": "t1"}}}}
    raw = stripe_signed(event)
    parsed = gateway.verify_and_parse(raw.headers, raw.body)
    assert (parsed.outcome, parsed.transaction_id, parsed.amount_cents, parsed.currency,
            parsed.payment_method_ref) == ("succeeded", "t1", 4900, "MYR", "pm_1")
    for bad in (stripe_signed(event, secret="whsec_other"), stripe_signed(event, at=int(time.time()) - 3600)):
        with pytest.raises(WebhookVerificationError):
            gateway.verify_and_parse(bad.headers, bad.body)
    # A v0 signature alone is not accepted (downgrade protection).
    v0 = {"Stripe-Signature": raw.headers["Stripe-Signature"].replace("v1=", "v0=")}
    with pytest.raises(WebhookVerificationError):
        gateway.verify_and_parse(v0, raw.body)


def test_stripe_checkout_end_to_end_with_signed_webhook(actor, client, db, monkeypatch):
    from app.config import get_settings
    gateway, calls = fake_stripe()
    payment_gateways.use_gateway(gateway)
    monkeypatch.setattr(get_settings(), "billing_provider", "stripe")
    coach, ws = new_solo(actor)
    tx = checkout(coach, ws, "trainer_solo")
    assert tx["provider"] == "stripe" and tx["checkout_url"].startswith("https://checkout.stripe.com/")
    form = dict(httpx.QueryParams(calls[-1].content.decode()))
    assert form["line_items[0][price_data][currency]"] == "myr"
    assert form["line_items[0][price_data][unit_amount]"] == "4900"
    assert form["metadata[transaction_id]"] == tx["id"]
    assert form["payment_method_options[card][setup_future_usage]"] == "off_session"
    assert calls[-1].headers["Idempotency-Key"] == f"checkout-{tx['id']}"

    completed = {"id": "evt_cs_1", "type": "checkout.session.completed", "data": {"object": {
        "id": "cs_test_1", "payment_status": "paid", "payment_intent": "pi_1", "amount_total": 4900,
        "currency": "myr", "metadata": {"transaction_id": tx["id"]}}}}
    r = _post_webhook(client, "stripe", stripe_signed(completed))
    assert r.json() == {"status": "processed"}
    pi = {"id": "evt_pi_1", "type": "payment_intent.succeeded", "data": {"object": {
        "id": "pi_1", "amount_received": 4900, "currency": "myr", "payment_method": "pm_card_1",
        "metadata": {"transaction_id": tx["id"]}}}}
    assert _post_webhook(client, "stripe", stripe_signed(pi)).json() == {"status": "processed"}
    assert bill(coach, ws)["subscription"]["status"] == "active"
    db.expire_all()
    customer = db.scalar(select(BillingCustomer))
    assert customer.provider_customer_id == "cus_test_1" and customer.payment_method_ref == "pm_card_1"

    # Renewal charges the saved card off-session; the result arrives by webhook.
    end = as_utc(sub_of(db, ws["id"]).current_period_end)
    cycle(db, end + timedelta(minutes=1))
    renewal = db.scalar(select(PaymentTransaction).where(PaymentTransaction.kind == "renewal"))
    assert renewal.status == "pending" and renewal.provider_ref == "pi_renew_1"
    form = dict(httpx.QueryParams(calls[-1].content.decode()))
    assert form["off_session"] == "true" and form["payment_method"] == "pm_card_1"
    failed = {"id": "evt_pi_2", "type": "payment_intent.payment_failed", "data": {"object": {
        "id": "pi_renew_1", "currency": "myr", "last_payment_error": {"message": "Your card was declined."},
        "metadata": {"transaction_id": renewal.id}}}}
    _post_webhook(client, "stripe", stripe_signed(failed))
    assert sub_of(db, ws["id"]).status == "past_due"


# ================================================================ E. security


def test_billing_is_isolated_between_workspaces(actor):
    a, ws_a = new_solo(actor, "coacha", "Ann Coach")
    b, ws_b = new_solo(actor, "coachb", "Ben Coach")
    tx = subscribe(a, ws_a, "trainer_solo")
    trial(b, ws_b, "trainer_solo")
    inv = a.get(f"/workspaces/{ws_a['id']}/billing/invoices").json()[0]
    assert b.get(f"/workspaces/{ws_a['id']}/billing").status_code == 404
    assert b.get(f"/workspaces/{ws_b['id']}/billing/transactions/{tx['id']}").status_code == 404
    assert b.get(f"/workspaces/{ws_b['id']}/billing/invoices/{inv['id']}").status_code == 404
    r = b.post(f"/workspaces/{ws_b['id']}/billing/sandbox/{tx['id']}/complete", {"outcome": "succeed"})
    assert r.status_code == 404


def test_only_the_owner_sees_billing_unless_managers_are_allowed(actor, db):
    owner, ws = new_gym(actor)
    trial(owner, ws, "gym_growth")
    manager = actor("mgr", "Mo Manager")
    accept(manager, invite(owner, ws["id"], manager.email, "manager")["id"])
    trainer = actor("trn", "Tia Trainer")
    accept(trainer, invite(owner, ws["id"], trainer.email, "trainer")["id"])
    member = actor("cli", "Cal Client")
    accept(member, invite(owner, ws["id"], member.email, "client")["id"])

    for person in (manager, trainer, member):
        assert person.get(f"/workspaces/{ws['id']}/billing").status_code == 403
        assert person.get(f"/workspaces/{ws['id']}/billing/invoices").status_code == 403
    assert member.get(f"/workspaces/{ws['id']}/entitlements").status_code == 403
    assert trainer.get(f"/workspaces/{ws['id']}/entitlements").status_code == 200
    assert manager.put(f"/workspaces/{ws['id']}/billing/access", {"managers_see_billing": True}).status_code == 403

    owner.put(f"/workspaces/{ws['id']}/billing/access", {"managers_see_billing": True})
    r = manager.get(f"/workspaces/{ws['id']}/billing")
    assert r.status_code == 200 and r.json()["can_manage"] is False
    assert manager.post(f"/workspaces/{ws['id']}/billing/cancel", {}).status_code == 403
    assert manager.post(f"/workspaces/{ws['id']}/billing/checkout", {"plan_code": "gym_starter"}).status_code == 403
    assert trainer.get(f"/workspaces/{ws['id']}/billing").status_code == 403


def test_no_card_data_accepted_and_no_secrets_exposed(actor, monkeypatch):
    from app.config import get_settings
    monkeypatch.setattr(get_settings(), "stripe_secret_key", "sk_test_SECRET_VALUE")
    monkeypatch.setattr(get_settings(), "stripe_webhook_secret", "whsec_SECRET_VALUE")
    coach, ws = new_solo(actor)
    r = coach.post(f"/workspaces/{ws['id']}/billing/checkout",
                   {"plan_code": "trainer_solo", "card_number": "4242424242424242", "cvc": "123"})
    assert r.status_code == 422  # the API has nowhere to put card data
    tx = subscribe(coach, ws, "trainer_solo")
    texts = [coach.get(p).text for p in (f"/workspaces/{ws['id']}/billing", "/billing/plans",
                                         f"/workspaces/{ws['id']}/billing/payments")]
    texts.append(json.dumps(tx))
    for text in texts:
        assert "SECRET_VALUE" not in text and "4242424242424242" not in text
        assert "payment_method_ref" not in text and "sbx_pm_" not in text  # only a display label


def test_app_cannot_fake_a_payment(actor, monkeypatch):
    from app.config import get_settings
    coach, ws = new_solo(actor)
    tx = checkout(coach, ws, "trainer_solo")
    # There is no endpoint that sets a status; the sandbox completer is the
    # only test hook and it is switched off in production.
    monkeypatch.setattr(get_settings(), "billing_sandbox_enabled", False)
    r = coach.post(f"/workspaces/{ws['id']}/billing/sandbox/{tx['id']}/complete", {"outcome": "succeed"})
    assert r.status_code == 502
    for path in ("/billing/activate", f"/workspaces/{ws['id']}/billing/activate"):
        assert coach.post(path, {}).status_code in (404, 405)
    assert bill(coach, ws)["subscription"]["status"] == "expired"


def test_server_side_entitlements_apply_to_every_role(actor, db):
    coach, ws = new_solo(actor)
    trial(coach, ws, "trainer_solo")
    dina = actor("dina", "Dina Client")
    client_joins(coach, ws, dina)
    s = sub_of(db, ws["id"])
    s.status, s.expired_at = "expired", datetime.now(UTC)
    db.commit()
    cid = membership(dina.me(), ws["id"], "client")["member_id"]
    # Client writes are paused too, but privacy actions still work.
    r = dina.post(f"/workspaces/{ws['id']}/clients/{cid}/progress/measurements",
                  {"measured_on": "2026-12-01", "weight_kg": 70})
    assert r.status_code == 402 and detail(r)["upgrade"] is False
    assert dina.put(f"/workspaces/{ws['id']}/clients/{cid}/progress/consent",
                    {"granted": False}).status_code == 200
    assert dina.get(f"/workspaces/{ws['id']}/clients/{cid}/progress/overview").status_code == 200


# ============================================================ platform admin


def test_admin_area_is_hidden_from_everyone_else(actor):
    coach, ws = new_solo(actor)
    trial(coach, ws, "trainer_solo")
    for path in ("/admin/billing/overview", "/admin/plans", "/admin/subscriptions", "/admin/transactions",
                 "/admin/billing/settings", "/admin/webhook-events"):
        assert coach.get(path).status_code == 404
    assert coach.patch("/admin/plans/trainer_solo", {"monthly_price_cents": 1}).status_code == 404
    assert coach.me()["user"]["is_platform_admin"] is False


def test_admin_overview_mrr_arr_and_distribution(actor, db):
    admin = actor("root", "Root Admin")
    make_admin(db, admin)
    a, ws_a = new_solo(actor, "a1", "A One")
    subscribe(a, ws_a, "trainer_pro")  # RM89 / month
    b, ws_b = new_gym(actor, "g1", "G One")
    subscribe(b, ws_b, "gym_starter", interval="year")  # RM1990 / year
    c, ws_c = new_solo(actor, "c1", "C One")
    trial(c, ws_c, "trainer_solo")
    d, ws_d = new_solo(actor, "d1", "D One")
    pay(d, ws_d, checkout(d, ws_d, "trainer_solo"), "fail")

    o = admin.get("/admin/billing/overview").json()
    assert o["by_status"]["active"] == 2 and o["by_status"]["trialing"] == 1
    assert o["mrr_cents"] == 8900 + round(199000 / 12)
    assert o["arr_cents"] == o["mrr_cents"] * 12
    assert o["trainer_subscriptions"] == 3 and o["gym_subscriptions"] == 1
    assert o["payments_30d"]["succeeded"] == 2 and o["payments_30d"]["failed"] == 1
    assert {p["code"]: p["count"] for p in o["by_plan"]}["trainer_solo"] == 2
    assert o["total_workspaces"] == 4
    # Five accounts (four coaches and the admin), all created just now.
    assert o["total_users"] == 5 and o["new_registrations_30d"] == 5
    activity = o["recent_activity"]
    assert 0 < len(activity) <= 10
    assert [a["at"] for a in activity] == sorted((a["at"] for a in activity), reverse=True)
    texts = [a["text"] for a in activity]
    assert "C One started a free trial" in texts or any("was created" in t for t in texts)
    assert not any("@" in t for t in texts)  # names only, never email addresses

    a.post(f"/workspaces/{ws_a['id']}/billing/cancel", {})
    o = admin.get("/admin/billing/overview").json()
    assert o["cancellations_30d"] == 1 and o["cancellation_rate_30d"] is not None


def test_admin_edits_plans_and_new_prices_apply_to_new_payments(actor, db):
    admin = actor("root", "Root Admin")
    make_admin(db, admin)
    coach, ws = new_solo(actor)
    first = subscribe(coach, ws, "trainer_solo")
    r = admin.patch("/admin/plans/trainer_solo", {"monthly_price_cents": 5900,
                                                  "features": ["appointments", "training_sessions",
                                                               "basic_progression", "progress_photos"]})
    assert r.status_code == 200
    assert {f["key"] for f in r.json()["features"]} >= {"progress_photos"}
    # The paid invoice keeps the old amount; the next renewal uses the new one.
    assert coach.get(f"/workspaces/{ws['id']}/billing/invoices").json()[0]["amount_cents"] == 4900
    assert first["amount_cents"] == 4900
    assert bill(coach, ws)["subscription"]["next_billing_amount_cents"] == 5900
    assert "progress_photos" in coach.get(f"/workspaces/{ws['id']}/entitlements").json()["features"]

    assert admin.patch("/admin/plans/trainer_solo", {"features": ["teleport"]}).status_code == 422
    assert admin.patch("/admin/plans/trainer_solo", {"limits": {"max_clients": -2}}).status_code == 422
    r = admin.post("/admin/plans", {"code": "trainer_team", "segment": "trainer", "name": "Team",
                                    "monthly_price_cents": 19900, "annual_price_cents": 199000,
                                    "features": ["appointments"], "limits": {"max_clients": 120}})
    assert r.status_code == 201 and r.json()["limits"]["max_clients"] == 120
    assert "trainer_team" in [p["code"] for p in coach.get("/billing/plans?segment=trainer").json()["plans"]]
    admin.patch("/admin/plans/trainer_team", {"is_active": False})
    assert "trainer_team" not in [p["code"] for p in coach.get("/billing/plans").json()["plans"]]


def test_admin_suspends_and_reinstates(actor, db):
    admin = actor("root", "Root Admin")
    make_admin(db, admin)
    coach, ws = new_solo(actor)
    subscribe(coach, ws, "trainer_solo")
    sub_id = bill(coach, ws)["subscription"]["id"]
    r = admin.post(f"/admin/subscriptions/{sub_id}/suspend", {"reason": "Chargeback under review"})
    assert r.status_code == 200 and r.json()["status"] == "suspended"
    assert coach.post(f"/workspaces/{ws['id']}/invitations",
                      {"email": "z@example.com", "role": "client"}).status_code == 402
    assert owner_notifications(db, coach, "subscription_suspended") == 1
    assert admin.post(f"/admin/subscriptions/{sub_id}/reinstate").json()["status"] == "active"
    listed = admin.get("/admin/subscriptions?status=active").json()
    assert [s["workspace_name"] for s in listed] == ["Casey Coach Training"]
    events = [e["kind"] for e in coach.get(f"/workspaces/{ws['id']}/billing/history").json()]
    assert "suspended_by_admin" in events and "reinstated_by_admin" in events


def test_admin_run_cycle_endpoint(actor, db):
    admin = actor("root", "Root Admin")
    make_admin(db, admin)
    r = admin.post("/admin/billing/run-cycle")
    assert r.status_code == 200 and "renewals" in r.json()


# =============================================================== migration


def test_migration_gives_existing_workspaces_a_trial(tmp_path):
    from alembic import command
    from alembic.config import Config

    from app.db import BACKEND_DIR, make_engine
    url = f"sqlite:///{(tmp_path / 'm.db').as_posix()}"
    cfg = Config(str(BACKEND_DIR / "alembic.ini"))
    cfg.set_main_option("script_location", str(BACKEND_DIR / "migrations"))
    cfg.set_main_option("sqlalchemy.url", url)
    command.upgrade(cfg, "0006")
    engine = make_engine(url)
    now = datetime.now(UTC).isoformat()
    with engine.begin() as conn:
        conn.exec_driver_sql("INSERT INTO users (id, firebase_uid, email, display_name, account_type, "
                             f"is_platform_admin, created_at, updated_at) VALUES ('u1','f1','o@x.com','O',"
                             f"'gym_owner',0,'{now}','{now}')")
        conn.exec_driver_sql("INSERT INTO workspaces (id, type, name, timezone, status, "
                             "allow_any_trainer_booking, admins_see_private_notes, created_by_user_id, "
                             f"created_at) VALUES ('w1','gym','Old Gym','Asia/Kuala_Lumpur','active',0,0,'u1','{now}')")
        conn.exec_driver_sql("INSERT INTO notifications (id, user_id, kind, title, body, created_at) "
                             f"VALUES ('n1','u1','booking_booked','Hi','', '{now}')")
    command.upgrade(cfg, "head")
    with engine.connect() as conn:
        status, code = conn.exec_driver_sql(
            "SELECT s.status, p.code FROM workspace_subscriptions s JOIN subscription_plans p "
            "ON p.id = s.plan_id WHERE s.workspace_id='w1'").one()
        assert (status, code) == ("trialing", "gym_enterprise")
        assert conn.exec_driver_sql("SELECT count(*) FROM notifications").scalar() == 1
        assert conn.exec_driver_sql("SELECT count(*) FROM trial_claims").scalar() == 1
    command.downgrade(cfg, "0006")
    command.upgrade(cfg, "head")
    engine.dispose()

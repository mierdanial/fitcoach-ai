"""Subscriptions, entitlements and the billing lifecycle.

One place answers "what may this workspace do right now?" (`entitlements`)
and one place enforces it for every workspace request (`enforce_request`),
so no page or handler carries its own copy of plan rules.

Prices, features, limits, trial length, grace period and retry schedule are
data (subscription_plans, plan_features, plan_limits, billing_settings) that
the platform administrator edits. The code only knows the *names* of the
features it can switch on and off.

Business rules
--------------
trialing   Full access until trial_ends_at. Paying during the trial keeps the
           remaining trial days: the first paid period starts when the trial
           would have ended. A trial that ends unpaid becomes expired.
active     Full access. At current_period_end the subscription renews: a saved
           payment method is charged; otherwise a payment link is issued.
past_due   A renewal payment failed (or is unpaid). Full access continues
           until grace_ends_at while payment is retried on the configured
           schedule; the owner is notified each time.
suspended  The grace period passed without payment, or the platform
           administrator suspended the account. Read-only: data can be viewed
           (and privacy actions still work) but nothing new can be created.
           Paying reactivates immediately.
cancelled  The owner cancelled. Access continues until the end of the period
           already paid for (or the trial end); the owner can resume until
           then. Afterwards it becomes expired.
expired    Read-only. Nothing is deleted; choosing a plan and paying restores
           full access.

Upgrades take effect once the prorated difference is paid; downgrades and
billing-interval changes take effect at the end of the paid period. Records
above a new plan's limits are never deleted: the workspace keeps them, but
cannot add more until usage is back under the limit.
"""

from __future__ import annotations

import hashlib
import re
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone

from fastapi import HTTPException
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from ..models import (
    BillingCustomer,
    BillingSetting,
    Invitation,
    Invoice,
    PaymentTransaction,
    PlanFeature,
    PlanLimit,
    SubscriptionEvent,
    SubscriptionPlan,
    TrialClaim,
    User,
    Workspace,
    WorkspaceMember,
    WorkspaceSubscription,
    utcnow,
)
from . import errors

# ------------------------------------------------------------------ catalog

# Features the software knows how to switch on and off. `available` is False
# for features that are sold on a plan but not built yet; the app shows them
# as "coming soon" rather than pretending they exist.
FEATURES: dict[str, tuple[str, bool]] = {
    "appointments": ("Appointment booking and availability", True),
    "training_sessions": ("Training session tracking", True),
    "basic_progression": ("Measurements, goals and progress notes", True),
    "progress_photos": ("Private progress photos", True),
    "attendance_tracking": ("Attendance and no-show tracking", True),
    "advanced_analytics": ("Strength analytics and gym progression analytics", True),
    "gym_workspace": ("Gym organisation workspace", True),
    "trainer_management": ("Trainer management", True),
    "client_management": ("Client management", True),
    "client_reports": ("Client reports", False),
    "advanced_reporting": ("Advanced business reporting", False),
    "automated_reminders": ("Automated reminders", False),
    "automated_notifications": ("Automated notifications", False),
    "membership_tracking": ("Membership tracking", False),
    "multi_branch": ("Multi-branch support", False),
    "custom_permissions": ("Custom permissions", False),
    "priority_support": ("Priority support", True),
}

LIMITS: dict[str, str] = {
    "max_clients": "Clients",
    "max_trainers": "Trainers",
    "max_branches": "Branches",
}

# Used only if a settings row is missing (the migration seeds them all).
FALLBACK_SETTINGS: dict[str, dict] = {
    "trial": {"enabled": True, "days": 14},
    "grace": {"days": 7},
    "retry": {"days_after_failure": [1, 3, 5]},
    "reminders": {"trial_days_before": [3, 1], "renewal_days_before": [3]},
    "retention": {"days_before_expiry": 30},
    "annual": {"months_charged": 10},
}

FULL_ACCESS_STATUSES = ("trialing", "active", "past_due", "cancelled")
INTERVAL_DAYS = {"month": 30, "year": 365}
MIN_CHARGE_CENTS = 200  # below this a prorated upgrade is applied without a charge


def money(cents: int, currency: str = "MYR") -> str:
    symbol = "RM" if currency == "MYR" else f"{currency} "
    return f"{symbol}{cents / 100:,.2f}"


def as_utc(value: datetime | None) -> datetime | None:
    from .service import as_utc as _as_utc
    return None if value is None else _as_utc(value)


def email_key(email: str) -> str:
    """Normalise an e-mail so trivial variations claim the same trial."""
    local, _, domain = email.strip().lower().partition("@")
    local = local.split("+", 1)[0]
    if domain in ("gmail.com", "googlemail.com"):
        local, domain = local.replace(".", ""), "gmail.com"
    return hashlib.sha256(f"{local}@{domain}".encode()).hexdigest()


def segment_for(workspace: Workspace) -> str:
    return "trainer" if workspace.type == "solo" else "gym"


# ----------------------------------------------------------------- settings


def get_setting(db: Session, key: str) -> dict:
    row = db.get(BillingSetting, key)
    return dict(row.value) if row is not None else dict(FALLBACK_SETTINGS[key])


def all_settings(db: Session) -> dict[str, dict]:
    return {key: get_setting(db, key) for key in FALLBACK_SETTINGS}


def _int_list(value, name: str) -> list[int]:
    if not isinstance(value, list) or not all(isinstance(v, int) and 0 < v <= 60 for v in value):
        raise errors.invalid("invalid_setting", f"{name} must be a list of days between 1 and 60.")
    return sorted(set(value))


def _int(value, name: str, low: int, high: int) -> int:
    if not isinstance(value, int) or isinstance(value, bool) or not low <= value <= high:
        raise errors.invalid("invalid_setting", f"{name} must be a whole number from {low} to {high}.")
    return value


def update_settings(db: Session, actor: User, changes: dict[str, dict]) -> dict[str, dict]:
    validators = {
        "trial": lambda v: {"enabled": bool(v.get("enabled", True)),
                            "days": _int(v.get("days"), "Trial length", 1, 90)},
        "grace": lambda v: {"days": _int(v.get("days"), "Grace period", 0, 60)},
        "retry": lambda v: {"days_after_failure": _int_list(v.get("days_after_failure"), "Retry days")},
        "reminders": lambda v: {"trial_days_before": _int_list(v.get("trial_days_before"), "Trial reminders"),
                                "renewal_days_before": _int_list(v.get("renewal_days_before"),
                                                                 "Renewal reminders")},
        "retention": lambda v: {"days_before_expiry": _int(v.get("days_before_expiry"),
                                                           "Days before expiry", 1, 365)},
        "annual": lambda v: {"months_charged": _int(v.get("months_charged"), "Months charged", 1, 12)},
    }
    for key, value in changes.items():
        if key not in validators or not isinstance(value, dict):
            raise errors.invalid("invalid_setting", f"Unknown billing setting: {key}.")
        clean = validators[key](value)
        row = db.get(BillingSetting, key)
        before = row.value if row else None
        if row is None:
            row = BillingSetting(key=key, value=clean)
            db.add(row)
        row.value = clean
        row.updated_by_user_id = actor.id
        _admin_audit(db, actor, "billing.setting_changed", "billing_setting", key,
                     before=before, after=clean)
    db.flush()
    return all_settings(db)


# -------------------------------------------------------------------- plans


def list_plans(db: Session, segment: str | None = None, include_inactive: bool = False) -> list[SubscriptionPlan]:
    query = select(SubscriptionPlan).order_by(SubscriptionPlan.sort_order, SubscriptionPlan.monthly_price_cents)
    if segment:
        query = query.where(SubscriptionPlan.segment == segment)
    if not include_inactive:
        query = query.where(SubscriptionPlan.is_active.is_(True))
    return list(db.scalars(query))


def plan_by_code(db: Session, code: str) -> SubscriptionPlan:
    plan = db.scalar(select(SubscriptionPlan).where(SubscriptionPlan.code == code))
    if plan is None:
        raise errors.not_found("Plan not found.")
    return plan


def features_of(plan: SubscriptionPlan) -> set[str]:
    return {f.feature_key for f in plan.features}


def limits_of(plan: SubscriptionPlan) -> dict[str, int | None]:
    values: dict[str, int | None] = {key: None for key in LIMITS}
    values.update({limit.limit_key: limit.value for limit in plan.limits})
    return values


def price_for(plan: SubscriptionPlan, interval: str) -> int:
    return plan.annual_price_cents if interval == "year" else plan.monthly_price_cents


def _validate_plan_fields(data: dict) -> None:
    for key in data.get("features", []) or []:
        if key not in FEATURES:
            raise errors.invalid("unknown_feature", f"Unknown feature: {key}.")
    for key, value in (data.get("limits") or {}).items():
        if key not in LIMITS:
            raise errors.invalid("unknown_limit", f"Unknown limit: {key}.")
        if value is not None and (not isinstance(value, int) or value < 0):
            raise errors.invalid("invalid_limit", f"{LIMITS[key]} must be 0 or more, or empty for unlimited.")
    for key in ("monthly_price_cents", "annual_price_cents"):
        if key in data and data[key] is not None and data[key] < 0:
            raise errors.invalid("invalid_price", "Prices cannot be negative.")


def _apply_plan_fields(db: Session, plan: SubscriptionPlan, data: dict) -> None:
    for key in ("name", "description", "monthly_price_cents", "annual_price_cents", "is_active",
                "sort_order"):
        if data.get(key) is not None:
            setattr(plan, key, data[key])
    if data.get("features") is not None:
        wanted = set(data["features"])
        for feature in list(plan.features):
            if feature.feature_key not in wanted:
                plan.features.remove(feature)
        have = features_of(plan)
        for key in sorted(wanted - have):
            plan.features.append(PlanFeature(feature_key=key))
    if data.get("limits") is not None:
        current = {limit.limit_key: limit for limit in plan.limits}
        for key, value in data["limits"].items():
            if key in current:
                current[key].value = value
            else:
                plan.limits.append(PlanLimit(limit_key=key, value=value))


def create_plan(db: Session, actor: User, data: dict) -> SubscriptionPlan:
    _validate_plan_fields(data)
    if not re.fullmatch(r"[a-z0-9_]{3,40}", data["code"]):
        raise errors.invalid("invalid_code", "Plan codes use 3-40 lowercase letters, digits or underscores.")
    if db.scalar(select(SubscriptionPlan.id).where(SubscriptionPlan.code == data["code"])):
        raise errors.conflict("plan_exists", "A plan with this code already exists.")
    plan = SubscriptionPlan(code=data["code"], segment=data["segment"], name=data["name"],
                            description=data.get("description") or "", currency="MYR",
                            monthly_price_cents=data["monthly_price_cents"],
                            annual_price_cents=data["annual_price_cents"],
                            is_active=data.get("is_active", True), sort_order=data.get("sort_order") or 0)
    db.add(plan)
    db.flush()
    _apply_plan_fields(db, plan, {"features": data.get("features") or [],
                                  "limits": data.get("limits") or {}})
    db.flush()
    _admin_audit(db, actor, "billing.plan_created", "subscription_plan", plan.id, code=plan.code)
    return plan


def update_plan(db: Session, actor: User, plan: SubscriptionPlan, data: dict) -> SubscriptionPlan:
    """Price changes apply to the next payment; current paid periods are kept."""
    _validate_plan_fields(data)
    before = plan_summary(plan)
    _apply_plan_fields(db, plan, data)
    db.flush()
    db.refresh(plan)
    _admin_audit(db, actor, "billing.plan_updated", "subscription_plan", plan.id,
                 before=before, after=plan_summary(plan))
    return plan


def plan_summary(plan: SubscriptionPlan) -> dict:
    return {"code": plan.code, "name": plan.name, "monthly_price_cents": plan.monthly_price_cents,
            "annual_price_cents": plan.annual_price_cents, "is_active": plan.is_active,
            "features": sorted(features_of(plan)), "limits": limits_of(plan)}


# ------------------------------------------------------------ entitlements


def subscription_for(db: Session, workspace_id: str, lock: bool = False) -> WorkspaceSubscription | None:
    query = select(WorkspaceSubscription).where(WorkspaceSubscription.workspace_id == workspace_id)
    if lock:
        query = query.with_for_update()
    return db.scalar(query)


def access_until(sub: WorkspaceSubscription) -> datetime | None:
    """When a trialing or cancelled subscription stops giving access."""
    if sub.status == "trialing":
        return as_utc(sub.trial_ends_at)
    if sub.status == "cancelled":
        return as_utc(sub.current_period_end or sub.trial_ends_at)
    return None


def access_level(sub: WorkspaceSubscription | None, now: datetime) -> tuple[str, str]:
    """('full' | 'read_only' | 'none', reason). Worked out from timestamps, so
    it is right even before the billing cycle has run."""
    if sub is None:
        return "none", "no_subscription"
    if sub.status == "active":
        return "full", "active"
    if sub.status in ("trialing", "cancelled"):
        until = access_until(sub)
        return ("full", sub.status) if until and now < until else (
            "read_only", "trial_ended" if sub.status == "trialing" else "cancelled")
    if sub.status == "past_due":
        grace = as_utc(sub.grace_ends_at)
        return ("full", "past_due") if grace and now < grace else ("read_only", "grace_ended")
    return "read_only", sub.status  # suspended | expired


@dataclass
class Entitlements:
    workspace_id: str
    segment: str
    status: str | None
    access: str
    reason: str
    plan: SubscriptionPlan | None
    features: frozenset[str] = frozenset()
    limits: dict[str, int | None] = field(default_factory=dict)

    def has(self, feature: str) -> bool:
        return self.access == "full" and feature in self.features

    def limit(self, key: str) -> int | None:
        return self.limits.get(key)


def entitlements(db: Session, workspace: Workspace, now: datetime | None = None) -> Entitlements:
    now = now or utcnow()
    sub = subscription_for(db, workspace.id)
    access, reason = access_level(sub, now)
    plan = sub.plan if sub else None
    return Entitlements(
        workspace_id=workspace.id, segment=segment_for(workspace),
        status=sub.status if sub else None, access=access, reason=reason, plan=plan,
        features=frozenset(features_of(plan)) if plan else frozenset(),
        limits=limits_of(plan) if plan else {key: 0 for key in LIMITS},
    )


def usage(db: Session, workspace: Workspace) -> dict[str, int]:
    def active(role: str) -> int:
        return db.scalar(select(func.count()).select_from(WorkspaceMember).where(
            WorkspaceMember.workspace_id == workspace.id, WorkspaceMember.role == role,
            WorkspaceMember.status == "active")) or 0

    def pending(role: str) -> int:
        return db.scalar(select(func.count()).select_from(Invitation).where(
            Invitation.workspace_id == workspace.id, Invitation.role == role,
            Invitation.status == "pending", Invitation.expires_at > utcnow())) or 0

    return {
        "clients": active("client"), "trainers": active("trainer"),
        "pending_clients": pending("client"), "pending_trainers": pending("trainer"),
        # Branches arrive with gym business management; today a workspace is one branch.
        "branches": 1,
    }


USAGE_FOR_LIMIT = {"max_clients": "clients", "max_trainers": "trainers", "max_branches": "branches"}
PENDING_FOR_LIMIT = {"max_clients": "pending_clients", "max_trainers": "pending_trainers"}


def limit_error(workspace: Workspace, key: str, limit: int, for_owner: bool) -> HTTPException:
    label = LIMITS[key].lower()
    if for_owner:
        message = (f"Your plan allows {limit} {label}. Upgrade your plan to add more, "
                   f"or remove {label} you no longer need.")
    else:
        message = (f"{workspace.name} has reached the number of {label} its plan allows. "
                   "Please contact them.")
    return HTTPException(status_code=409, detail={
        "code": "plan_limit_reached", "message": message, "limit": key, "allowed": limit,
        "upgrade": for_owner})


def check_limit(db: Session, workspace: Workspace, key: str, *, include_pending: bool = False,
                adding: int = 1, for_owner: bool = True, now: datetime | None = None) -> None:
    """Refuse to go over a plan limit. Existing records are never removed."""
    ent = entitlements(db, workspace, now)
    limit = ent.limit(key)
    if limit is None:
        return
    counts = usage(db, workspace)
    current = counts[USAGE_FOR_LIMIT[key]]
    if include_pending:
        current += counts.get(PENDING_FOR_LIMIT.get(key, ""), 0)
    if current + adding > limit:
        raise limit_error(workspace, key, limit, for_owner)


def feature_error(feature: str, for_owner: bool) -> HTTPException:
    label = FEATURES.get(feature, (feature, True))[0]
    message = (f"{label} is not included in your plan. Upgrade to use it."
               if for_owner else f"{label} is not available in this workspace's plan.")
    return HTTPException(status_code=403, detail={
        "code": "feature_not_in_plan", "message": message, "feature": feature, "upgrade": for_owner})


def require_feature(db: Session, ctx, feature: str) -> None:
    ent = entitlements(db, ctx.workspace)
    if ent.access == "full" and feature not in ent.features:
        raise feature_error(feature, "owner" in ctx.roles)


# ----------------------------------------------------------- enforcement

WRITE_METHODS = {"POST", "PUT", "PATCH", "DELETE"}
_WS = r"/workspaces/[^/]+"

# Feature switches for whole endpoints. Reading existing data stays possible
# after a downgrade; only analytics views are gated on read.
FEATURE_RULES: list[tuple[set[str], re.Pattern, str]] = [
    ({"POST"}, re.compile(_WS + r"/clients/[^/]+/progress/photos$"), "progress_photos"),
    ({"GET"}, re.compile(_WS + r"/clients/[^/]+/progress/exercises/[^/]+$"), "advanced_analytics"),
    ({"GET"}, re.compile(_WS + r"/progress-analytics$"), "advanced_analytics"),
    ({"POST"}, re.compile(_WS + r"/training-sessions/[^/]+/missed$"), "attendance_tracking"),
    (WRITE_METHODS, re.compile(_WS + r"/clients/[^/]+/progress/(measurements|goals|notes)"),
     "basic_progression"),
    (WRITE_METHODS, re.compile(_WS + r"/(training-sessions|exercises|training-settings)"),
     "training_sessions"),
    (WRITE_METHODS, re.compile(_WS + r"/(appointments|trainers/[^/]+/(availability|blocks)|booking-settings)"),
     "appointments"),
]

# Writes that stay possible while a subscription is inactive: billing itself,
# reducing usage, and a client's privacy choices.
INACTIVE_ALLOWED: list[tuple[set[str], re.Pattern]] = [
    (WRITE_METHODS, re.compile(_WS + r"/billing(/|$)")),
    ({"DELETE"}, re.compile(_WS + r"/members/[^/]+$")),
    ({"POST"}, re.compile(_WS + r"/invitations/[^/]+/revoke$")),
    ({"PUT"}, re.compile(_WS + r"/clients/[^/]+/progress/consent$")),
    ({"DELETE"}, re.compile(_WS + r"/clients/[^/]+/progress/(photos|measurements)/[^/]+$")),
]

INACTIVE_MESSAGES = {
    "no_subscription": "Choose a plan or start your free trial to use this workspace.",
    "trial_ended": "Your free trial has ended. Choose a plan to keep working; your data is safe.",
    "cancelled": "Your subscription has ended. Choose a plan to continue; your data is safe.",
    "grace_ended": "Payment is overdue. Update your payment to continue; your data is safe.",
    "suspended": "This subscription is suspended. Settle billing to continue; your data is safe.",
    "expired": "This subscription has expired. Choose a plan to continue; your data is safe.",
}


def inactive_error(workspace: Workspace, reason: str, for_owner: bool) -> HTTPException:
    code = "subscription_required" if reason == "no_subscription" else "subscription_inactive"
    message = (INACTIVE_MESSAGES.get(reason, INACTIVE_MESSAGES["expired"]) if for_owner else
               f"{workspace.name} is not accepting changes right now because its subscription "
               "is inactive. You can still view your information.")
    return HTTPException(status_code=402, detail={
        "code": code, "message": message, "reason": reason, "upgrade": for_owner})


def enforce_request(db: Session, ctx, method: str, path: str, now: datetime | None = None) -> None:
    """Called for every workspace request (see routes.workspace_context)."""
    method = method.upper()
    ent = entitlements(db, ctx.workspace, now)
    is_owner = "owner" in ctx.roles
    if ent.access != "full":
        if method not in WRITE_METHODS:
            return
        if any(method in methods and pattern.search(path) for methods, pattern in INACTIVE_ALLOWED):
            return
        raise inactive_error(ctx.workspace, ent.reason, is_owner)
    for methods, pattern, feature in FEATURE_RULES:
        if method in methods and pattern.search(path) and feature not in ent.features:
            raise feature_error(feature, is_owner)


# -------------------------------------------------------------- lifecycle


def _event(db: Session, sub: WorkspaceSubscription, kind: str, from_status: str | None,
           to_status: str | None, actor: User | None = None, **details) -> None:
    db.add(SubscriptionEvent(subscription_id=sub.id, workspace_id=sub.workspace_id, kind=kind,
                             from_status=from_status, to_status=to_status, details=details,
                             actor_user_id=actor.id if actor else None))


def _set_status(db: Session, sub: WorkspaceSubscription, status: str, kind: str,
                actor: User | None = None, **details) -> None:
    before = sub.status
    sub.status = status
    _event(db, sub, kind, before, status, actor, **details)


def _admin_audit(db: Session, actor: User, action: str, entity: str, entity_id: str,
                 workspace_id: str | None = None, **details) -> None:
    from .service import audit
    audit(db, actor, action, entity, entity_id, workspace_id, **details)


def owners(db: Session, workspace_id: str) -> list[User]:
    return list(db.scalars(select(User).join(WorkspaceMember, WorkspaceMember.user_id == User.id).where(
        WorkspaceMember.workspace_id == workspace_id, WorkspaceMember.role == "owner",
        WorkspaceMember.status == "active")))


def notify_owners(db: Session, workspace_id: str, kind: str, title: str, body: str) -> None:
    from .notifications import notify
    for owner in owners(db, workspace_id):
        notify(db, owner.id, kind, title, body, workspace_id)


def trial_eligibility(db: Session, user: User, segment: str) -> tuple[bool, str]:
    settings = get_setting(db, "trial")
    if not settings.get("enabled", True):
        return False, "Free trials are not available right now."
    claimed = db.scalar(select(TrialClaim.id).where(
        TrialClaim.segment == segment,
        (TrialClaim.user_id == user.id) | (TrialClaim.email_key == email_key(user.email))))
    if claimed:
        return False, "You have already used your free trial."
    return True, ""


def _choose_plan(db: Session, workspace: Workspace, plan: SubscriptionPlan, interval: str) -> None:
    if interval not in INTERVAL_DAYS:
        raise errors.invalid("invalid_interval", "Choose monthly or annual billing.")
    if plan.segment != segment_for(workspace):
        raise errors.invalid("wrong_segment", "That plan is for a different kind of workspace.")
    if not plan.is_active:
        raise errors.conflict("plan_unavailable", "That plan is no longer offered.")


def after_workspace_created(db: Session, workspace: Workspace, user: User) -> None:
    """New workspaces start without a plan: the owner picks one (trial or
    paid) next. Kept as a hook so tests can give fixtures a subscription."""


def start_trial(db: Session, workspace: Workspace, user: User, plan: SubscriptionPlan,
                interval: str = "month", now: datetime | None = None,
                check_eligibility: bool = True) -> WorkspaceSubscription:
    now = now or utcnow()
    _choose_plan(db, workspace, plan, interval)
    if subscription_for(db, workspace.id) is not None:
        raise errors.conflict("subscription_exists", "This workspace already has a subscription.")
    segment = segment_for(workspace)
    if check_eligibility:
        ok, reason = trial_eligibility(db, user, segment)
        if not ok:
            raise errors.conflict("trial_not_available", reason + " Choose a plan to subscribe.")
    days = get_setting(db, "trial")["days"]
    sub = WorkspaceSubscription(
        workspace_id=workspace.id, plan_id=plan.id, billing_interval=interval, status="trialing",
        trial_started_at=now, trial_ends_at=now + timedelta(days=days),
        current_period_start=now, current_period_end=now + timedelta(days=days))
    db.add(sub)
    db.flush()
    if check_eligibility:
        db.add(TrialClaim(email_key=email_key(user.email), segment=segment, user_id=user.id,
                          workspace_id=workspace.id))
    _event(db, sub, "trial_started", None, "trialing", user, plan=plan.code, days=days)
    db.flush()
    return sub


def _period_end(start: datetime, interval: str) -> datetime:
    """Calendar months/years, clamped to the month's last day."""
    import calendar
    months = 12 if interval == "year" else 1
    month_index = start.month - 1 + months
    year, month = start.year + month_index // 12, month_index % 12 + 1
    day = min(start.day, calendar.monthrange(year, month)[1])
    return start.replace(year=year, month=month, day=day)


def _new_transaction(db: Session, sub: WorkspaceSubscription, plan: SubscriptionPlan, interval: str,
                     kind: str, amount: int, provider: str, user: User | None,
                     period_start: datetime | None = None, period_end: datetime | None = None
                     ) -> PaymentTransaction:
    tx = PaymentTransaction(workspace_id=sub.workspace_id, subscription_id=sub.id, plan_id=plan.id,
                            billing_interval=interval, kind=kind, amount_cents=amount,
                            currency=plan.currency, status="pending", provider=provider,
                            period_start=period_start, period_end=period_end,
                            initiated_by_user_id=user.id if user else None)
    db.add(tx)
    db.flush()
    return tx


def _customer(db: Session, workspace: Workspace, gateway, user: User | None) -> BillingCustomer:
    customer = db.scalar(select(BillingCustomer).where(BillingCustomer.workspace_id == workspace.id))
    if customer is not None and customer.provider == gateway.name:
        return customer
    email = user.email if user else (owners(db, workspace.id) or [None])[0].email
    ref = gateway.create_customer(workspace_id=workspace.id, name=workspace.name, email=email)
    if customer is None:
        customer = BillingCustomer(workspace_id=workspace.id, provider=gateway.name,
                                   provider_customer_id=ref)
        db.add(customer)
    else:  # switched provider: start a fresh customer record there
        customer.provider, customer.provider_customer_id = gateway.name, ref
        customer.payment_method_ref, customer.payment_method_label = None, ""
    db.flush()
    return customer


def _open_checkout(db: Session, workspace: Workspace, tx: PaymentTransaction, user: User,
                   description: str) -> PaymentTransaction:
    from .payment_gateways import get_gateway
    gateway = get_gateway(tx.provider)
    customer = _customer(db, workspace, gateway, user)
    result = gateway.create_checkout(tx=tx, customer_ref=customer.provider_customer_id,
                                     description=description, customer_email=user.email)
    tx.provider_ref = result.provider_ref
    tx.checkout_url = result.checkout_url
    db.flush()
    return tx


def begin_checkout(db: Session, workspace: Workspace, user: User, plan: SubscriptionPlan,
                   interval: str, now: datetime | None = None) -> PaymentTransaction:
    """Pay for a plan: first payment, converting a trial, or coming back
    after expiry/suspension. Nothing changes until the provider confirms."""
    from .payment_gateways import active_provider
    now = now or utcnow()
    _choose_plan(db, workspace, plan, interval)
    sub = subscription_for(db, workspace.id, lock=True)
    if sub is None:
        sub = WorkspaceSubscription(workspace_id=workspace.id, plan_id=plan.id,
                                    billing_interval=interval, status="expired", expired_at=now)
        db.add(sub)
        db.flush()
        _event(db, sub, "created_for_checkout", None, "expired", user, plan=plan.code)
    if sub.status == "active":
        raise errors.conflict("already_active", "Your subscription is active. Use change plan instead.")
    if sub.status == "cancelled" and access_level(sub, now)[0] == "full":
        raise errors.conflict("resume_instead", "Your subscription is still running. Resume it instead.")
    # Close earlier unfinished checkouts so only one is open at a time.
    for old in db.scalars(select(PaymentTransaction).where(
            PaymentTransaction.subscription_id == sub.id, PaymentTransaction.status == "pending",
            PaymentTransaction.kind.in_(("initial", "reactivation")))):
        old.status, old.failure_reason = "cancelled", "Replaced by a newer checkout."
    kind = "initial" if sub.status == "trialing" or not _has_paid(db, sub) else "reactivation"
    tx = _new_transaction(db, sub, plan, interval, kind, price_for(plan, interval), active_provider(),
                          user)
    _event(db, sub, "checkout_started", sub.status, sub.status, user, plan=plan.code,
           interval=interval, amount_cents=tx.amount_cents, transaction_id=tx.id)
    return _open_checkout(db, workspace, tx, user, f"{plan.name} ({'annual' if interval == 'year' else 'monthly'})")


def _has_paid(db: Session, sub: WorkspaceSubscription) -> bool:
    return bool(db.scalar(select(PaymentTransaction.id).where(
        PaymentTransaction.subscription_id == sub.id, PaymentTransaction.status.in_(
            ("succeeded", "refunded", "partially_refunded")))))


def over_limits(db: Session, workspace: Workspace, plan: SubscriptionPlan) -> list[dict]:
    counts = usage(db, workspace)
    result = []
    for key, value in limits_of(plan).items():
        used = counts[USAGE_FOR_LIMIT[key]]
        if value is not None and used > value:
            result.append({"limit": key, "label": LIMITS[key], "used": used, "allowed": value})
    return result


def change_plan(db: Session, workspace: Workspace, user: User, plan: SubscriptionPlan,
                interval: str, now: datetime | None = None) -> dict:
    """Upgrade now (after paying the prorated difference), downgrade or change
    interval at the end of the paid period. During a trial it switches at once."""
    from .payment_gateways import active_provider
    now = now or utcnow()
    _choose_plan(db, workspace, plan, interval)
    sub = subscription_for(db, workspace.id, lock=True)
    if sub is None:
        raise errors.conflict("no_subscription", "Choose a plan first.")
    warnings = over_limits(db, workspace, plan)
    if sub.status == "trialing" and access_level(sub, now)[0] == "full":
        old = sub.plan.code
        sub.plan_id, sub.billing_interval = plan.id, interval
        sub.scheduled_plan_id = sub.scheduled_interval = None
        _event(db, sub, "plan_changed", "trialing", "trialing", user, from_plan=old, to_plan=plan.code,
               interval=interval, during_trial=True)
        db.flush()
        db.refresh(sub)
        return {"effective": "now", "transaction": None, "over_limits": warnings}
    if sub.status not in ("active", "past_due"):
        raise errors.conflict("checkout_instead",
                              "Your subscription is not active. Choose a plan and pay to continue.")
    if sub.status == "past_due":
        raise errors.conflict("settle_first", "Settle the overdue payment before changing plan.")
    if plan.id == sub.plan_id and interval == sub.billing_interval:
        if sub.scheduled_plan_id:
            sub.scheduled_plan_id = sub.scheduled_interval = None
            _event(db, sub, "scheduled_change_cleared", "active", "active", user)
            return {"effective": "now", "transaction": None, "over_limits": []}
        raise errors.conflict("same_plan", "You are already on this plan.")

    current_price = price_for(sub.plan, sub.billing_interval)
    is_upgrade = (interval == sub.billing_interval
                  and price_for(plan, interval) > current_price)
    if not is_upgrade:
        sub.scheduled_plan_id, sub.scheduled_interval = plan.id, interval
        _event(db, sub, "change_scheduled", "active", "active", user, to_plan=plan.code,
               interval=interval, effective_at=as_utc(sub.current_period_end).isoformat())
        return {"effective": "period_end", "transaction": None, "over_limits": warnings}

    start, end = as_utc(sub.current_period_start), as_utc(sub.current_period_end)
    remaining = max(0.0, (end - now).total_seconds()) / max(1.0, (end - start).total_seconds())
    amount = round((price_for(plan, interval) - current_price) * remaining)
    if amount < MIN_CHARGE_CENTS:
        old = sub.plan.code
        sub.plan_id = plan.id
        sub.scheduled_plan_id = sub.scheduled_interval = None
        _event(db, sub, "plan_changed", "active", "active", user, from_plan=old, to_plan=plan.code,
               prorated_cents=amount, charged=False)
        db.flush()
        db.refresh(sub)
        return {"effective": "now", "transaction": None, "over_limits": warnings}
    for old_tx in db.scalars(select(PaymentTransaction).where(
            PaymentTransaction.subscription_id == sub.id, PaymentTransaction.status == "pending",
            PaymentTransaction.kind == "upgrade")):
        old_tx.status, old_tx.failure_reason = "cancelled", "Replaced by a newer upgrade."
    tx = _new_transaction(db, sub, plan, interval, "upgrade", amount, active_provider(), user,
                          period_start=now, period_end=end)
    _event(db, sub, "upgrade_started", "active", "active", user, to_plan=plan.code,
           amount_cents=amount, transaction_id=tx.id)
    tx = _open_checkout(db, workspace, tx, user, f"Upgrade to {plan.name} (rest of current period)")
    return {"effective": "after_payment", "transaction": tx, "over_limits": warnings}


def cancel(db: Session, workspace: Workspace, user: User, reason: str = "",
           now: datetime | None = None) -> WorkspaceSubscription:
    now = now or utcnow()
    sub = subscription_for(db, workspace.id, lock=True)
    if sub is None or sub.status in ("cancelled", "expired"):
        raise errors.conflict("not_cancellable", "There is no running subscription to cancel.")
    if sub.status == "trialing":
        sub.current_period_end = sub.trial_ends_at
    sub.cancelled_at, sub.cancel_reason = now, reason[:300]
    sub.scheduled_plan_id = sub.scheduled_interval = None
    if sub.status in ("past_due", "suspended"):
        # Nothing was paid for the current period, so access ends now.
        sub.current_period_end = now
        sub.grace_ends_at = sub.next_retry_at = None
    _set_status(db, sub, "cancelled", "cancelled", user, reason=reason[:300],
                access_until=as_utc(sub.current_period_end).isoformat())
    notify_owners(db, workspace.id, "subscription_cancelled", "Subscription cancelled",
                  f"{workspace.name} keeps full access until "
                  f"{as_utc(sub.current_period_end):%d %b %Y}. Nothing is deleted.")
    return sub


def resume(db: Session, workspace: Workspace, user: User, now: datetime | None = None) -> WorkspaceSubscription:
    now = now or utcnow()
    sub = subscription_for(db, workspace.id, lock=True)
    if sub is None or sub.status != "cancelled" or access_level(sub, now)[0] != "full":
        raise errors.conflict("not_resumable", "Only a cancelled subscription that is still running can be resumed.")
    back = "trialing" if sub.trial_ends_at and as_utc(sub.trial_ends_at) > now and not _has_paid(db, sub) else "active"
    sub.cancelled_at, sub.cancel_reason = None, ""
    _set_status(db, sub, back, "resumed", user)
    return sub


# ----------------------------------------------------------- payments


def issue_invoice(db: Session, tx: PaymentTransaction, now: datetime) -> Invoice:
    existing = db.scalar(select(Invoice).where(Invoice.transaction_id == tx.id))
    if existing is not None:
        return existing
    workspace = db.get(Workspace, tx.workspace_id)
    owner = (owners(db, tx.workspace_id) or [None])[0]
    label = {"initial": "Subscription", "reactivation": "Subscription", "renewal": "Renewal",
             "upgrade": "Upgrade"}[tx.kind]
    interval = "annual" if tx.billing_interval == "year" else "monthly"
    invoice = Invoice(
        number=f"FC-{now:%Y%m}-{tx.id.replace('-', '')[:8].upper()}", workspace_id=tx.workspace_id,
        subscription_id=tx.subscription_id, transaction_id=tx.id, status="paid",
        description=f"{label}: {tx.plan.name} ({interval})", plan_name=tx.plan.name,
        amount_cents=tx.amount_cents, currency=tx.currency, period_start=tx.period_start,
        period_end=tx.period_end, billed_to_name=owner.display_name if owner else "",
        billed_to_email=owner.email if owner else "", workspace_name=workspace.name, issued_at=now)
    db.add(invoice)
    db.flush()
    return invoice


def _clear_dunning(sub: WorkspaceSubscription) -> None:
    sub.past_due_since = sub.grace_ends_at = sub.next_retry_at = None
    sub.retry_count = 0
    sub.suspended_at, sub.suspended_reason = None, ""
    sub.expired_at = None
    sub.cancelled_at, sub.cancel_reason = None, ""


def payment_succeeded(db: Session, tx: PaymentTransaction, now: datetime,
                      payment_method_ref: str | None = None, payment_method_label: str = "") -> None:
    """Only called from verified provider events (see webhooks.process_event)."""
    # Providers may report the saved method in a later event than the
    # payment itself (Stripe: checkout.session.completed, then
    # payment_intent.succeeded), so remember it even if already applied.
    if payment_method_ref:
        customer = db.scalar(select(BillingCustomer).where(BillingCustomer.workspace_id == tx.workspace_id))
        if customer is not None and customer.provider == tx.provider:
            customer.payment_method_ref = payment_method_ref
            customer.payment_method_label = payment_method_label[:60]
    if tx.status in ("succeeded", "refunded", "partially_refunded"):
        return  # already applied: duplicate or out-of-order event
    sub = db.get(WorkspaceSubscription, tx.subscription_id, with_for_update=True)
    tx.status, tx.completed_at, tx.failure_reason = "succeeded", now, ""
    before = sub.status
    if tx.kind in ("initial", "reactivation"):
        keeps_trial = False
        if sub.status == "active" and as_utc(sub.current_period_end) > now and sub.plan_id == tx.plan_id:
            start = as_utc(sub.current_period_end)  # paid twice: stack the period
        elif sub.status in ("trialing", "cancelled") and sub.trial_ends_at and as_utc(sub.trial_ends_at) > now \
                and not _has_paid_other(db, sub, tx):
            start, keeps_trial = as_utc(sub.trial_ends_at), True  # keep the remaining trial days
        else:
            start = now
        # A checkout replaces any renewal still waiting for payment.
        for other in db.scalars(select(PaymentTransaction).where(
                PaymentTransaction.subscription_id == sub.id, PaymentTransaction.status == "pending",
                PaymentTransaction.kind == "renewal")):
            other.status, other.failure_reason = "cancelled", "Superseded by a new payment."
        sub.plan_id, sub.billing_interval = tx.plan_id, tx.billing_interval
        sub.current_period_start = now if keeps_trial else start
        sub.current_period_end = _period_end(start, tx.billing_interval)
        sub.scheduled_plan_id = sub.scheduled_interval = None
        tx.period_start, tx.period_end = start, sub.current_period_end
        _clear_dunning(sub)
        sub.provider = tx.provider
        _set_status(db, sub, "active", "payment_succeeded", None, transaction_id=tx.id,
                    amount_cents=tx.amount_cents, previous_status=before)
    elif tx.kind == "renewal":
        start, end = as_utc(tx.period_start), as_utc(tx.period_end)
        if end is None or end <= now:  # paid long after the period: start afresh
            start, end = now, _period_end(now, tx.billing_interval)
            tx.period_start, tx.period_end = start, end
        sub.current_period_start, sub.current_period_end = start, end
        _clear_dunning(sub)
        _set_status(db, sub, "active", "renewed", None, transaction_id=tx.id, amount_cents=tx.amount_cents)
    elif tx.kind == "upgrade":
        old = sub.plan.code
        sub.plan_id = tx.plan_id
        sub.scheduled_plan_id = sub.scheduled_interval = None
        _event(db, sub, "plan_changed", sub.status, sub.status, None, from_plan=old,
               to_plan=tx.plan.code, transaction_id=tx.id, charged=True)
    db.flush()
    issue_invoice(db, tx, now)
    db.refresh(sub)
    notify_owners(db, tx.workspace_id, "payment_succeeded", "Payment received",
                  f"{money(tx.amount_cents, tx.currency)} for {tx.plan.name}. "
                  f"Paid until {as_utc(sub.current_period_end):%d %b %Y}.")


def _has_paid_other(db: Session, sub: WorkspaceSubscription, tx: PaymentTransaction) -> bool:
    return bool(db.scalar(select(PaymentTransaction.id).where(
        PaymentTransaction.subscription_id == sub.id, PaymentTransaction.id != tx.id,
        PaymentTransaction.status.in_(("succeeded", "refunded", "partially_refunded")))))


def payment_failed(db: Session, tx: PaymentTransaction, now: datetime, reason: str) -> None:
    if tx.status != "pending":
        return  # a late failure never undoes a success
    sub = db.get(WorkspaceSubscription, tx.subscription_id, with_for_update=True)
    workspace = db.get(Workspace, tx.workspace_id)
    tx.status, tx.completed_at, tx.failure_reason = "failed", now, (reason or "Payment failed.")[:300]
    _event(db, sub, "payment_failed", sub.status, sub.status, None, transaction_id=tx.id,
           payment_kind=tx.kind, reason=tx.failure_reason)
    if tx.kind == "renewal" and sub.status in ("active", "past_due"):
        _enter_past_due(db, sub, now)
    notify_owners(db, tx.workspace_id, "payment_failed", "Payment failed",
                  f"{money(tx.amount_cents, tx.currency)} for {workspace.name} could not be taken: "
                  f"{tx.failure_reason}" + (
                      f" Full access continues until {as_utc(sub.grace_ends_at):%d %b %Y}."
                      if sub.status == "past_due" and sub.grace_ends_at else ""))


def _enter_past_due(db: Session, sub: WorkspaceSubscription, now: datetime) -> None:
    retry_days = get_setting(db, "retry")["days_after_failure"]
    if sub.status != "past_due":
        sub.past_due_since = now
        sub.grace_ends_at = now + timedelta(days=get_setting(db, "grace")["days"])
        sub.retry_count = 0
        _set_status(db, sub, "past_due", "past_due", None,
                    grace_ends_at=as_utc(sub.grace_ends_at).isoformat())
    since = as_utc(sub.past_due_since)
    upcoming = [since + timedelta(days=d) for d in retry_days if since + timedelta(days=d) > now]
    grace = as_utc(sub.grace_ends_at)
    sub.next_retry_at = upcoming[0] if upcoming and upcoming[0] < grace else None


def payment_pending(db: Session, tx: PaymentTransaction, provider_payment_ref: str | None) -> None:
    if provider_payment_ref and not tx.provider_payment_ref:
        tx.provider_payment_ref = provider_payment_ref


def refund_recorded(db: Session, tx: PaymentTransaction, refunded_total_cents: int, now: datetime) -> None:
    """Providers report the total refunded so far, so repeats are harmless.
    A refund does not change access by itself; the administrator decides."""
    total = min(tx.amount_cents, max(tx.refunded_cents, refunded_total_cents))
    if total == tx.refunded_cents:
        return
    tx.refunded_cents = total
    tx.status = "refunded" if total >= tx.amount_cents else "partially_refunded"
    invoice = db.scalar(select(Invoice).where(Invoice.transaction_id == tx.id))
    if invoice is not None:
        invoice.refunded_cents, invoice.status = total, tx.status
    sub = db.get(WorkspaceSubscription, tx.subscription_id)
    _event(db, sub, "refunded", sub.status, sub.status, None, transaction_id=tx.id,
           refunded_cents=total)


def request_refund(db: Session, actor: User, tx: PaymentTransaction, amount_cents: int | None) -> PaymentTransaction:
    from .payment_gateways import get_gateway
    if tx.status not in ("succeeded", "partially_refunded"):
        raise errors.conflict("not_refundable", "Only successful payments can be refunded.")
    available = tx.amount_cents - tx.refunded_cents
    amount = available if amount_cents is None else amount_cents
    if amount <= 0 or amount > available:
        raise errors.invalid("invalid_amount", f"You can refund up to {money(available, tx.currency)}.")
    gateway = get_gateway(tx.provider)
    if not gateway.supports_refunds:
        raise errors.conflict("refunds_unsupported", "This payment provider does not support refunds here.")
    result = gateway.refund(tx=tx, amount_cents=amount)
    _admin_audit(db, actor, "billing.refund_requested", "payment_transaction", tx.id, tx.workspace_id,
                 amount_cents=amount)
    if result.immediate_event is not None:
        from .webhooks import process_event
        process_event(db, gateway, result.immediate_event)
    return tx


# ------------------------------------------------------------- admin


def admin_suspend(db: Session, actor: User, sub: WorkspaceSubscription, reason: str,
                  now: datetime | None = None) -> WorkspaceSubscription:
    now = now or utcnow()
    if sub.status in ("suspended", "expired"):
        raise errors.conflict("already_inactive", f"This subscription is already {sub.status}.")
    sub.suspended_at, sub.suspended_reason = now, reason[:300]
    sub.next_retry_at = None
    _set_status(db, sub, "suspended", "suspended_by_admin", actor, reason=reason[:300])
    _admin_audit(db, actor, "billing.subscription_suspended", "workspace_subscription", sub.id,
                 sub.workspace_id, reason=reason[:300])
    notify_owners(db, sub.workspace_id, "subscription_suspended", "Subscription suspended",
                  "Your workspace is read-only for now. Your data is safe. "
                  + (f"Reason: {reason}" if reason else "Contact support for details."))
    return sub


def admin_reinstate(db: Session, actor: User, sub: WorkspaceSubscription,
                    now: datetime | None = None) -> WorkspaceSubscription:
    now = now or utcnow()
    if sub.status != "suspended":
        raise errors.conflict("not_suspended", "Only a suspended subscription can be reinstated.")
    paid_through = as_utc(sub.current_period_end)
    back = "active" if paid_through and paid_through > now and _has_paid(db, sub) else (
        "trialing" if sub.trial_ends_at and as_utc(sub.trial_ends_at) > now else "expired")
    _clear_dunning(sub)
    if back == "expired":
        sub.expired_at = now
    _set_status(db, sub, back, "reinstated_by_admin", actor)
    _admin_audit(db, actor, "billing.subscription_reinstated", "workspace_subscription", sub.id,
                 sub.workspace_id, status=back)
    return sub


# ------------------------------------------------------------- the cycle


def _once(db: Session, sub: WorkspaceSubscription, kind: str) -> bool:
    """True the first time a reminder kind is seen for this subscription."""
    seen = db.scalar(select(SubscriptionEvent.id).where(
        SubscriptionEvent.subscription_id == sub.id, SubscriptionEvent.kind == kind))
    if seen:
        return False
    _event(db, sub, kind, sub.status, sub.status)
    return True


def _charge_renewal(db: Session, sub: WorkspaceSubscription, now: datetime, retry: bool) -> str:
    """Create (or retry) the renewal payment for the current unpaid period."""
    from .payment_gateways import active_provider, get_gateway
    from .webhooks import process_event
    workspace = db.get(Workspace, sub.workspace_id)
    # The unpaid period starts where the last paid one ended (retries too).
    period_start = as_utc(sub.current_period_end) or now
    plan, interval = sub.plan, sub.billing_interval
    amount = price_for(plan, interval)
    provider = sub.provider or active_provider()
    gateway = get_gateway(provider)
    customer = db.scalar(select(BillingCustomer).where(BillingCustomer.workspace_id == sub.workspace_id))
    pending = db.scalar(select(PaymentTransaction).where(
        PaymentTransaction.subscription_id == sub.id, PaymentTransaction.kind == "renewal",
        PaymentTransaction.status == "pending"))
    if pending is not None and not retry:
        return "already_pending"
    if pending is not None:
        pending.status, pending.failure_reason = "cancelled", "Replaced by a retry."
    tx = _new_transaction(db, sub, plan, interval, "renewal", amount, provider, None,
                          period_start=period_start, period_end=_period_end(period_start, interval))
    if (gateway.supports_saved_methods and customer is not None and customer.provider == provider
            and customer.payment_method_ref):
        result = gateway.charge_saved(tx=tx, customer_ref=customer.provider_customer_id,
                                      payment_method_ref=customer.payment_method_ref,
                                      description=f"{plan.name} renewal")
        tx.provider_ref = result.provider_ref
        db.flush()
        if result.immediate_event is not None:
            process_event(db, gateway, result.immediate_event, now)
        return "charged"
    # No saved method (or the provider cannot charge one): send a payment link.
    owner = (owners(db, sub.workspace_id) or [None])[0]
    if owner is not None:
        customer = _customer(db, workspace, gateway, owner)
        result = gateway.create_checkout(tx=tx, customer_ref=customer.provider_customer_id,
                                         description=f"{plan.name} renewal", customer_email=owner.email)
        tx.provider_ref, tx.checkout_url = result.provider_ref, result.checkout_url
    if sub.status == "active":
        _enter_past_due(db, sub, now)
    notify_owners(db, sub.workspace_id, "renewal_due", "Renewal payment due",
                  f"Pay {money(amount, plan.currency)} for {plan.name} in Billing to keep full access.")
    return "link_sent"


def run_billing_cycle(db: Session, now: datetime | None = None) -> dict[str, int]:
    """Move subscriptions through their lifecycle. Safe to run as often as
    you like: each step checks the current state first."""
    now = now or utcnow()
    counts = {"trial_reminders": 0, "trials_expired": 0, "renewals": 0, "retries": 0,
              "suspended": 0, "expired": 0, "changes_applied": 0, "renewal_reminders": 0}
    reminders = get_setting(db, "reminders")
    retention_days = get_setting(db, "retention")["days_before_expiry"]
    subs = list(db.scalars(select(WorkspaceSubscription).where(
        WorkspaceSubscription.status.in_(("trialing", "active", "past_due", "suspended", "cancelled")))))
    for sub in subs:
        workspace = db.get(Workspace, sub.workspace_id)
        if sub.status == "trialing":
            end = as_utc(sub.trial_ends_at)
            if now >= end:
                sub.expired_at = now
                _set_status(db, sub, "expired", "trial_ended")
                notify_owners(db, sub.workspace_id, "trial_ended", "Your free trial has ended",
                              f"{workspace.name} is now read-only. Choose a plan to continue; "
                              "nothing has been deleted.")
                counts["trials_expired"] += 1
                continue
            for days in sorted(reminders.get("trial_days_before", []), reverse=True):
                if now >= end - timedelta(days=days) and _once(db, sub, f"trial_reminder_{days}d"):
                    left = max(1, round((end - now).total_seconds() / 86400))
                    notify_owners(db, sub.workspace_id, "trial_ending", "Your free trial is ending",
                                  f"{left} day{'s' if left != 1 else ''} left on {sub.plan.name}. "
                                  "Choose a plan in Billing to keep everything running.")
                    counts["trial_reminders"] += 1
                    break
        elif sub.status == "active":
            end = as_utc(sub.current_period_end)
            if now >= end:
                if sub.scheduled_plan_id:
                    old = sub.plan.code
                    sub.plan_id = sub.scheduled_plan_id
                    sub.billing_interval = sub.scheduled_interval or sub.billing_interval
                    sub.scheduled_plan_id = sub.scheduled_interval = None
                    db.flush()
                    db.refresh(sub)
                    _event(db, sub, "plan_changed", "active", "active", None, from_plan=old,
                           to_plan=sub.plan.code, scheduled=True)
                    notify_owners(db, sub.workspace_id, "plan_changed", "Plan changed",
                                  f"{workspace.name} is now on {sub.plan.name}.")
                    counts["changes_applied"] += 1
                _charge_renewal(db, sub, now, retry=False)
                counts["renewals"] += 1
                continue
            customer = db.scalar(select(BillingCustomer).where(BillingCustomer.workspace_id == sub.workspace_id))
            if customer is None or not customer.payment_method_ref:
                for days in sorted(reminders.get("renewal_days_before", []), reverse=True):
                    if now >= end - timedelta(days=days) and _once(
                            db, sub, f"renewal_reminder_{end:%Y%m%d}_{days}d"):
                        notify_owners(db, sub.workspace_id, "renewal_due", "Renewal coming up",
                                      f"{sub.plan.name} renews on {end:%d %b %Y}. "
                                      "You will get a payment link in Billing.")
                        counts["renewal_reminders"] += 1
                        break
        elif sub.status == "past_due":
            grace = as_utc(sub.grace_ends_at)
            if grace is None or now >= grace:
                sub.suspended_at, sub.suspended_reason = now, "Payment overdue after the grace period."
                sub.next_retry_at = None
                _set_status(db, sub, "suspended", "suspended_for_non_payment")
                notify_owners(db, sub.workspace_id, "subscription_suspended", "Subscription suspended",
                              f"{workspace.name} is read-only until payment is made. Nothing is deleted.")
                counts["suspended"] += 1
            elif sub.next_retry_at and now >= as_utc(sub.next_retry_at):
                sub.retry_count += 1
                _charge_renewal(db, sub, now, retry=True)
                db.refresh(sub)
                if sub.status == "past_due":
                    _enter_past_due(db, sub, now)
                counts["retries"] += 1
        elif sub.status == "suspended":
            since = as_utc(sub.suspended_at) or now
            if now >= since + timedelta(days=retention_days):
                sub.expired_at = now
                _set_status(db, sub, "expired", "expired_after_suspension")
                notify_owners(db, sub.workspace_id, "subscription_expired", "Subscription expired",
                              f"{workspace.name} remains read-only and its data is kept. "
                              "Choose a plan to continue.")
                counts["expired"] += 1
        elif sub.status == "cancelled":
            until = access_until(sub)
            if until is None or now >= until:
                sub.expired_at = now
                _set_status(db, sub, "expired", "expired_after_cancellation")
                counts["expired"] += 1
    db.flush()
    return counts


# --------------------------------------------------------------- analytics


def platform_overview(db: Session, now: datetime | None = None) -> dict:
    now = now or utcnow()
    subs = list(db.scalars(select(WorkspaceSubscription)))
    by_status = {status: 0 for status in ("trialing", "active", "past_due", "suspended", "cancelled",
                                          "expired")}
    by_plan: dict[str, dict] = {}
    by_segment = {"trainer": 0, "gym": 0}
    mrr = 0
    for sub in subs:
        by_status[sub.status] += 1
        entry = by_plan.setdefault(sub.plan.code, {"code": sub.plan.code, "name": sub.plan.name,
                                                   "segment": sub.plan.segment, "count": 0, "paying": 0})
        entry["count"] += 1
        by_segment[sub.plan.segment] += 1
        paying = sub.status == "active" or (sub.status == "past_due") or (
            sub.status == "cancelled" and _has_paid(db, sub) and access_level(sub, now)[0] == "full")
        if paying:
            entry["paying"] += 1
            price = price_for(sub.plan, sub.billing_interval)
            mrr += price if sub.billing_interval == "month" else round(price / 12)
    workspaces = db.scalar(select(func.count()).select_from(Workspace)) or 0
    since = now - timedelta(days=30)
    tx_30 = list(db.scalars(select(PaymentTransaction).where(PaymentTransaction.created_at >= since)))
    succeeded = [t for t in tx_30 if t.status in ("succeeded", "refunded", "partially_refunded")]
    cancellations = db.scalar(select(func.count()).select_from(SubscriptionEvent).where(
        SubscriptionEvent.kind == "cancelled", SubscriptionEvent.created_at >= since)) or 0
    base = by_status["active"] + by_status["past_due"] + by_status["cancelled"] + cancellations
    return {
        "total_workspaces": workspaces,
        "workspaces_without_subscription": max(0, workspaces - len(subs)),
        "trainer_subscriptions": by_segment["trainer"],
        "gym_subscriptions": by_segment["gym"],
        "by_status": by_status,
        "mrr_cents": mrr,
        "arr_cents": mrr * 12,
        "currency": "MYR",
        "by_plan": sorted(by_plan.values(), key=lambda p: (p["segment"], p["code"])),
        "payments_30d": {
            "succeeded": len(succeeded),
            "failed": sum(1 for t in tx_30 if t.status == "failed"),
            "pending": sum(1 for t in tx_30 if t.status == "pending"),
            "collected_cents": sum(t.amount_cents - t.refunded_cents for t in succeeded),
            "refunded_cents": sum(t.refunded_cents for t in tx_30),
        },
        "cancellations_30d": cancellations,
        "cancellation_rate_30d": round(cancellations / base, 3) if base else None,
        "total_users": db.scalar(select(func.count()).select_from(User)) or 0,
        "new_registrations_30d": db.scalar(
            select(func.count()).select_from(User).where(User.created_at >= since)) or 0,
        "recent_activity": _recent_activity(db),
    }


_ACTIVITY_TEXT = {
    "trial_started": "started a free trial",
    "payment_succeeded": "paid an invoice",
    "payment_failed": "had a payment fail",
    "plan_changed": "changed plan",
    "renewed": "renewed their subscription",
    "cancelled": "cancelled their subscription",
    "refunded": "was refunded",
    "past_due": "is past due",
    "trial_ended": "reached the end of their trial",
    "suspended_for_non_payment": "was suspended for non-payment",
    "suspended_by_admin": "was suspended by an admin",
}


def _recent_activity(db: Session, limit: int = 10) -> list[dict]:
    """Latest sign-ups, new workspaces and notable subscription changes,
    newest first. Names only: no email addresses leave this summary."""
    items: list[tuple[datetime, str, str]] = []
    for user in db.scalars(select(User).order_by(User.created_at.desc()).limit(limit)):
        items.append((user.created_at, "user_registered", f"{user.display_name or 'A new user'} signed up"))
    for ws in db.scalars(select(Workspace).order_by(Workspace.created_at.desc()).limit(limit)):
        kind = "gym" if ws.type == "gym" else "trainer workspace"
        items.append((ws.created_at, "workspace_created", f"{ws.name} was created ({kind})"))
    events = db.execute(
        select(SubscriptionEvent, Workspace.name)
        .join(Workspace, Workspace.id == SubscriptionEvent.workspace_id)
        .where(SubscriptionEvent.kind.in_(_ACTIVITY_TEXT))
        .order_by(SubscriptionEvent.created_at.desc())
        .limit(limit)
    )
    for event, name in events:
        items.append((event.created_at, "subscription", f"{name} {_ACTIVITY_TEXT[event.kind]}"))

    def aware(at: datetime) -> datetime:
        return at if at.tzinfo else at.replace(tzinfo=timezone.utc)

    items.sort(key=lambda item: aware(item[0]), reverse=True)
    return [{"kind": kind, "text": text, "at": aware(at).isoformat()} for at, kind, text in items[:limit]]

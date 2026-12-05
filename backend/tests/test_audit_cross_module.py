"""Audit after the disconnection and booking modules: authentication, roles,
workspace isolation, relationships and dashboards, across all modules.

World: two gyms (owner, manager, two trainers, four clients each) and two
independent trainers (one client each), all built through the real API.
"""

import hashlib
import json
from datetime import datetime, timedelta
from zoneinfo import ZoneInfo

import pytest
from sqlalchemy import text

from conftest import Actor, accept, invite, membership
from test_review_integration import build_gym, build_solo

ALL_TABLES = ["users", "workspaces", "workspace_members", "invitations",
              "connection_requests", "trainer_client_assignments", "audit_log",
              "trainer_schedules", "availability_rules", "availability_blocks",
              "appointments", "appointment_events"]
KL = ZoneInfo("Asia/Kuala_Lumpur")
HOURS = {"slot_minutes": 30, "durations": [60], "min_notice_minutes": 0, "max_days_ahead": 60,
         "weekly": [{"weekday": d, "start": "08:00", "end": "20:00"} for d in range(7)]}


def fingerprint(engine) -> str:
    digest = hashlib.sha256()
    with engine.connect() as conn:
        for table in ALL_TABLES:
            rows = conn.execute(text(f"SELECT * FROM {table}")).fetchall()
            digest.update(json.dumps(sorted(json.dumps(list(map(str, r))) for r in rows)).encode())
    return digest.hexdigest()


def day(offset=3):
    return datetime.now(KL).date() + timedelta(days=offset)


def at(d, hhmm):
    return f"{d.isoformat()}T{hhmm}:00+08:00"


def clients_of(person, ws):
    response = person.get(f"/workspaces/{ws}/clients")
    assert response.status_code == 200, response.text
    return response.json()


@pytest.fixture
def world(actor):
    w = {"gym1": build_gym(actor, "a1", "Alpha Gym"), "gym2": build_gym(actor, "b2", "Beta Gym"),
         "solo1": build_solo(actor, "c3", "Sara Lee"), "solo2": build_solo(actor, "d4", "Raj Kumar")}
    for key in ("gym1", "gym2"):
        g = w[key]
        for trainer, member in zip(g["trainers"], g["trainer_members"]):
            assert trainer.put(f"/workspaces/{g['ws']}/trainers/{member['member_id']}/availability",
                               HOURS).status_code == 200
    for key in ("solo1", "solo2"):
        s = w[key]
        assert s["trainer"].put(
            f"/workspaces/{s['ws']}/trainers/{s['trainer_member']['member_id']}/availability",
            HOURS).status_code == 200
    # One pending and one confirmed booking per organisation.
    for key in w:
        org = w[key]
        trainer = org.get("trainer") or org["trainers"][0]
        trainer_id = (org.get("trainer_member") or org["trainer_members"][0])["member_id"]
        client = org.get("client") or org["clients"][0]
        pending = client.post(f"/workspaces/{org['ws']}/appointments",
                              {"trainer_member_id": trainer_id, "starts_at": at(day(), "10:00"),
                               "duration_minutes": 60})
        assert pending.status_code == 201, pending.text
        confirmed = client.post(f"/workspaces/{org['ws']}/appointments",
                                {"trainer_member_id": trainer_id, "starts_at": at(day(4), "10:00"),
                                 "duration_minutes": 60}).json()
        trainer.post(f"/workspaces/{org['ws']}/appointments/{confirmed['id']}/approve")
        org["appointments"] = [pending.json()["id"], confirmed["id"]]
        org["trainer_id"] = trainer_id
    return w


# ----------------------------------------------------------------- auth


def test_token_check_asks_firebase_about_revoked_and_disabled_accounts(monkeypatch):
    """A disabled or signed-out-everywhere account must lose access now,
    not when its current token expires."""
    import asyncio
    from fastapi import HTTPException
    from fastapi.security import HTTPAuthorizationCredentials
    from app import auth

    calls = []

    def verify(token, check_revoked=False):
        calls.append(check_revoked)
        if check_revoked:
            raise auth.firebase_auth.UserDisabledError("disabled")
        return {"uid": "u", "email_verified": True}

    monkeypatch.setattr(auth.firebase_auth, "verify_id_token", verify)
    with pytest.raises(HTTPException) as caught:
        asyncio.run(auth.require_firebase_user(
            HTTPAuthorizationCredentials(scheme="Bearer", credentials="t")))
    assert calls == [True]
    assert caught.value.status_code == 403


# ------------------------------------------- isolation across all modules


def _foreign(world, own):
    ids = {"ws": [], "trainers": [], "members": [], "appointments": [], "blocks": []}
    for key, org in world.items():
        if key == own:
            continue
        ids["ws"].append(org["ws"])
        ids["trainers"].append(org["trainer_id"])
        admin = org.get("owner") or org["trainer"]
        ids["members"] += [m["member_id"] for m in admin.get(f"/workspaces/{org['ws']}/members").json()]
        ids["appointments"] += org["appointments"]
        block = admin.post(f"/workspaces/{org['ws']}/trainers/{org['trainer_id']}/blocks",
                           {"start_date": day(20).isoformat()})
        ids["blocks"].append(block.json()["blocks"][0]["id"])
    return ids


ATTACKERS = [("gym1", "owner"), ("gym1", "manager"), ("gym1", "trainers", 1),
             ("gym1", "clients", 0), ("solo1", "trainer"), ("solo1", "client")]


@pytest.mark.parametrize("who", ATTACKERS, ids=lambda w: "-".join(map(str, w)))
def test_scheduling_and_platform_reject_foreign_ids_without_side_effects(world, engine, who):
    group, *path = who
    attacker = world[group]
    for step in path:
        attacker = attacker[step]
    own_ws, own_trainer = world[group]["ws"], world[group]["trainer_id"]
    foreign = _foreign(world, group)
    before = fingerprint(engine)
    d = day(5).isoformat()
    statuses = []

    for ws in foreign["ws"]:
        for trainer in foreign["trainers"]:
            base = f"/workspaces/{ws}/trainers/{trainer}"
            statuses += [
                attacker.get(f"{base}/availability").status_code,
                attacker.put(f"{base}/availability", HOURS).status_code,
                attacker.post(f"{base}/blocks", {"start_date": d}).status_code,
                attacker.get(f"{base}/slots", params={"from": d, "to": d, "duration": 60}).status_code,
                attacker.post(f"/workspaces/{ws}/appointments",
                              {"trainer_member_id": trainer, "starts_at": at(day(5), "09:00"),
                               "duration_minutes": 60}).status_code,
            ]
        statuses += [
            attacker.get(f"/workspaces/{ws}/appointments").status_code,
            attacker.get(f"/workspaces/{ws}/bookable-trainers").status_code,
            attacker.patch(f"/workspaces/{ws}/booking-settings",
                           {"allow_any_trainer_booking": True}).status_code,
            attacker.get(f"/workspaces/{ws}/dashboard").status_code,
        ]
        for a in foreign["appointments"]:
            statuses.append(attacker.get(f"/workspaces/{ws}/appointments/{a}").status_code)
    assert set(statuses) == {404}, statuses

    mixed = []
    for trainer in foreign["trainers"]:  # own workspace in the path
        base = f"/workspaces/{own_ws}/trainers/{trainer}"
        mixed += [
            attacker.get(f"{base}/availability").status_code,
            attacker.put(f"{base}/availability", HOURS).status_code,
            attacker.get(f"{base}/slots", params={"from": d, "to": d, "duration": 60}).status_code,
            attacker.post(f"/workspaces/{own_ws}/appointments",
                          {"trainer_member_id": trainer, "starts_at": at(day(5), "09:00"),
                           "duration_minutes": 60}).status_code,
        ]
    for a in foreign["appointments"]:
        for action in ("approve", "reject", "cancel", "complete"):
            mixed.append(attacker.post(f"/workspaces/{own_ws}/appointments/{a}/{action}",
                                       {}).status_code)
        mixed += [
            attacker.get(f"/workspaces/{own_ws}/appointments/{a}").status_code,
            attacker.post(f"/workspaces/{own_ws}/appointments/{a}/reschedule",
                          {"starts_at": at(day(6), "09:00"), "duration_minutes": 60}).status_code,
            attacker.post(f"/workspaces/{own_ws}/appointments/{a}/respond",
                          {"accept": True}).status_code,
            attacker.put(f"/workspaces/{own_ws}/appointments/{a}/notes",
                         {"notes": "x"}).status_code,
        ]
    for block in foreign["blocks"]:
        mixed.append(attacker.delete(
            f"/workspaces/{own_ws}/trainers/{own_trainer}/blocks/{block}").status_code)
    for member in foreign["members"]:
        mixed += [
            attacker.post(f"/workspaces/{own_ws}/appointments",
                          {"trainer_member_id": own_trainer, "client_member_id": member,
                           "starts_at": at(day(5), "09:00"), "duration_minutes": 60}).status_code,
            attacker.post(f"/workspaces/{own_ws}/clients/{member}/release").status_code,
        ]
    assert not ({200, 201, 204} & set(mixed)), mixed
    assert set(mixed) <= {403, 404, 422}, mixed
    assert fingerprint(engine) == before
    # Every organisation's own appointment lists still contain only their own.
    for key, org in world.items():
        admin = org.get("owner") or org["trainer"]
        ids = {a["id"] for a in admin.get(f"/workspaces/{org['ws']}/appointments").json()}
        assert ids == set(org["appointments"]), key


# ----------------------------------------------------- role matrix (gym)


def test_scheduling_permission_matrix_inside_one_gym(world, actor):
    g = world["gym1"]
    ws = g["ws"]
    t0, t1 = g["trainer_members"][0]["member_id"], g["trainer_members"][1]["member_id"]
    pending, confirmed = g["appointments"]
    outsider_client = actor("othergymclient")
    accept(outsider_client, invite(g["trainers"][1], ws, outsider_client.email, "client")["id"])

    expectations = [
        # (who, method, path, body, allowed status)
        (g["owner"], "get", f"/trainers/{t0}/availability", None, 200),
        (g["manager"], "put", f"/trainers/{t0}/availability", HOURS, 200),
        (g["trainers"][0], "put", f"/trainers/{t0}/availability", HOURS, 200),
        (g["trainers"][1], "put", f"/trainers/{t0}/availability", HOURS, 403),
        (g["clients"][0], "get", f"/trainers/{t0}/availability", None, 403),
        (g["trainers"][1], "get", f"/appointments/{pending}", None, 404),
        (outsider_client, "get", f"/appointments/{pending}", None, 404),
        (g["clients"][0], "get", f"/appointments/{pending}", None, 200),
        (g["trainers"][1], "post", f"/appointments/{pending}/approve", {}, 404),
        (g["clients"][0], "post", f"/appointments/{pending}/approve", {}, 403),
        (outsider_client, "post", f"/appointments/{confirmed}/cancel", {}, 404),
        (g["clients"][0], "put", f"/appointments/{confirmed}/notes", {"notes": "x"}, 403),
        (g["trainers"][1], "patch", "/booking-settings", {"allow_any_trainer_booking": True}, 403),
        (g["manager"], "post", f"/appointments/{pending}/approve", {}, 200),
    ]
    for person, method, path, body, status in expectations:
        call = getattr(person, method)
        response = call(f"/workspaces/{ws}{path}", body) if body is not None else call(
            f"/workspaces/{ws}{path}")
        assert response.status_code == status, (person.email, method, path, response.text)
    # Trainer 1 sees none of trainer 0's bookings; the manager sees all.
    assert g["trainers"][1].get(f"/workspaces/{ws}/appointments").json() == []
    assert len(g["manager"].get(f"/workspaces/{ws}/appointments").json()) == 2
    _ = t1


def test_removed_members_lose_scheduling_access_immediately(world):
    g = world["gym1"]
    ws, trainer_id = g["ws"], g["trainer_id"]
    client_row = next(c for c in clients_of(g["manager"], ws) if c["email"] == g["clients"][0].email)
    g["manager"].delete(f"/workspaces/{ws}/members/{client_row['member_id']}")
    client = g["clients"][0]
    for path in [f"/workspaces/{ws}/appointments", f"/workspaces/{ws}/bookable-trainers",
                 f"/workspaces/{ws}/appointments/{g['appointments'][1]}"]:
        assert client.get(path).status_code == 404
    assert client.get("/me/appointments").json() == []

    g["owner"].delete(f"/workspaces/{ws}/members/{trainer_id}")
    trainer = g["trainers"][0]
    assert trainer.get(f"/workspaces/{ws}/trainers/{trainer_id}/availability").status_code == 404
    assert trainer.get(f"/workspaces/{ws}/appointments").status_code == 404


# ------------------------------------------- relationships x bookings


def test_reassigning_a_client_moves_open_requests_away_from_the_old_trainer(world):
    """After a manager reassigns or unassigns a client, the old trainer must
    not be able to confirm that client's waiting booking requests."""
    g = world["gym1"]
    ws = g["ws"]
    pending_id = g["appointments"][0]
    client_row = next(c for c in clients_of(g["manager"], ws) if c["email"] == g["clients"][0].email)
    new_trainer = g["trainer_members"][1]["member_id"]
    out = g["manager"].put(f"/workspaces/{ws}/clients/{client_row['member_id']}/trainer",
                           {"trainer_member_id": new_trainer})
    assert out.status_code == 200
    appointment = g["manager"].get(f"/workspaces/{ws}/appointments/{pending_id}").json()
    assert appointment["status"] == "cancelled"
    assert g["trainers"][0].post(f"/workspaces/{ws}/appointments/{pending_id}/approve").status_code == 409
    # Confirmed sessions are a commitment: they stay until someone cancels them.
    confirmed = g["manager"].get(f"/workspaces/{ws}/appointments/{g['appointments'][1]}").json()
    assert confirmed["status"] == "confirmed"
    # The client can now book the new trainer and not the old one.
    assert g["clients"][0].post(f"/workspaces/{ws}/appointments",
                                {"trainer_member_id": new_trainer, "starts_at": at(day(6), "11:00"),
                                 "duration_minutes": 60}).status_code == 201
    assert g["clients"][0].post(f"/workspaces/{ws}/appointments",
                                {"trainer_member_id": g["trainer_id"], "starts_at": at(day(6), "13:00"),
                                 "duration_minutes": 60}).status_code == 403


def test_unassigning_a_client_closes_their_open_requests(world):
    g = world["gym2"]
    ws = g["ws"]
    client_row = next(c for c in clients_of(g["manager"], ws) if c["email"] == g["clients"][0].email)
    g["manager"].put(f"/workspaces/{ws}/clients/{client_row['member_id']}/trainer",
                     {"trainer_member_id": None})
    status = g["manager"].get(f"/workspaces/{ws}/appointments/{g['appointments'][0]}").json()["status"]
    assert status == "cancelled"


def test_full_lifecycle_dashboards_stay_consistent(world, actor):
    """Every step's dashboard numbers match what the lists show."""
    g = world["gym2"]
    ws = g["ws"]

    def check():
        admin = g["owner"].get(f"/workspaces/{ws}/dashboard").json()
        clients = clients_of(g["manager"], ws)
        appts = g["manager"].get(f"/workspaces/{ws}/appointments").json()
        now = datetime.now(KL).replace(tzinfo=None)
        assert admin["clients"] == len(clients)
        assert admin["unassigned_clients"] == sum(c["trainer_member_id"] is None for c in clients)
        assert admin["pending_bookings"] == sum(
            a["status"] == "pending" or (a["status"] == "confirmed" and bool(a["change_request"]))
            for a in appts if datetime.fromisoformat(a["local_end"]) > now)
        assert admin["upcoming_sessions_7d"] == sum(
            a["status"] == "confirmed" and datetime.fromisoformat(a["local_start"]) < now + timedelta(days=7)
            and datetime.fromisoformat(a["local_end"]) > now for a in appts)
        for trainer, member in zip(g["trainers"], g["trainer_members"]):
            dash = trainer.get(f"/workspaces/{ws}/dashboard").json()
            assert dash["clients"] == sum(c["trainer_member_id"] == member["member_id"] for c in clients)

    check()
    newcomer = actor("lifecycle", "Lily Newcomer")
    code = g["trainer_members"][1]["trainer_code"]
    request = newcomer.post("/connections", {"trainer_code": code}).json()
    check()
    g["trainers"][1].post(f"/workspaces/{ws}/connection-requests/{request['id']}/approve")
    check()
    booking = newcomer.post(f"/workspaces/{ws}/appointments",
                            {"trainer_member_id": g["trainer_members"][1]["member_id"],
                             "starts_at": at(day(2), "15:00"), "duration_minutes": 60}).json()
    check()
    g["trainers"][1].post(f"/workspaces/{ws}/appointments/{booking['id']}/approve")
    check()
    newcomer.post(f"/workspaces/{ws}/appointments/{booking['id']}/cancel", {"reason": "Busy"})
    check()
    g["trainers"][1].post(f"/workspaces/{ws}/appointments/{booking['id']}/respond", {"accept": False})
    check()
    member_id = next(c["member_id"] for c in clients_of(g["manager"], ws)
                     if c["email"] == newcomer.email)
    g["trainers"][1].post(f"/workspaces/{ws}/clients/{member_id}/release")
    check()
    newcomer.post(f"/me/workspaces/{ws}/leave")
    check()
    assert newcomer.get("/me/coaching").json() == []
    assert newcomer.get("/me/appointments").json() == []


def test_roles_route_to_the_right_home_with_bookings_present(world):
    for key, kind in [("gym1", "gym_admin"), ("solo1", "solo_trainer")]:
        org = world[key]
        admin = org.get("owner") or org["trainer"]
        assert admin.me()["home"]["kind"] == kind
    g = world["gym1"]
    assert g["trainers"][0].me()["home"]["kind"] == "gym_trainer"
    assert g["clients"][0].me()["home"]["kind"] == "client"
    assert Actor(g["owner"].client, "fresh-audit", "Fresh").me()["home"]["kind"] == "onboarding"
    _ = membership



def test_revocation_is_rechecked_at_most_once_a_minute(monkeypatch):
    """The full Firebase check is cached briefly per token; a disabled account
    is refused as soon as the cached check runs out."""
    from app import auth

    calls = []
    disabled = {"now": False}

    def verify(token, check_revoked=False):
        calls.append(check_revoked)
        if disabled["now"]:
            raise auth.firebase_auth.UserDisabledError("disabled")
        return {"uid": "u", "email_verified": True, "exp": 4102444800}

    clock = {"t": 1000.0}
    monkeypatch.setattr(auth.firebase_auth, "verify_id_token", verify)
    monkeypatch.setattr(auth.time, "monotonic", lambda: clock["t"])
    assert auth._verify("tok")["uid"] == "u"
    assert auth._verify("tok")["uid"] == "u"
    assert calls == [True]                      # second request used the cache
    disabled["now"] = True
    clock["t"] += auth.REVOCATION_RECHECK_SECONDS + 1
    with pytest.raises(auth.firebase_auth.UserDisabledError):
        auth._verify("tok")
    assert calls == [True, True]


def test_unverified_or_failed_tokens_are_never_cached(monkeypatch):
    from app import auth
    calls = []

    def verify(token, check_revoked=False):
        calls.append(token)
        return {"uid": "u", "email_verified": False}

    monkeypatch.setattr(auth.firebase_auth, "verify_id_token", verify)
    auth._verify("a")
    auth._verify("a")
    assert calls == ["a", "a"]

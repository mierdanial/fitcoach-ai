"""Phase 1 review: multi-tenant integration and attack tests.

World: two independent trainers, two gyms (each with an owner, a manager and
two trainers) and clients spread across different trainers. Every scenario
goes through the real HTTP API and the real migrated database.
"""

import hashlib
import json

import pytest
from sqlalchemy import text

from conftest import accept, create_workspace, invite, membership, onboard

TABLES = ["users", "workspaces", "workspace_members", "invitations",
          "connection_requests", "trainer_client_assignments", "audit_log"]


def snapshot(engine) -> str:
    """Hash of every row in every platform table, to prove nothing changed."""
    digest = hashlib.sha256()
    with engine.connect() as conn:
        for table in TABLES:
            rows = conn.execute(text(f"SELECT * FROM {table} ORDER BY id")).fetchall()
            digest.update(json.dumps([list(map(str, r)) for r in rows]).encode())
    return digest.hexdigest()


def _clients(person, ws):
    response = person.get(f"/workspaces/{ws}/clients")
    assert response.status_code == 200, response.text
    return response.json()


def build_gym(actor, prefix: str, name: str) -> dict:
    owner = actor(f"{prefix}owner", f"{name} Owner")
    onboard(owner, "gym_owner")
    ws = create_workspace(owner, "gym", name)["id"]
    manager = actor(f"{prefix}manager", f"{name} Manager")
    accept(manager, invite(owner, ws, manager.email, "manager")["id"])
    trainers, trainer_members, clients = [], [], []
    for i in (1, 2):
        trainer = actor(f"{prefix}trainer{i}", f"{name} Trainer {i}")
        accept(trainer, invite(manager, ws, trainer.email, "trainer")["id"])
        trainers.append(trainer)
        trainer_members.append(membership(trainer.me(), ws, "trainer"))
        for j in (1, 2):  # two clients per trainer, via each onboarding path
            client = actor(f"{prefix}t{i}client{j}", f"{name} Client {i}.{j}")
            if j == 1:
                accept(client, invite(trainer, ws, client.email, "client")["id"])
            else:
                code = trainer_members[-1]["trainer_code"]
                request = client.post("/connections", {"trainer_code": code}).json()
                trainer.post(f"/workspaces/{ws}/connection-requests/{request['id']}/approve")
            clients.append(client)
    return {"ws": ws, "owner": owner, "manager": manager, "trainers": trainers,
            "trainer_members": trainer_members, "clients": clients}


def build_solo(actor, prefix: str, name: str) -> dict:
    trainer = actor(f"{prefix}pt", f"{name}")
    onboard(trainer, "personal_trainer")
    ws = create_workspace(trainer, "solo", f"{name} Coaching")["id"]
    client = actor(f"{prefix}ptclient", f"{name} Client")
    accept(client, invite(trainer, ws, client.email, "client")["id"])
    return {"ws": ws, "trainer": trainer, "client": client,
            "trainer_member": membership(trainer.me(), ws, "trainer")}


@pytest.fixture
def world(actor):
    return {
        "gym1": build_gym(actor, "g1", "Alpha Gym"),
        "gym2": build_gym(actor, "g2", "Beta Gym"),
        "solo1": build_solo(actor, "s1", "Sara Lee"),
        "solo2": build_solo(actor, "s2", "Raj Kumar"),
    }


# ----------------------------------------------------- world is consistent


def test_world_setup_through_both_onboarding_paths(world):
    for key in ("gym1", "gym2"):
        g = world[key]
        rows = _clients(g["manager"], g["ws"])
        assert len(rows) == 4
        for trainer, member in zip(g["trainers"], g["trainer_members"]):
            mine = _clients(trainer, g["ws"])
            assert len(mine) == 2
            assert {c["trainer_member_id"] for c in mine} == {member["member_id"]}
    for key in ("solo1", "solo2"):
        s = world[key]
        assert len(_clients(s["trainer"], s["ws"])) == 1


@pytest.mark.parametrize("who,kind", [
    (("gym1", "owner"), "gym_admin"), (("gym1", "manager"), "gym_admin"),
    (("gym1", "trainers", 0), "gym_trainer"), (("gym1", "clients", 0), "client"),
    (("solo1", "trainer"), "solo_trainer"), (("solo1", "client"), "client"),
])
def test_each_role_lands_on_its_dashboard(world, who, kind):
    group, *path = who
    person = world[group]
    for step in path:
        person = person[step]
    me = person.me()
    assert me["home"]["kind"] == kind
    assert me["home"]["workspace_id"] == world[group]["ws"]


def test_dashboards_show_only_their_own_workspace(world):
    g1, g2 = world["gym1"], world["gym2"]
    for person in (g1["owner"], g1["manager"]):
        dash = person.get(f"/workspaces/{g1['ws']}/dashboard").json()
        assert dash["view"] == "business" and dash["workspace_name"] == "Alpha Gym"
        assert (dash["trainers"], dash["clients"], dash["unassigned_clients"]) == (2, 4, 0)
        names = {t["name"] for t in dash["trainer_load"]}
        assert names == {"Alpha Gym Trainer 1", "Alpha Gym Trainer 2"}
        assert not any("Beta" in a["text"] for a in dash["activity"])
    trainer_dash = g2["trainers"][0].get(f"/workspaces/{g2['ws']}/dashboard").json()
    assert trainer_dash["view"] == "trainer" and trainer_dash["clients"] == 2
    assert {c["name"] for c in trainer_dash["recent_clients"]} == {
        "Beta Gym Client 1.1", "Beta Gym Client 1.2"}
    solo_dash = world["solo2"]["trainer"].get(f"/workspaces/{world['solo2']['ws']}/dashboard")
    assert solo_dash.json()["clients"] == 1
    client = world["solo1"]["client"]
    assert client.get(f"/workspaces/{world['solo1']['ws']}/dashboard").status_code == 403
    coaching = client.get("/me/coaching").json()
    assert [(c["workspace_name"], c["trainer_name"]) for c in coaching] == [
        ("Sara Lee Coaching", "Sara Lee")]


# ------------------------------------------- identifier manipulation sweep


def _foreign_ids(world, own: str) -> dict:
    """IDs belonging to every organisation other than `own`."""
    ids = {"ws": [], "members": [], "invitations": [], "requests": []}
    for key, org in world.items():
        if key == own:
            continue
        ids["ws"].append(org["ws"])
        admin = org.get("owner") or org["trainer"]
        ids["members"] += [m["member_id"] for m in admin.get(f"/workspaces/{org['ws']}/members").json()]
        ids["invitations"].append(invite(admin, org["ws"], f"lead-{key}@example.com", "client")["id"])
        trainer_member = org.get("trainer_member") or org["trainer_members"][0]
        requester = admin.client  # any fresh user
        from conftest import Actor
        outsider = Actor(requester, f"req{key}{own}", "Requester")
        ids["requests"].append(outsider.post(
            "/connections", {"trainer_code": trainer_member["trainer_code"]}).json()["id"])
    return ids


ATTACKERS = [("gym1", "owner"), ("gym1", "manager"), ("gym1", "trainers", 0),
             ("gym1", "clients", 0), ("solo1", "trainer"), ("solo1", "client")]


@pytest.mark.parametrize("who", ATTACKERS, ids=lambda w: "-".join(map(str, w)))
def test_foreign_identifiers_are_rejected_without_side_effects(world, engine, who):
    group, *path = who
    attacker = world[group]
    for step in path:
        attacker = attacker[step]
    own_ws = world[group]["ws"]
    foreign = _foreign_ids(world, group)
    own_trainer = (world[group].get("trainer_member") or world[group]["trainer_members"][0])
    before = snapshot(engine)

    statuses = []
    for ws in foreign["ws"]:
        statuses += [
            attacker.get(f"/workspaces/{ws}").status_code,
            attacker.patch(f"/workspaces/{ws}", {"name": "Hijacked"}).status_code,
            attacker.get(f"/workspaces/{ws}/members").status_code,
            attacker.get(f"/workspaces/{ws}/clients").status_code,
            attacker.get(f"/workspaces/{ws}/invitations").status_code,
            attacker.get(f"/workspaces/{ws}/connection-requests").status_code,
            attacker.get(f"/workspaces/{ws}/dashboard").status_code,
            attacker.post(f"/workspaces/{ws}/invitations",
                          {"email": "x@example.com", "role": "trainer"}).status_code,
        ]
        for member_id in foreign["members"]:
            statuses.append(attacker.delete(f"/workspaces/{ws}/members/{member_id}").status_code)
    assert set(statuses) == {404}, statuses

    # Own workspace in the path, foreign IDs inside it or in the body.
    mixed = []
    for member_id in foreign["members"]:
        mixed += [
            attacker.delete(f"/workspaces/{own_ws}/members/{member_id}").status_code,
            attacker.put(f"/workspaces/{own_ws}/clients/{member_id}/trainer",
                         {"trainer_member_id": own_trainer["member_id"]}).status_code,
            attacker.post(f"/workspaces/{own_ws}/invitations",
                          {"email": "y@example.com", "role": "client",
                           "trainer_member_id": member_id}).status_code,
        ]
    for invitation_id in foreign["invitations"]:
        mixed += [
            attacker.post(f"/workspaces/{own_ws}/invitations/{invitation_id}/revoke").status_code,
            attacker.post(f"/me/invitations/{invitation_id}/accept").status_code,
            attacker.post(f"/me/invitations/{invitation_id}/decline").status_code,
        ]
    for request_id in foreign["requests"]:
        mixed += [
            attacker.post(f"/workspaces/{own_ws}/connection-requests/{request_id}/approve").status_code,
            attacker.post(f"/workspaces/{own_ws}/connection-requests/{request_id}/decline").status_code,
            attacker.post(f"/me/connections/{request_id}/cancel").status_code,
        ]
    # Each is refused: not found, forbidden for this role, or invalid trainer.
    assert set(mixed) <= {403, 404, 422}, mixed
    assert 200 not in mixed and 201 not in mixed and 204 not in mixed
    assert snapshot(engine) == before


# ------------------------------------------------------- role escalation


def test_cannot_self_grant_privileges(world, actor):
    person = actor("escalate")
    assert person.patch("/me", {"display_name": "x", "is_platform_admin": True}).status_code == 422
    assert person.put("/me/account-type", {"account_type": "client",
                                           "role": "owner"}).status_code == 422
    # Choosing "gym_staff" grants nothing until a gym invites you.
    onboard(person, "gym_staff")
    assert person.me()["memberships"] == []
    assert person.post("/workspaces", {"type": "gym", "name": "Mine"}).status_code == 403


@pytest.mark.parametrize("who,role,expected", [
    (("gym1", "manager"), "manager", 403),          # managers cannot mint managers
    (("gym1", "trainers", 0), "trainer", 403),
    (("gym1", "trainers", 0), "manager", 403),
    (("gym1", "clients", 0), "client", 403),
    (("gym1", "clients", 0), "trainer", 403),
    (("solo1", "client"), "client", 403),
    (("solo1", "trainer"), "trainer", 403),         # solo workspaces have no staff
    (("solo1", "trainer"), "manager", 403),
])
def test_invitation_escalation_matrix(world, who, role, expected):
    group, *path = who
    person = world[group]
    for step in path:
        person = person[step]
    response = person.post(f"/workspaces/{world[group]['ws']}/invitations",
                           {"email": f"esc-{role}@example.com", "role": role})
    assert response.status_code == expected


def test_client_cannot_promote_themselves_via_invitation_for_another_email(world):
    g = world["gym1"]
    invitation = invite(g["owner"], g["ws"], "newmanager@example.com", "manager")
    response = g["clients"][0].post(f"/me/invitations/{invitation['id']}/accept")
    assert response.status_code == 404
    assert g["clients"][0].get(f"/workspaces/{g['ws']}/members").status_code == 403


def test_trainer_cannot_reassign_or_remove_clients_in_a_gym(world):
    g = world["gym1"]
    other_trainer_client = _clients(g["manager"], g["ws"])[-1]
    trainer = g["trainers"][0]
    assert trainer.put(
        f"/workspaces/{g['ws']}/clients/{other_trainer_client['member_id']}/trainer",
        {"trainer_member_id": g["trainer_members"][0]["member_id"]}).status_code == 403
    assert trainer.delete(
        f"/workspaces/{g['ws']}/members/{other_trainer_client['member_id']}").status_code == 403


# ------------------------------------------- relationships across orgs


def test_client_can_train_with_trainers_in_two_organisations(world):
    client = world["solo1"]["client"]
    code = world["gym2"]["trainer_members"][1]["trainer_code"]
    request = client.post("/connections", {"trainer_code": code}).json()
    g2 = world["gym2"]
    assert g2["trainers"][1].post(
        f"/workspaces/{g2['ws']}/connection-requests/{request['id']}/approve").status_code == 200
    names = sorted(c["workspace_name"] for c in client.get("/me/coaching").json())
    assert names == ["Beta Gym", "Sara Lee Coaching"]
    # Each organisation still sees only its own relationship with this client.
    assert len(_clients(world["solo1"]["trainer"], world["solo1"]["ws"])) == 1
    assert "Sara Lee Client" in {c["display_name"] for c in _clients(g2["manager"], g2["ws"])}
    assert "Sara Lee Client" not in {
        c["display_name"] for c in _clients(world["gym1"]["manager"], world["gym1"]["ws"])}


def test_duplicate_relationship_attempts(world):
    g = world["gym1"]
    client = g["clients"][0]  # already with trainer 1
    code = g["trainer_members"][0]["trainer_code"]
    response = client.post("/connections", {"trainer_code": code})
    assert response.status_code == 409 and response.json()["detail"]["code"] == "already_connected"
    response = g["manager"].post(f"/workspaces/{g['ws']}/invitations",
                                 {"email": client.email, "role": "client"})
    assert response.status_code == 409 and response.json()["detail"]["code"] == "already_member"


def test_reassignment_workflow_keeps_one_active_trainer(world, engine):
    g = world["gym1"]
    row = _clients(g["manager"], g["ws"])[0]
    for target in (1, 0, 1):
        g["manager"].put(f"/workspaces/{g['ws']}/clients/{row['member_id']}/trainer",
                         {"trainer_member_id": g["trainer_members"][target]["member_id"]})
    with engine.connect() as conn:
        active = conn.execute(text(
            "SELECT COUNT(*) FROM trainer_client_assignments "
            "WHERE client_member_id = :m AND ended_at IS NULL"), {"m": row["member_id"]}).scalar()
        history = conn.execute(text(
            "SELECT COUNT(*) FROM trainer_client_assignments WHERE client_member_id = :m"),
            {"m": row["member_id"]}).scalar()
    assert active == 1 and history == 4
    assert len(_clients(g["trainers"][1], g["ws"])) == 3


def test_database_rejects_a_second_active_assignment(world, engine):
    from sqlalchemy.exc import IntegrityError
    g = world["gym1"]
    row = _clients(g["manager"], g["ws"])[0]
    with pytest.raises(IntegrityError):
        with engine.begin() as conn:
            conn.execute(text(
                "INSERT INTO trainer_client_assignments "
                "(id, workspace_id, trainer_member_id, client_member_id, assigned_by_user_id, started_at) "
                "SELECT 'dup', workspace_id, trainer_member_id, client_member_id, assigned_by_user_id, started_at "
                "FROM trainer_client_assignments WHERE client_member_id = :m AND ended_at IS NULL"),
                {"m": row["member_id"]})


def test_foreign_keys_are_enforced(engine):
    from sqlalchemy.exc import IntegrityError
    with pytest.raises(IntegrityError):
        with engine.begin() as conn:
            conn.execute(text(
                "INSERT INTO workspace_members (id, workspace_id, user_id, role, status, created_at) "
                "VALUES ('m', 'no-such-ws', 'no-such-user', 'client', 'active', CURRENT_TIMESTAMP)"))


# ------------------------------------------------ removal (disconnection)


def test_removed_trainer_invitations_stop_working(world, actor):
    g = world["gym1"]
    trainer, member = g["trainers"][1], g["trainer_members"][1]
    lead = actor("lead-of-removed")
    pending = invite(trainer, g["ws"], lead.email, "client")
    g["owner"].delete(f"/workspaces/{g['ws']}/members/{member['member_id']}")
    response = lead.post(f"/me/invitations/{pending['id']}/accept")
    assert response.status_code == 409
    assert lead.get("/me/invitations").json() == []


def test_removed_manager_invitations_stop_working(world, actor):
    g = world["gym2"]
    newcomer = actor("staff-of-removed")
    pending = invite(g["manager"], g["ws"], newcomer.email, "trainer")
    manager_member = membership(g["manager"].me(), g["ws"], "manager")
    g["owner"].delete(f"/workspaces/{g['ws']}/members/{manager_member['member_id']}")
    assert newcomer.post(f"/me/invitations/{pending['id']}/accept").status_code == 409


# ------------------------------------------------------- data validation


@pytest.mark.parametrize("path,body", [
    ("/connections", {"trainer_code": "ABCD2345", "message": "x" * 501}),
    ("/connections", {"trainer_code": "ABCD2345", "extra": 1}),
    ("/me/account-type", {"account_type": "admin"}),
    ("/workspaces", {"type": "gym", "name": "<" * 200}),
])
def test_invalid_bodies_are_rejected(actor, path, body):
    person = actor("validator2")
    method = person.put if path == "/me/account-type" else person.post
    assert method(path, body).status_code == 422


def test_invalid_invitation_emails(world):
    g = world["gym1"]
    for email in ["", "no-at-sign", "a@b", "a b@c.com", "x" * 320 + "@a.com"]:
        response = g["owner"].post(f"/workspaces/{g['ws']}/invitations",
                                   {"email": email, "role": "trainer"})
        assert response.status_code == 422, email


def test_names_are_stored_as_plain_text(world):
    g = world["gym1"]
    g["owner"].patch(f"/workspaces/{g['ws']}", {"name": "<script>alert(1)</script>"})
    assert g["owner"].get(f"/workspaces/{g['ws']}").json()["name"] == "<script>alert(1)</script>"


def test_simultaneous_first_sign_in_does_not_fail(engine, monkeypatch):
    """Two first requests race: the second insert hits the unique key."""
    from sqlalchemy.orm import Session
    from app.platform import service
    token = {"uid": "racer", "email": "racer@example.com", "name": "Racer"}
    with Session(engine) as first:
        service.get_or_create_user(first, token)
        first.commit()
    with Session(engine) as second:
        real_scalar = second.scalar
        calls = {"n": 0}

        def stale_first_lookup(statement):
            calls["n"] += 1
            return None if calls["n"] == 1 else real_scalar(statement)

        monkeypatch.setattr(second, "scalar", stale_first_lookup)
        user = service.get_or_create_user(second, token)
        second.commit()
        assert user.firebase_uid == "racer"
    with engine.connect() as conn:
        assert conn.execute(text("SELECT COUNT(*) FROM users WHERE firebase_uid='racer'")).scalar() == 1


def test_remaining_staff_role_keeps_own_invitations(world, actor):
    """Removing only the trainer role of someone who is still a manager keeps
    their staff invitations, but revokes client invitations naming them."""
    g = world["gym1"]
    manager_member = membership(g["manager"].me(), g["ws"], "manager")
    accept(g["manager"], invite(g["owner"], g["ws"], g["manager"].email, "trainer")["id"])
    trainer_member = membership(g["manager"].me(), g["ws"], "trainer")
    staff_lead, client_lead = actor("staffkeep"), actor("clientgone")
    staff_inv = invite(g["manager"], g["ws"], staff_lead.email, "trainer")
    client_inv = invite(g["manager"], g["ws"], client_lead.email, "client",
                        trainer_member["member_id"])
    g["owner"].delete(f"/workspaces/{g['ws']}/members/{trainer_member['member_id']}")
    assert manager_member["role"] == "manager"
    assert staff_lead.post(f"/me/invitations/{staff_inv['id']}/accept").status_code == 200
    assert client_lead.post(f"/me/invitations/{client_inv['id']}/accept").status_code == 409

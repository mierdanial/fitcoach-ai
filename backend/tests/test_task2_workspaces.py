"""Task 2: workspace creation, staff invitations and workspace-level access control."""

import pytest

from conftest import accept, create_workspace, invite, onboard


# ------------------------------------------------------------- creation


def test_personal_trainer_creates_solo_workspace_with_owner_and_trainer_roles(solo):
    me = solo["trainer"].me()
    roles = {m["role"] for m in me["memberships"]}
    assert roles == {"owner", "trainer"}
    assert solo["ws"]["type"] == "solo"
    assert solo["ws"]["my_roles"] == ["owner", "trainer"]
    code = solo["trainer_member"]["trainer_code"]
    assert code and len(code) == 8


def test_gym_owner_creates_gym_workspace(actor):
    owner = actor("gymowner")
    onboard(owner, "gym_owner")
    ws = create_workspace(owner, "gym", "  Kuala   Lumpur Strength ")
    assert ws["name"] == "Kuala Lumpur Strength"
    assert ws["my_roles"] == ["owner"]
    assert ws["timezone"] == "Asia/Kuala_Lumpur"


@pytest.mark.parametrize("account_type,ws_type", [
    (None, "solo"), (None, "gym"), ("client", "solo"), ("client", "gym"),
    ("gym_staff", "gym"), ("personal_trainer", "gym"), ("gym_owner", "solo"),
])
def test_workspace_type_must_match_account_type(actor, account_type, ws_type):
    person = actor(f"x{account_type}{ws_type}")
    if account_type:
        onboard(person, account_type)
    response = person.post("/workspaces", {"type": ws_type, "name": "Somewhere"})
    assert response.status_code == 403


def test_trainer_cannot_create_second_solo_workspace(solo):
    response = solo["trainer"].post("/workspaces", {"type": "solo", "name": "Another"})
    assert response.status_code == 409


def test_workspace_name_validation(actor):
    owner = actor("validator")
    onboard(owner, "gym_owner")
    assert owner.post("/workspaces", {"type": "gym", "name": " "}).status_code == 422
    assert owner.post("/workspaces", {"type": "gym", "name": "x" * 121}).status_code == 422
    assert owner.post("/workspaces", {"type": "team", "name": "Gym"}).status_code == 422


# ----------------------------------------------------- staff invitations


def test_gym_invites_trainers_and_manager(gym):
    ws = gym["ws"]["id"]
    staff = gym["owner"].get(f"/workspaces/{ws}/members").json()
    assert sorted(m["role"] for m in staff) == ["manager", "owner", "trainer", "trainer"]
    assert all(m["trainer_code"] for m in staff if m["role"] == "trainer")


def test_invitee_sees_and_declines_invitation(gym, actor):
    ws = gym["ws"]["id"]
    person = actor("maybe")
    invitation = invite(gym["owner"], ws, person.email, "trainer")
    mine = person.get("/me/invitations").json()
    assert [i["id"] for i in mine] == [invitation["id"]]
    assert mine[0]["workspace_name"] == "Iron House"
    assert person.me()["pending_invitations"] == 1
    assert person.post(f"/me/invitations/{invitation['id']}/decline").status_code == 204
    assert person.get("/me/invitations").json() == []
    assert person.post(f"/me/invitations/{invitation['id']}/accept").status_code == 409


def test_invitation_only_usable_by_its_email(gym, actor):
    invitation = invite(gym["owner"], gym["ws"]["id"], "someone@example.com", "trainer")
    intruder = actor("intruder")
    assert intruder.post(f"/me/invitations/{invitation['id']}/accept").status_code == 404


def test_accepted_staff_invitation_is_single_use(gym, actor):
    person = actor("once")
    invitation = invite(gym["owner"], gym["ws"]["id"], person.email, "trainer")
    accept(person, invitation["id"])
    assert person.post(f"/me/invitations/{invitation['id']}/accept").status_code == 409


def test_duplicate_and_existing_member_invites_are_rejected(gym):
    ws = gym["ws"]["id"]
    invite(gym["owner"], ws, "new@example.com", "trainer")
    again = gym["owner"].post(f"/workspaces/{ws}/invitations",
                              {"email": "NEW@example.com", "role": "trainer"})
    assert again.status_code == 409 and again.json()["detail"]["code"] == "already_invited"
    member = gym["owner"].post(f"/workspaces/{ws}/invitations",
                               {"email": gym["trainer_a"].email, "role": "trainer"})
    assert member.status_code == 409 and member.json()["detail"]["code"] == "already_member"


def test_self_invite_rejected(gym):
    response = gym["owner"].post(f"/workspaces/{gym['ws']['id']}/invitations",
                                 {"email": gym["owner"].email, "role": "trainer"})
    assert response.status_code == 422


def test_revoked_invitation_cannot_be_accepted(gym, actor):
    ws = gym["ws"]["id"]
    person = actor("revoked")
    invitation = invite(gym["manager"], ws, person.email, "trainer")
    assert gym["manager"].post(
        f"/workspaces/{ws}/invitations/{invitation['id']}/revoke").status_code == 204
    assert person.post(f"/me/invitations/{invitation['id']}/accept").status_code == 409


# --------------------------------------------- permission matrix (Task 2)


STAFF_INVITE_MATRIX = [
    # (who, role being invited, allowed)
    ("owner", "manager", True),
    ("owner", "trainer", True),
    ("manager", "trainer", True),
    ("manager", "manager", False),
    ("trainer_a", "trainer", False),
    ("trainer_a", "manager", False),
]


@pytest.mark.parametrize("who,role,allowed", STAFF_INVITE_MATRIX)
def test_gym_staff_invite_permissions(gym, who, role, allowed):
    response = gym[who].post(f"/workspaces/{gym['ws']['id']}/invitations",
                             {"email": f"{who}-{role}@example.com", "role": role})
    assert response.status_code == (201 if allowed else 403), response.text


@pytest.mark.parametrize("role", ["trainer", "manager"])
def test_solo_workspace_cannot_have_staff(solo, role):
    response = solo["trainer"].post(f"/workspaces/{solo['ws']['id']}/invitations",
                                    {"email": f"{role}@example.com", "role": role})
    assert response.status_code == 403


def test_only_owner_renames_workspace(gym):
    ws = gym["ws"]["id"]
    assert gym["manager"].patch(f"/workspaces/{ws}", {"name": "New"}).status_code == 403
    assert gym["trainer_a"].patch(f"/workspaces/{ws}", {"name": "New"}).status_code == 403
    response = gym["owner"].patch(f"/workspaces/{ws}", {"name": "Iron House KL"})
    assert response.status_code == 200 and response.json()["name"] == "Iron House KL"


def test_member_removal_rules(gym):
    ws = gym["ws"]["id"]
    members = {(m["role"], m["display_name"]): m["member_id"]
               for m in gym["owner"].get(f"/workspaces/{ws}/members").json()}
    owner_id = members[("owner", "Olivia Owner")]
    manager_id = members[("manager", "Mia Manager")]
    trainer_b = gym["trainer_b_member"]["member_id"]

    assert gym["trainer_a"].delete(f"/workspaces/{ws}/members/{trainer_b}").status_code == 403
    assert gym["manager"].delete(f"/workspaces/{ws}/members/{owner_id}").status_code == 403
    assert gym["owner"].delete(f"/workspaces/{ws}/members/{owner_id}").status_code == 403
    assert gym["manager"].delete(f"/workspaces/{ws}/members/{manager_id}").status_code == 403
    assert gym["manager"].delete(f"/workspaces/{ws}/members/{trainer_b}").status_code == 204

    # Removed trainer loses access immediately.
    assert gym["trainer_b"].get(f"/workspaces/{ws}").status_code == 404
    assert gym["trainer_b"].me()["home"]["kind"] != "gym_trainer"


# ------------------------------------------------------ tenant isolation


def test_other_workspaces_are_invisible(gym, solo, actor):
    gym_ws, solo_ws = gym["ws"]["id"], solo["ws"]["id"]
    stranger = actor("stranger")
    for person, ws in [(solo["trainer"], gym_ws), (gym["owner"], solo_ws),
                       (gym["trainer_a"], solo_ws), (stranger, gym_ws)]:
        for path in ["", "/members", "/invitations"]:
            response = person.get(f"/workspaces/{ws}{path}")
            assert response.status_code == 404, (person.email, ws, path)
        assert person.post(f"/workspaces/{ws}/invitations",
                           {"email": "a@example.com", "role": "client"}).status_code == 404
        assert person.patch(f"/workspaces/{ws}", {"name": "Hijacked"}).status_code == 404


def test_cannot_remove_member_of_another_workspace(gym, solo):
    solo_member = solo["trainer_member"]["member_id"]
    response = gym["owner"].delete(f"/workspaces/{gym['ws']['id']}/members/{solo_member}")
    assert response.status_code == 404


def test_cannot_revoke_another_workspaces_invitation(gym, solo):
    invitation = invite(solo["trainer"], solo["ws"]["id"], "c@example.com", "client")
    response = gym["owner"].post(
        f"/workspaces/{gym['ws']['id']}/invitations/{invitation['id']}/revoke")
    assert response.status_code == 404


def test_audit_log_records_changes(gym, engine):
    from sqlalchemy import text
    with engine.connect() as conn:
        actions = {row[0] for row in conn.execute(text("SELECT action FROM audit_log"))}
    assert {"workspace.created", "invitation.created", "invitation.accepted",
            "account.type_set"} <= actions

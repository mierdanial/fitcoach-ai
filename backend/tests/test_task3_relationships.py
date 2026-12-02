"""Task 3: client invitations, trainer codes with approval, and gym assignment."""

import pytest

from conftest import accept, invite, membership, onboard


def _code(member: dict) -> str:
    code = member["trainer_code"]
    return f"{code[:4].lower()}-{code[4:]}"  # clients may type lowercase with a dash


def _request(person, member, message="Hi coach") -> dict:
    response = person.post("/connections", {"trainer_code": _code(member), "message": message})
    assert response.status_code == 201, response.text
    return response.json()


def _clients(person, ws) -> list[dict]:
    response = person.get(f"/workspaces/{ws}/clients")
    assert response.status_code == 200, response.text
    return response.json()


# ------------------------------------------------ trainer invites a client


def test_solo_trainer_invites_client_who_is_assigned_on_accept(solo, actor):
    ws = solo["ws"]["id"]
    client = actor("client1", "Chen Client")
    invitation = invite(solo["trainer"], ws, client.email, "client")
    assert invitation["trainer_member_id"] == solo["trainer_member"]["member_id"]
    accept(client, invitation["id"])

    clients = _clients(solo["trainer"], ws)
    assert [(c["display_name"], c["trainer_name"]) for c in clients] == [
        ("Chen Client", "Sam Solo")]
    coaching = client.get("/me/coaching").json()
    assert coaching[0]["trainer_name"] == "Sam Solo"
    assert coaching[0]["workspace_name"] == "Sam Strength Coaching"


def test_gym_trainer_invites_own_client(gym, actor):
    ws = gym["ws"]["id"]
    client = actor("gymclient")
    accept(client, invite(gym["trainer_a"], ws, client.email, "client")["id"])
    assert [c["trainer_member_id"] for c in _clients(gym["trainer_a"], ws)] == [
        gym["trainer_a_member"]["member_id"]]
    assert _clients(gym["trainer_b"], ws) == []


def test_trainer_cannot_invite_client_for_another_trainer(gym):
    response = gym["trainer_a"].post(
        f"/workspaces/{gym['ws']['id']}/invitations",
        {"email": "x@example.com", "role": "client",
         "trainer_member_id": gym["trainer_b_member"]["member_id"]})
    assert response.status_code == 403


def test_manager_invites_unassigned_client_then_assigns(gym, actor):
    ws = gym["ws"]["id"]
    client = actor("walkin", "Wan Walkin")
    invitation = invite(gym["manager"], ws, client.email, "client")
    assert invitation["trainer_member_id"] is None
    accept(client, invitation["id"])
    [row] = _clients(gym["manager"], ws)
    assert row["trainer_member_id"] is None

    response = gym["manager"].put(f"/workspaces/{ws}/clients/{row['member_id']}/trainer",
                                  {"trainer_member_id": gym["trainer_b_member"]["member_id"]})
    assert response.status_code == 200 and response.json()["trainer_name"] == "Bella Trainer"
    assert [c["display_name"] for c in _clients(gym["trainer_b"], ws)] == ["Wan Walkin"]


# ----------------------------------------------- code requests + approval


def test_client_requests_by_code_and_trainer_approves(solo, actor):
    ws = solo["ws"]["id"]
    client = actor("coded", "Dina Coded")
    onboard(client, "client")
    request = _request(client, solo["trainer_member"], "Training for a marathon")
    assert request["status"] == "pending" and request["trainer_name"] == "Sam Solo"

    # Not connected until approved.
    assert _clients(solo["trainer"], ws) == []
    assert client.get("/me/coaching").json() == []

    pending = solo["trainer"].get(f"/workspaces/{ws}/connection-requests").json()
    assert [(p["client_name"], p["message"]) for p in pending] == [
        ("Dina Coded", "Training for a marathon")]

    response = solo["trainer"].post(
        f"/workspaces/{ws}/connection-requests/{request['id']}/approve")
    assert response.status_code == 200 and response.json()["status"] == "approved"
    assert [c["display_name"] for c in _clients(solo["trainer"], ws)] == ["Dina Coded"]
    assert client.me()["home"] == {"kind": "client", "workspace_id": ws}


def test_declined_request_creates_no_link(solo, actor):
    ws = solo["ws"]["id"]
    client = actor("declined")
    request = _request(client, solo["trainer_member"])
    solo["trainer"].post(f"/workspaces/{ws}/connection-requests/{request['id']}/decline")
    assert _clients(solo["trainer"], ws) == []
    assert client.get("/me/connections").json()[0]["status"] == "declined"
    again = solo["trainer"].post(f"/workspaces/{ws}/connection-requests/{request['id']}/approve")
    assert again.status_code == 409


def test_client_can_cancel_pending_request(solo, actor):
    client = actor("cancel")
    request = _request(client, solo["trainer_member"])
    assert client.post(f"/me/connections/{request['id']}/cancel").status_code == 204
    response = solo["trainer"].post(
        f"/workspaces/{solo['ws']['id']}/connection-requests/{request['id']}/approve")
    assert response.status_code == 409


@pytest.mark.parametrize("code,status", [
    ("ZZZZ-ZZZZ", 404),   # unknown
    ("ABC", 422),         # malformed
    ("", 422),
])
def test_bad_codes(actor, code, status):
    assert actor("bad").post("/connections", {"trainer_code": code}).status_code == status


def test_request_rules(solo, actor):
    trainer_member = solo["trainer_member"]
    own = solo["trainer"].post("/connections", {"trainer_code": trainer_member["trainer_code"]})
    assert own.status_code == 422

    client = actor("dupe")
    _request(client, trainer_member)
    again = client.post("/connections", {"trainer_code": trainer_member["trainer_code"]})
    assert again.status_code == 409 and again.json()["detail"]["code"] == "already_requested"


def test_already_connected_client_cannot_request_again(solo, actor):
    client = actor("linked")
    accept(client, invite(solo["trainer"], solo["ws"]["id"], client.email, "client")["id"])
    response = client.post("/connections",
                           {"trainer_code": solo["trainer_member"]["trainer_code"]})
    assert response.status_code == 409 and response.json()["detail"]["code"] == "already_connected"


def test_pending_request_limit(gym, solo, actor):
    client = actor("eager")
    trainers = [solo["trainer_member"], gym["trainer_a_member"], gym["trainer_b_member"]]
    for i in range(3):
        extra = actor(f"pt{i}")
        onboard(extra, "personal_trainer")
        extra.post("/workspaces", {"type": "solo", "name": f"PT {i}"})
        trainers.append(membership(extra.me(), extra.me()["memberships"][0]["workspace_id"],
                                   "trainer"))
    for trainer in trainers[:5]:
        _request(client, trainer)
    response = client.post("/connections", {"trainer_code": trainers[5]["trainer_code"]})
    assert response.status_code == 409 and response.json()["detail"]["code"] == "too_many_requests"


# --------------------------------------------- approval permissions (gym)


def test_only_target_trainer_or_managers_decide_gym_requests(gym, actor):
    ws = gym["ws"]["id"]
    client = actor("gymcoded")
    request = _request(client, gym["trainer_a_member"])

    # Trainer B can neither see nor decide trainer A's request.
    assert gym["trainer_b"].get(f"/workspaces/{ws}/connection-requests").json() == []
    assert gym["trainer_b"].post(
        f"/workspaces/{ws}/connection-requests/{request['id']}/approve").status_code == 403
    # The client cannot approve their own request through the workspace.
    assert client.post(
        f"/workspaces/{ws}/connection-requests/{request['id']}/approve").status_code == 404
    # Managers see all requests and may decide.
    assert len(gym["manager"].get(f"/workspaces/{ws}/connection-requests").json()) == 1
    assert gym["manager"].post(
        f"/workspaces/{ws}/connection-requests/{request['id']}/approve").status_code == 200
    assert [c["trainer_name"] for c in _clients(gym["owner"], ws)] == ["Adam Trainer"]


def test_trainer_cannot_poach_another_trainers_client(gym, actor):
    ws = gym["ws"]["id"]
    client = actor("loyal")
    accept(client, invite(gym["trainer_a"], ws, client.email, "client")["id"])
    request = _request(client, gym["trainer_b_member"])
    response = gym["trainer_b"].post(
        f"/workspaces/{ws}/connection-requests/{request['id']}/approve")
    assert response.status_code == 409 and response.json()["detail"]["code"] == "client_has_trainer"
    # A manager can approve, which reassigns the client.
    assert gym["manager"].post(
        f"/workspaces/{ws}/connection-requests/{request['id']}/approve").status_code == 200
    assert [c["trainer_name"] for c in _clients(gym["manager"], ws)] == ["Bella Trainer"]
    assert _clients(gym["trainer_a"], ws) == []


# -------------------------------------------------- assignment permissions


@pytest.mark.parametrize("who,allowed", [
    ("owner", True), ("manager", True), ("trainer_a", False), ("trainer_b", False),
])
def test_assignment_permissions(gym, actor, who, allowed):
    ws = gym["ws"]["id"]
    client = actor(f"assign{who}")
    accept(client, invite(gym["manager"], ws, client.email, "client")["id"])
    member_id = _clients(gym["manager"], ws)[0]["member_id"]
    response = gym[who].put(f"/workspaces/{ws}/clients/{member_id}/trainer",
                            {"trainer_member_id": gym["trainer_a_member"]["member_id"]})
    assert response.status_code == (200 if allowed else 403)


def test_solo_workspace_has_no_assignment_endpoint(solo, actor):
    ws = solo["ws"]["id"]
    client = actor("soloassign")
    accept(client, invite(solo["trainer"], ws, client.email, "client")["id"])
    member_id = _clients(solo["trainer"], ws)[0]["member_id"]
    response = solo["trainer"].put(f"/workspaces/{ws}/clients/{member_id}/trainer",
                                   {"trainer_member_id": None})
    assert response.status_code == 403


def test_assignment_validates_ids(gym, solo):
    ws = gym["ws"]["id"]
    solo_trainer = solo["trainer_member"]["member_id"]
    # A trainer from another workspace, a non-client and a missing client are rejected.
    response = gym["manager"].put(
        f"/workspaces/{ws}/clients/{gym['trainer_a_member']['member_id']}/trainer",
        {"trainer_member_id": None})
    assert response.status_code == 404
    response = gym["manager"].put(f"/workspaces/{ws}/clients/nope/trainer",
                                  {"trainer_member_id": solo_trainer})
    assert response.status_code == 404


def test_manager_can_unassign(gym, actor):
    ws = gym["ws"]["id"]
    client = actor("unassign")
    accept(client, invite(gym["trainer_a"], ws, client.email, "client")["id"])
    member_id = _clients(gym["manager"], ws)[0]["member_id"]
    response = gym["manager"].put(f"/workspaces/{ws}/clients/{member_id}/trainer",
                                  {"trainer_member_id": None})
    assert response.json()["trainer_member_id"] is None
    assert _clients(gym["trainer_a"], ws) == []
    assert client.get("/me/coaching").json()[0]["trainer_name"] is None


# ------------------------------------------- visibility and ownership


def test_clients_cannot_list_members_or_clients(solo, actor):
    ws = solo["ws"]["id"]
    client = actor("nosy")
    accept(client, invite(solo["trainer"], ws, client.email, "client")["id"])
    assert client.get(f"/workspaces/{ws}/members").status_code == 403
    assert client.get(f"/workspaces/{ws}/clients").status_code == 403
    assert client.get(f"/workspaces/{ws}/connection-requests").status_code == 403
    assert client.post(f"/workspaces/{ws}/invitations",
                       {"email": "friend@example.com", "role": "client"}).status_code == 403


def test_trainer_member_list_shows_only_own_clients(gym, actor):
    ws = gym["ws"]["id"]
    mine, theirs = actor("minec", "Mine Client"), actor("theirc", "Their Client")
    accept(mine, invite(gym["trainer_a"], ws, mine.email, "client")["id"])
    accept(theirs, invite(gym["trainer_b"], ws, theirs.email, "client")["id"])
    names = {m["display_name"] for m in gym["trainer_a"].get(f"/workspaces/{ws}/members").json()
             if m["role"] == "client"}
    assert names == {"Mine Client"}
    everyone = {m["display_name"] for m in gym["owner"].get(f"/workspaces/{ws}/members").json()
                if m["role"] == "client"}
    assert everyone == {"Mine Client", "Their Client"}


def test_removing_trainer_unassigns_clients_and_closes_requests(gym, actor):
    ws = gym["ws"]["id"]
    client, waiting = actor("orphan"), actor("waiting")
    accept(client, invite(gym["trainer_b"], ws, client.email, "client")["id"])
    request = _request(waiting, gym["trainer_b_member"])
    gym["owner"].delete(f"/workspaces/{ws}/members/{gym['trainer_b_member']['member_id']}")

    [row] = _clients(gym["manager"], ws)
    assert row["trainer_member_id"] is None
    statuses = {r["id"]: r["status"] for r in waiting.get("/me/connections").json()}
    assert statuses[request["id"]] == "cancelled"
    # The removed trainer's code no longer works.
    response = actor("late").post("/connections",
                                  {"trainer_code": gym["trainer_b_member"]["trainer_code"]})
    assert response.status_code == 404


def test_removed_client_loses_workspace_access(solo, actor):
    ws = solo["ws"]["id"]
    client = actor("gone")
    accept(client, invite(solo["trainer"], ws, client.email, "client")["id"])
    member_id = _clients(solo["trainer"], ws)[0]["member_id"]
    assert solo["trainer"].delete(f"/workspaces/{ws}/members/{member_id}").status_code == 204
    assert client.get(f"/workspaces/{ws}").status_code == 404
    assert client.get("/me/coaching").json() == []
    assert _clients(solo["trainer"], ws) == []


def test_cross_workspace_requests_are_isolated(gym, solo, actor):
    client = actor("iso")
    request = _request(client, solo["trainer_member"])
    response = gym["owner"].post(
        f"/workspaces/{gym['ws']['id']}/connection-requests/{request['id']}/approve")
    assert response.status_code == 404
    assert gym["owner"].get(f"/workspaces/{solo['ws']['id']}/clients").status_code == 404

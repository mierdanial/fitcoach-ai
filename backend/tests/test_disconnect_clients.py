"""Disconnecting clients: client leaves, gym trainer releases, staff removes."""

import pytest

from conftest import accept, invite, onboard


def _clients(person, ws):
    response = person.get(f"/workspaces/{ws}/clients")
    assert response.status_code == 200, response.text
    return response.json()


def _join_solo(solo, client):
    accept(client, invite(solo["trainer"], solo["ws"]["id"], client.email, "client")["id"])
    return _clients(solo["trainer"], solo["ws"]["id"])[-1]


def _join_gym(gym, client, trainer_key="trainer_a"):
    ws = gym["ws"]["id"]
    accept(client, invite(gym[trainer_key], ws, client.email, "client")["id"])
    return next(c for c in _clients(gym["manager"], ws) if c["email"] == client.email)


# ------------------------------------------------------------ client leaves


def test_client_leaves_independent_trainer(solo, actor):
    ws = solo["ws"]["id"]
    client = actor("leaver1", "Lee Leaver")
    _join_solo(solo, client)
    assert client.post(f"/me/workspaces/{ws}/leave").status_code == 204

    assert _clients(solo["trainer"], ws) == []
    assert client.get("/me/coaching").json() == []
    assert client.get(f"/workspaces/{ws}").status_code == 404
    assert client.me()["home"] == {"kind": "client", "workspace_id": None}
    dash = solo["trainer"].get(f"/workspaces/{ws}/dashboard").json()
    assert dash["clients"] == 0


def test_client_leaves_gym(gym, actor):
    ws = gym["ws"]["id"]
    client = actor("gymleaver", "Gina Leaver")
    _join_gym(gym, client)
    assert client.post(f"/me/workspaces/{ws}/leave").status_code == 204
    assert all(c["email"] != client.email for c in _clients(gym["manager"], ws))
    assert _clients(gym["trainer_a"], ws) == []
    texts = [a["text"] for a in gym["owner"].get(f"/workspaces/{ws}/dashboard").json()["activity"]]
    assert "Gina Leaver left" in texts


def test_leaving_cancels_open_requests_and_invitations(gym, actor):
    ws = gym["ws"]["id"]
    client = actor("tidy")
    _join_gym(gym, client)
    pending = client.post("/connections",
                          {"trainer_code": gym["trainer_b_member"]["trainer_code"]}).json()
    client.post(f"/me/workspaces/{ws}/leave")

    statuses = {r["id"]: r["status"] for r in client.get("/me/connections").json()}
    assert statuses[pending["id"]] == "cancelled"
    # Trainer B can no longer pull them back in with the old request.
    response = gym["trainer_b"].post(
        f"/workspaces/{ws}/connection-requests/{pending['id']}/approve")
    assert response.status_code == 409


def test_client_can_rejoin_later_only_with_new_consent(solo, actor):
    ws = solo["ws"]["id"]
    client = actor("comeback")
    _join_solo(solo, client)
    client.post(f"/me/workspaces/{ws}/leave")
    request = client.post("/connections",
                          {"trainer_code": solo["trainer_member"]["trainer_code"]}).json()
    assert request["status"] == "pending"
    assert _clients(solo["trainer"], ws) == []
    solo["trainer"].post(f"/workspaces/{ws}/connection-requests/{request['id']}/approve")
    assert len(_clients(solo["trainer"], ws)) == 1


def test_leave_errors(solo, gym, actor):
    client = actor("notclient")
    onboard(client, "client")
    assert client.post(f"/me/workspaces/{solo['ws']['id']}/leave").status_code == 404
    assert client.post("/me/workspaces/does-not-exist/leave").status_code == 404
    # Staff cannot use the client "leave" to drop their staff role.
    assert gym["trainer_a"].post(f"/me/workspaces/{gym['ws']['id']}/leave").status_code == 404
    assert solo["trainer"].post(f"/me/workspaces/{solo['ws']['id']}/leave").status_code == 404
    # Leaving twice.
    other = actor("twice")
    _join_solo(solo, other)
    assert other.post(f"/me/workspaces/{solo['ws']['id']}/leave").status_code == 204
    assert other.post(f"/me/workspaces/{solo['ws']['id']}/leave").status_code == 404


def test_leaving_one_workspace_keeps_the_others(solo, gym, actor):
    client = actor("twohomes")
    _join_solo(solo, client)
    _join_gym(gym, client)
    client.post(f"/me/workspaces/{solo['ws']['id']}/leave")
    assert [c["workspace_name"] for c in client.get("/me/coaching").json()] == ["Iron House"]


# ------------------------------------------------------- trainer releases


def test_gym_trainer_releases_client_to_the_gym(gym, actor):
    ws = gym["ws"]["id"]
    client = actor("released", "Rita Released")
    row = _join_gym(gym, client)
    response = gym["trainer_a"].post(f"/workspaces/{ws}/clients/{row['member_id']}/release")
    assert response.status_code == 200 and response.json()["trainer_member_id"] is None

    assert _clients(gym["trainer_a"], ws) == []
    still = next(c for c in _clients(gym["manager"], ws) if c["member_id"] == row["member_id"])
    assert still["trainer_member_id"] is None  # still a gym client, ready to reassign
    dash = gym["owner"].get(f"/workspaces/{ws}/dashboard").json()
    assert dash["unassigned_clients"] == 1
    assert "Adam Trainer released a client" in [a["text"] for a in dash["activity"]]
    coaching = client.get("/me/coaching").json()
    assert coaching[0]["trainer_name"] is None


def test_trainer_cannot_release_someone_elses_client(gym, actor):
    ws = gym["ws"]["id"]
    row = _join_gym(gym, actor("notyours"), "trainer_a")
    response = gym["trainer_b"].post(f"/workspaces/{ws}/clients/{row['member_id']}/release")
    assert response.status_code == 404
    assert next(c for c in _clients(gym["manager"], ws)
                if c["member_id"] == row["member_id"])["trainer_name"] == "Adam Trainer"


@pytest.mark.parametrize("who", ["owner", "manager"])
def test_release_is_a_trainer_action(gym, actor, who):
    ws = gym["ws"]["id"]
    row = _join_gym(gym, actor(f"rel{who}"))
    assert gym[who].post(f"/workspaces/{ws}/clients/{row['member_id']}/release").status_code == 403


def test_release_rules(gym, solo, actor):
    ws = gym["ws"]["id"]
    client = actor("relrules")
    row = _join_gym(gym, client)
    # Clients cannot release themselves through the staff endpoint.
    assert client.post(f"/workspaces/{ws}/clients/{row['member_id']}/release").status_code == 403
    # Releasing twice, or a trainer's member id, is not found.
    gym["trainer_a"].post(f"/workspaces/{ws}/clients/{row['member_id']}/release")
    assert gym["trainer_a"].post(
        f"/workspaces/{ws}/clients/{row['member_id']}/release").status_code == 404
    trainer_id = gym["trainer_b_member"]["member_id"]
    assert gym["trainer_a"].post(
        f"/workspaces/{ws}/clients/{trainer_id}/release").status_code == 404
    # Independent trainers remove clients instead of releasing them.
    solo_row = _join_solo(solo, actor("solorel"))
    response = solo["trainer"].post(
        f"/workspaces/{solo['ws']['id']}/clients/{solo_row['member_id']}/release")
    assert response.status_code == 403


def test_release_with_foreign_ids_is_refused(gym, solo, actor):
    solo_row = _join_solo(solo, actor("foreignrel"))
    response = gym["trainer_a"].post(
        f"/workspaces/{gym['ws']['id']}/clients/{solo_row['member_id']}/release")
    assert response.status_code == 404
    response = gym["trainer_a"].post(
        f"/workspaces/{solo['ws']['id']}/clients/{solo_row['member_id']}/release")
    assert response.status_code == 404
    assert len(_clients(solo["trainer"], solo["ws"]["id"])) == 1


# --------------------------------------------------------- staff removes


def test_independent_trainer_removes_client(solo, actor):
    ws = solo["ws"]["id"]
    client = actor("kicked")
    row = _join_solo(solo, client)
    assert solo["trainer"].delete(f"/workspaces/{ws}/members/{row['member_id']}").status_code == 204
    assert _clients(solo["trainer"], ws) == []
    assert client.get("/me/coaching").json() == []


def test_removed_client_open_requests_and_invites_are_closed(gym, actor):
    ws = gym["ws"]["id"]
    client = actor("removedtidy")
    row = _join_gym(gym, client)
    pending = client.post("/connections",
                          {"trainer_code": gym["trainer_b_member"]["trainer_code"]}).json()
    gym["manager"].delete(f"/workspaces/{ws}/members/{row['member_id']}")
    statuses = {r["id"]: r["status"] for r in client.get("/me/connections").json()}
    assert statuses[pending["id"]] == "cancelled"
    assert gym["trainer_b"].post(
        f"/workspaces/{ws}/connection-requests/{pending['id']}/approve").status_code == 409


@pytest.mark.parametrize("who,allowed", [
    ("owner", True), ("manager", True), ("trainer_a", False), ("trainer_b", False),
])
def test_who_can_remove_a_gym_client(gym, actor, who, allowed):
    ws = gym["ws"]["id"]
    row = _join_gym(gym, actor(f"rm{who}"))
    response = gym[who].delete(f"/workspaces/{ws}/members/{row['member_id']}")
    assert response.status_code == (204 if allowed else 403)

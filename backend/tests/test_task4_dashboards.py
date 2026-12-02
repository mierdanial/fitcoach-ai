"""Task 4: role-specific dashboards computed from real workspace data."""

from conftest import accept, invite


def _dash(person, ws) -> dict:
    response = person.get(f"/workspaces/{ws}/dashboard")
    assert response.status_code == 200, response.text
    return response.json()


def _request(person, member) -> dict:
    response = person.post("/connections", {"trainer_code": member["trainer_code"]})
    assert response.status_code == 201, response.text
    return response.json()


def test_gym_admin_dashboard_counts(gym, actor):
    ws = gym["ws"]["id"]
    a1, a2, walkin, waiting = (actor(n) for n in ("a1", "a2", "walkin", "waiting"))
    accept(a1, invite(gym["trainer_a"], ws, a1.email, "client")["id"])
    accept(a2, invite(gym["trainer_a"], ws, a2.email, "client")["id"])
    accept(walkin, invite(gym["manager"], ws, walkin.email, "client")["id"])
    _request(waiting, gym["trainer_b_member"])
    invite(gym["owner"], ws, "future@example.com", "trainer")

    for person in (gym["owner"], gym["manager"]):
        dash = _dash(person, ws)
        assert dash["view"] == "business"
        assert dash["workspace_name"] == "Iron House"
        assert (dash["trainers"], dash["managers"], dash["clients"]) == (2, 1, 3)
        assert dash["unassigned_clients"] == 1
        assert dash["pending_requests"] == 1
        assert dash["pending_invitations"] == 1
        assert dash["new_clients_30d"] == 3
        load = {(t["name"], t["clients"], t["pending_requests"]) for t in dash["trainer_load"]}
        assert load == {("Adam Trainer", 2, 0), ("Bella Trainer", 0, 1)}
        assert dash["trainer_load"][0]["name"] == "Adam Trainer"  # busiest first
        texts = [a["text"] for a in dash["activity"]]
        assert len(texts) <= 8
        assert any("asked to train with Bella Trainer" in t for t in texts)


def test_gym_trainer_dashboard_only_counts_own_book(gym, actor):
    ws = gym["ws"]["id"]
    mine, theirs, waiting = actor("mine", "Mina"), actor("theirs"), actor("wait")
    accept(mine, invite(gym["trainer_a"], ws, mine.email, "client")["id"])
    accept(theirs, invite(gym["trainer_b"], ws, theirs.email, "client")["id"])
    _request(waiting, gym["trainer_a_member"])
    invite(gym["trainer_a"], ws, "lead@example.com", "client")

    dash = _dash(gym["trainer_a"], ws)
    assert dash["view"] == "trainer"
    assert dash["clients"] == 1
    assert dash["pending_requests"] == 1
    assert dash["pending_invitations"] == 1
    assert dash["trainer_code"] == gym["trainer_a_member"]["trainer_code"]
    assert [c["name"] for c in dash["recent_clients"]] == ["Mina"]
    # Business-only figures are not exposed to trainers.
    assert dash["trainers"] is None and dash["unassigned_clients"] is None
    assert dash["trainer_load"] == [] and dash["activity"] == []


def test_solo_trainer_dashboard(solo, actor):
    ws = solo["ws"]["id"]
    for name in ("c1", "c2"):
        client = actor(name)
        accept(client, invite(solo["trainer"], ws, client.email, "client")["id"])
    dash = _dash(solo["trainer"], ws)
    assert dash["view"] == "trainer"
    assert dash["workspace_type"] == "solo"
    assert dash["clients"] == 2 and dash["new_clients_30d"] == 2
    assert len(dash["recent_clients"]) == 2


def test_empty_dashboards_are_valid(gym, solo):
    assert _dash(solo["trainer"], solo["ws"]["id"])["clients"] == 0
    dash = _dash(gym["owner"], gym["ws"]["id"])
    assert dash["clients"] == 0 and dash["unassigned_clients"] == 0


def test_clients_and_outsiders_cannot_open_business_dashboards(gym, solo, actor):
    ws = solo["ws"]["id"]
    client = actor("dashclient")
    accept(client, invite(solo["trainer"], ws, client.email, "client")["id"])
    assert client.get(f"/workspaces/{ws}/dashboard").status_code == 403
    assert gym["owner"].get(f"/workspaces/{ws}/dashboard").status_code == 404
    assert solo["trainer"].get(f"/workspaces/{gym['ws']['id']}/dashboard").status_code == 404


def test_removed_clients_drop_out_of_counts(solo, actor):
    ws = solo["ws"]["id"]
    client = actor("leaver")
    accept(client, invite(solo["trainer"], ws, client.email, "client")["id"])
    member_id = solo["trainer"].get(f"/workspaces/{ws}/clients").json()[0]["member_id"]
    solo["trainer"].delete(f"/workspaces/{ws}/members/{member_id}")
    assert _dash(solo["trainer"], ws)["clients"] == 0

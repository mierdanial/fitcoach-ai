"""End-to-end role journeys, as a demo would run them.

Every person picks their account type, then they connect the two ways the
app offers: email invitations (owner/manager to staff and clients) and the
trainer code (clients requesting a trainer). Run with `-s` to see each step.
"""

from conftest import accept, create_workspace, invite, membership, onboard


def step(text: str) -> None:
    print(f"  - {text}")


def test_choosing_an_account_type_sends_each_person_home(actor):
    expected = {
        "gym_owner": "create_workspace",
        "personal_trainer": "create_workspace",
        "gym_staff": "awaiting_invite",
        "client": "client",
    }
    print("\nRole selection")
    for account_type, home in expected.items():
        me = onboard(actor(f"new{account_type.replace('_', '')}"), account_type)
        assert me["user"]["account_type"] == account_type
        assert me["home"]["kind"] == home
        step(f"{account_type} -> {home}")


def test_gym_journey_with_invitations_and_trainer_code(actor):
    print("\nGym journey")
    owner = actor("olivia", "Olivia Owner")
    onboard(owner, "gym_owner")
    gym = create_workspace(owner, "gym", "Iron House")
    assert owner.me()["home"] == {"kind": "gym_admin", "workspace_id": gym["id"]}
    step("Gym owner created Iron House and lands on the gym dashboard")

    # Staff sign up first, then wait for an invitation to their email.
    trainer = actor("tom", "Tom Trainer")
    assert onboard(trainer, "gym_staff")["home"]["kind"] == "awaiting_invite"
    staff_invite = invite(owner, gym["id"], trainer.email, "trainer")
    mine = trainer.get("/me/invitations").json()
    assert [i["id"] for i in mine] == [staff_invite["id"]]
    assert mine[0]["workspace_name"] == "Iron House"
    step("Owner invited Tom by email; Tom sees it under Invitations")

    me = accept(trainer, staff_invite["id"])
    assert me["home"] == {"kind": "gym_trainer", "workspace_id": gym["id"]}
    code = membership(me, gym["id"], "trainer")["trainer_code"]
    assert code and len(code) == 8
    step(f"Tom accepted, is now a gym trainer and has client code {code}")

    manager = actor("mia", "Mia Manager")
    onboard(manager, "gym_staff")
    me = accept(manager, invite(owner, gym["id"], manager.email, "manager")["id"])
    assert me["home"] == {"kind": "gym_admin", "workspace_id": gym["id"]}
    step("Owner invited Mia as manager; she lands on the gym dashboard")

    # A client finds Tom with his code. Spaces, dashes and lower case are fine.
    client = actor("cara", "Cara Client")
    onboard(client, "client")
    typed = f"{code[:4].lower()}-{code[4:].lower()}"
    request = client.post("/connections", {"trainer_code": typed, "message": "Hi Tom"})
    assert request.status_code == 201, request.text
    request = request.json()
    assert request["status"] == "pending" and request["trainer_name"] == "Tom Trainer"
    step(f"Cara entered '{typed}' and her request to Tom is pending")

    waiting = trainer.get(f"/workspaces/{gym['id']}/connection-requests").json()
    assert [r["id"] for r in waiting] == [request["id"]]
    seen_by_owner = owner.get(f"/workspaces/{gym['id']}/connection-requests").json()
    assert [r["id"] for r in seen_by_owner] == [request["id"]]
    step("Tom and the owner both see Cara's request")

    approved = trainer.post(f"/workspaces/{gym['id']}/connection-requests/{request['id']}/approve")
    assert approved.status_code == 200, approved.text
    coaching = client.get("/me/coaching").json()
    assert [(c["workspace_name"], c["trainer_name"]) for c in coaching] == [("Iron House", "Tom Trainer")]
    clients = owner.get(f"/workspaces/{gym['id']}/clients").json()
    assert [(c["display_name"], c["trainer_name"]) for c in clients] == [("Cara Client", "Tom Trainer")]
    step("Tom approved; Cara is Tom's client and appears in the gym's client list")

    # Owner invites a client by email and chooses the trainer up front.
    dan = actor("dan", "Dan Client")
    tom_member = membership(trainer.me(), gym["id"], "trainer")["member_id"]
    me = accept(dan, invite(owner, gym["id"], dan.email, "client", tom_member)["id"])
    assert me["home"]["kind"] == "client"
    assert dan.get("/me/coaching").json()[0]["trainer_name"] == "Tom Trainer"
    step("Owner invited Dan as a client of Tom; Dan accepted and is connected")


def test_independent_trainer_journey_with_trainer_code(actor):
    print("\nIndependent trainer journey")
    sam = actor("sam", "Sam Solo")
    onboard(sam, "personal_trainer")
    ws = create_workspace(sam, "solo", "Sam Strength")
    me = sam.me()
    assert me["home"] == {"kind": "solo_trainer", "workspace_id": ws["id"]}
    code = membership(me, ws["id"], "trainer")["trainer_code"]
    step(f"Sam created Sam Strength and got client code {code}")

    eve = actor("eve", "Eve Client")
    onboard(eve, "client")
    request = eve.post("/connections", {"trainer_code": code}).json()
    sam.post(f"/workspaces/{ws['id']}/connection-requests/{request['id']}/approve")
    assert eve.get("/me/coaching").json()[0]["trainer_name"] == "Sam Solo"
    step("Eve used Sam's code and Sam approved her")

    # Declined requests leave the client unconnected.
    finn = actor("finn", "Finn Client")
    onboard(finn, "client")
    request = finn.post("/connections", {"trainer_code": code}).json()
    sam.post(f"/workspaces/{ws['id']}/connection-requests/{request['id']}/decline")
    assert finn.get("/me/coaching").json() == []
    assert finn.get("/me/connections").json()[0]["status"] == "declined"
    step("Finn's request was declined and he is not connected")


def test_invitation_and_code_mistakes_are_handled(actor):
    print("\nMistakes")
    owner = actor("olga", "Olga Owner")
    onboard(owner, "gym_owner")
    gym = create_workspace(owner, "gym", "Peak Studio")
    trainer = actor("ted", "Ted Trainer")
    onboard(trainer, "gym_staff")
    code = membership(accept(trainer, invite(owner, gym["id"], trainer.email, "trainer")["id"]),
                      gym["id"], "trainer")["trainer_code"]

    client = actor("gail", "Gail Client")
    onboard(client, "client")
    wrong = "ZZZZ9999" if code != "ZZZZ9999" else "YYYY9999"
    assert client.post("/connections", {"trainer_code": wrong}).status_code == 404
    step("An unknown code is rejected with 'No trainer was found'")
    assert client.post("/connections", {"trainer_code": "ABC"}).status_code == 422
    step("A code that is too short is rejected before it reaches the server logic")
    own = trainer.post("/connections", {"trainer_code": code})
    assert own.status_code == 422 and "own trainer code" in own.text
    step("A trainer cannot request themselves with their own code")

    assert client.post("/connections", {"trainer_code": code}).status_code == 201
    assert client.post("/connections", {"trainer_code": code}).status_code == 409
    step("Asking the same trainer twice while pending is refused")

    # Invitations only work for the email they were sent to, and only once.
    stranger = actor("sly", "Sly Stranger")
    for_someone_else = invite(owner, gym["id"], "nobody@example.com", "trainer")
    assert stranger.post(f"/me/invitations/{for_someone_else['id']}/accept").status_code >= 400
    step("An invitation for another email cannot be accepted")

    late = actor("lou", "Lou Late")
    revoked = invite(owner, gym["id"], late.email, "trainer")
    assert owner.post(f"/workspaces/{gym['id']}/invitations/{revoked['id']}/revoke").status_code == 204
    assert late.post(f"/me/invitations/{revoked['id']}/accept").status_code >= 400
    step("A revoked invitation cannot be accepted")

    declined = actor("dee", "Dee Decline")
    offer = invite(owner, gym["id"], declined.email, "trainer")
    assert declined.post(f"/me/invitations/{offer['id']}/decline").status_code == 204
    assert declined.get("/me/invitations").json() == []
    assert declined.me()["memberships"] == []
    step("A declined invitation disappears and gives no access")

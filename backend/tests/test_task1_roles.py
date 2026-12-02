"""Task 1: accounts, role selection and role-based home routing."""

import pytest

from conftest import accept, invite, onboard


def test_first_sign_in_creates_user_and_asks_for_role(actor):
    me = actor("newbie", "New Person").me()
    assert me["user"]["email"] == "newbie@example.com"
    assert me["user"]["display_name"] == "New Person"
    assert me["user"]["account_type"] is None
    assert me["memberships"] == []
    assert me["home"] == {"kind": "onboarding", "workspace_id": None}


def test_repeat_sign_in_reuses_the_same_user(actor):
    person = actor("same")
    assert person.me()["user"]["id"] == person.me()["user"]["id"]


def test_unauthenticated_requests_are_rejected(client):
    assert client.get("/api/v1/me").status_code == 401


@pytest.mark.parametrize("account_type,kind", [
    ("personal_trainer", "create_workspace"),
    ("gym_owner", "create_workspace"),
    ("gym_staff", "awaiting_invite"),
    ("client", "client"),
])
def test_role_selection_routes_to_the_right_home(actor, account_type, kind):
    me = onboard(actor(f"u{account_type}"), account_type)
    assert me["user"]["account_type"] == account_type
    assert me["home"]["kind"] == kind


def test_invalid_role_is_rejected(actor):
    person = actor("bad")
    assert person.put("/me/account-type", {"account_type": "platform_admin"}).status_code == 422
    assert person.put("/me/account-type", {"account_type": "client", "x": 1}).status_code == 422


def test_trainer_with_workspace_lands_on_solo_dashboard(solo):
    home = solo["trainer"].me()["home"]
    assert home == {"kind": "solo_trainer", "workspace_id": solo["ws"]["id"]}


def test_gym_roles_land_on_their_dashboards(gym):
    ws = gym["ws"]["id"]
    assert gym["owner"].me()["home"] == {"kind": "gym_admin", "workspace_id": ws}
    assert gym["manager"].me()["home"] == {"kind": "gym_admin", "workspace_id": ws}
    assert gym["trainer_a"].me()["home"] == {"kind": "gym_trainer", "workspace_id": ws}


def test_account_type_locked_once_managing_a_workspace(solo):
    response = solo["trainer"].put("/me/account-type", {"account_type": "client"})
    assert response.status_code == 409
    assert response.json()["detail"]["code"] == "account_type_locked"


def test_account_type_can_change_before_any_workspace(actor):
    person = actor("undecided")
    onboard(person, "gym_owner")
    assert onboard(person, "personal_trainer")["home"]["kind"] == "create_workspace"


def test_display_name_update_is_validated(actor):
    person = actor("named")
    assert person.patch("/me", {"display_name": "  Nur   Aisyah "}).json()["user"][
        "display_name"] == "Nur Aisyah"
    assert person.patch("/me", {"display_name": "   "}).status_code == 422


def test_accepting_a_client_invite_sets_client_role(solo, actor):
    person = actor("fresh")
    accept(person, invite(solo["trainer"], solo["ws"]["id"], person.email, "client")["id"])
    me = person.me()
    assert me["user"]["account_type"] == "client"
    assert me["home"] == {"kind": "client", "workspace_id": solo["ws"]["id"]}


def test_existing_app_user_can_choose_client_and_keep_personal_coach(actor):
    # Existing users have no workspace; choosing "client" must not require one.
    me = onboard(actor("legacy"), "client")
    assert me["home"] == {"kind": "client", "workspace_id": None}

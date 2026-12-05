"""Shared fixtures: a real migrated SQLite database and an API client per test.

Firebase is replaced by a header-based identity so tests can act as any user:
`X-Test-User: <uid>|<email>|<name>`.
"""

from collections.abc import Iterator

import pytest
from fastapi import FastAPI, Header, HTTPException
from fastapi.testclient import TestClient
from sqlalchemy.orm import Session, sessionmaker

from app.auth import require_firebase_user
from app.db import get_db, make_engine, run_migrations
from app.platform.routes import router as platform_router


@pytest.fixture(autouse=True)
def _fresh_token_cache():
    from app.auth import clear_verification_cache
    clear_verification_cache()
    yield
    clear_verification_cache()


@pytest.fixture(autouse=True)
def _private_photo_dir(tmp_path, monkeypatch):
    """Progress photos in tests go to a temporary private folder."""
    from app.platform import photo_store
    store = photo_store.LocalPhotoStore(tmp_path / "private_media")
    monkeypatch.setattr(photo_store, "photo_store", lambda: store)
    return store


FULL_PLAN = {"solo": "trainer_pro_plus", "gym": "gym_enterprise"}


@pytest.fixture(autouse=True)
def _billing_auto_trial(request, monkeypatch):
    """Workspaces created by earlier modules' tests start on a real trial of
    the fullest plan, so those tests run under real entitlement checks.
    Billing tests opt out with @pytest.mark.billing and choose plans themselves."""
    from app.platform import billing, payment_gateways
    payment_gateways.reset_gateways()
    if request.node.get_closest_marker("billing") is None:
        def trial(db, workspace, user):
            plan = billing.plan_by_code(db, FULL_PLAN[workspace.type])
            billing.start_trial(db, workspace, user, plan, check_eligibility=False)
        monkeypatch.setattr(billing, "after_workspace_created", trial)
    yield
    payment_gateways.reset_gateways()


@pytest.fixture
def engine(tmp_path):
    url = f"sqlite:///{(tmp_path / 'test.db').as_posix()}"
    run_migrations(url)  # exercises the real migrations, not create_all
    engine = make_engine(url)
    yield engine
    engine.dispose()


@pytest.fixture
def client(engine) -> Iterator[TestClient]:
    factory = sessionmaker(bind=engine, expire_on_commit=False)

    def _db() -> Iterator[Session]:
        session = factory()
        try:
            yield session
            session.commit()
        except Exception:
            session.rollback()
            raise
        finally:
            session.close()

    async def _token(x_test_user: str | None = Header(default=None)) -> dict:
        if not x_test_user:
            raise HTTPException(status_code=401, detail="Authentication required.")
        uid, email, *rest = x_test_user.split("|")
        return {"uid": uid, "email": email, "email_verified": True,
                "name": rest[0] if rest else ""}

    app = FastAPI()
    app.include_router(platform_router, prefix="/api/v1")
    app.dependency_overrides[get_db] = _db
    app.dependency_overrides[require_firebase_user] = _token
    with TestClient(app) as test_client:
        yield test_client


class Actor:
    """A signed-in test user making API calls."""

    def __init__(self, client: TestClient, uid: str, name: str):
        self.client = client
        self.email = f"{uid}@example.com"
        self.headers = {"X-Test-User": f"{uid}|{self.email}|{name}"}

    def get(self, path, **kw):
        return self.client.get(f"/api/v1{path}", headers=self.headers, **kw)

    def post(self, path, json=None, **kw):
        return self.client.post(f"/api/v1{path}", json=json, headers=self.headers, **kw)

    def put(self, path, json=None, **kw):
        return self.client.put(f"/api/v1{path}", json=json, headers=self.headers, **kw)

    def patch(self, path, json=None, **kw):
        return self.client.patch(f"/api/v1{path}", json=json, headers=self.headers, **kw)

    def delete(self, path, **kw):
        return self.client.delete(f"/api/v1{path}", headers=self.headers, **kw)

    def me(self) -> dict:
        response = self.get("/me")
        assert response.status_code == 200, response.text
        return response.json()


@pytest.fixture
def actor(client):
    def make(uid: str, name: str | None = None) -> Actor:
        return Actor(client, uid, name or uid.title())
    return make


# ------------------------------------------------------------ scenario helpers


def onboard(person: Actor, account_type: str) -> dict:
    response = person.put("/me/account-type", {"account_type": account_type})
    assert response.status_code == 200, response.text
    return response.json()


def create_workspace(person: Actor, type_: str, name: str) -> dict:
    response = person.post("/workspaces", {"type": type_, "name": name})
    assert response.status_code == 201, response.text
    return response.json()


def invite(person: Actor, workspace_id: str, email: str, role: str,
           trainer_member_id: str | None = None) -> dict:
    body = {"email": email, "role": role}
    if trainer_member_id:
        body["trainer_member_id"] = trainer_member_id
    response = person.post(f"/workspaces/{workspace_id}/invitations", body)
    assert response.status_code == 201, response.text
    return response.json()


def accept(person: Actor, invitation_id: str) -> dict:
    response = person.post(f"/me/invitations/{invitation_id}/accept")
    assert response.status_code == 200, response.text
    return response.json()


def membership(me: dict, workspace_id: str, role: str) -> dict:
    return next(m for m in me["memberships"]
                if m["workspace_id"] == workspace_id and m["role"] == role)


@pytest.fixture
def gym(actor):
    """A gym with an owner, a manager and two trainers, all through the API."""
    owner = actor("owner", "Olivia Owner")
    onboard(owner, "gym_owner")
    ws = create_workspace(owner, "gym", "Iron House")
    manager = actor("manager", "Mia Manager")
    accept(manager, invite(owner, ws["id"], manager.email, "manager")["id"])
    trainer_a = actor("trainera", "Adam Trainer")
    accept(trainer_a, invite(manager, ws["id"], trainer_a.email, "trainer")["id"])
    trainer_b = actor("trainerb", "Bella Trainer")
    accept(trainer_b, invite(owner, ws["id"], trainer_b.email, "trainer")["id"])
    return {
        "ws": ws, "owner": owner, "manager": manager,
        "trainer_a": trainer_a, "trainer_b": trainer_b,
        "trainer_a_member": membership(trainer_a.me(), ws["id"], "trainer"),
        "trainer_b_member": membership(trainer_b.me(), ws["id"], "trainer"),
    }


@pytest.fixture
def solo(actor):
    """An independent trainer with their own workspace."""
    trainer = actor("solo", "Sam Solo")
    onboard(trainer, "personal_trainer")
    ws = create_workspace(trainer, "solo", "Sam Strength Coaching")
    return {"ws": ws, "trainer": trainer,
            "trainer_member": membership(trainer.me(), ws["id"], "trainer")}


def pytest_configure(config):
    config.addinivalue_line("markers", "billing: test manages workspace subscriptions itself")

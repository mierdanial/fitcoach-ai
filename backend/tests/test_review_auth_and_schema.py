"""Phase 1 review: the real Firebase token check and migration/model parity."""

import asyncio

import pytest
from alembic.autogenerate import compare_metadata
from alembic.migration import MigrationContext
from fastapi import HTTPException
from fastapi.security import HTTPAuthorizationCredentials

from app import auth, models  # noqa: F401
from app.db import Base


def _call(monkeypatch, decoded=None, error=None, scheme="Bearer", token="t"):
    def verify(_token):
        if error:
            raise error
        return decoded

    monkeypatch.setattr(auth.firebase_auth, "verify_id_token", verify)
    credentials = HTTPAuthorizationCredentials(scheme=scheme, credentials=token)
    return asyncio.run(auth.require_firebase_user(credentials))


def test_verified_token_is_accepted(monkeypatch):
    decoded = {"uid": "u1", "email": "a@example.com", "email_verified": True}
    assert _call(monkeypatch, decoded) == decoded


def test_unverified_email_is_refused(monkeypatch):
    with pytest.raises(HTTPException) as caught:
        _call(monkeypatch, {"uid": "u1", "email": "a@example.com", "email_verified": False})
    assert caught.value.status_code == 403


@pytest.mark.parametrize("error", [
    auth.firebase_auth.InvalidIdTokenError("bad"),
    auth.firebase_auth.ExpiredIdTokenError("old", cause=None),
    auth.firebase_auth.RevokedIdTokenError("revoked"),
    ValueError("anything else"),
])
def test_bad_tokens_are_refused(monkeypatch, error):
    with pytest.raises(HTTPException) as caught:
        _call(monkeypatch, error=error)
    assert caught.value.status_code == 401


def test_missing_or_wrong_scheme_is_refused(monkeypatch):
    with pytest.raises(HTTPException) as caught:
        asyncio.run(auth.require_firebase_user(None))
    assert caught.value.status_code == 401
    with pytest.raises(HTTPException):
        _call(monkeypatch, {"uid": "u1", "email_verified": True}, scheme="Basic")


def test_token_without_uid_is_refused(monkeypatch):
    with pytest.raises(HTTPException) as caught:
        _call(monkeypatch, {"email_verified": True})
    assert caught.value.status_code == 401


def test_migrations_match_the_models(engine):
    """Every table, column, index and constraint in the code exists in the
    migrations, so production schemas match what the app expects."""
    with engine.connect() as conn:
        diff = compare_metadata(MigrationContext.configure(conn), Base.metadata)
    assert diff == []


def test_every_platform_route_requires_authentication(client):
    from app.platform.routes import router
    for route in router.routes:
        path = "/api/v1" + route.path.replace("{workspace_id}", "w").replace(
            "{member_id}", "m").replace("{invitation_id}", "i").replace(
            "{request_id}", "r").replace("{client_member_id}", "c")
        for method in route.methods:
            response = client.request(method, path, json={})
            assert response.status_code == 401, (method, path, response.status_code)

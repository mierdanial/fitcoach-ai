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
    def verify(_token, check_revoked=False):
        assert check_revoked, "revocation must be checked on every request"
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
    import re
    paths = client.app.openapi()["paths"]
    calls = [(method.upper(), path) for path, ops in paths.items() for method in ops]
    assert len(calls) >= 40  # platform + scheduling endpoints
    # Payment providers call the webhook without a user token; it is
    # authenticated by the provider's signature instead (checked below).
    public = {("POST", "/api/v1/billing/webhooks/{provider}")}
    for method, path in calls:
        if (method, path) in public:
            continue
        url = re.sub(r"\{[^}]+\}", "x", path)
        response = client.request(method, url, json={})
        assert response.status_code == 401, (method, path, response.status_code)
    unsigned = client.post("/api/v1/billing/webhooks/sandbox", json={"id": "evt", "type": "payment.succeeded"})
    assert unsigned.status_code == 400
    assert unsigned.json()["detail"]["code"] == "invalid_signature"


def test_migrations_upgrade_a_database_that_already_has_data(tmp_path):
    """Upgrading must work on real data (foreign keys on), not only on an empty
    database, e.g. adding columns must not rebuild referenced tables."""
    import sqlite3
    from alembic import command
    from alembic.config import Config
    from app.db import BACKEND_DIR

    path = tmp_path / "existing.db"
    config = Config(str(BACKEND_DIR / "alembic.ini"))
    config.set_main_option("sqlalchemy.url", f"sqlite:///{path.as_posix()}")
    command.upgrade(config, "0002")
    db = sqlite3.connect(path)
    db.executescript("""
        PRAGMA foreign_keys=ON;
        INSERT INTO users (id, firebase_uid, email, display_name, is_platform_admin,
                           created_at, updated_at)
        VALUES ('u', 'f', 'e@example.com', 'T', 0, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP);
        INSERT INTO workspaces (id, type, name, timezone, status, created_by_user_id, created_at)
        VALUES ('w', 'solo', 'W', 'Asia/Kuala_Lumpur', 'active', 'u', CURRENT_TIMESTAMP);
        INSERT INTO workspace_members (id, workspace_id, user_id, role, status, created_at)
        VALUES ('m', 'w', 'u', 'trainer', 'active', CURRENT_TIMESTAMP);
    """)
    db.close()
    command.upgrade(config, "head")
    command.downgrade(config, "0002")
    command.upgrade(config, "head")
    db = sqlite3.connect(path)
    assert db.execute("SELECT trainer_member_id FROM trainer_schedules").fetchall() == [("m",)]
    assert db.execute("SELECT COUNT(*) FROM workspace_members").fetchone() == (1,)
    db.close()

"""Credential selection tests; no Firebase project or network access required."""

from unittest.mock import Mock

import pytest

from app import firebase_setup


@pytest.fixture
def startup(monkeypatch, tmp_path):
    monkeypatch.delenv("FIREBASE_SERVICE_ACCOUNT_JSON", raising=False)
    get_app = Mock(side_effect=ValueError("No default app"))
    certificate = Mock(return_value=object())
    initialize = Mock()
    credential_file = tmp_path / "firebase-service-account.json"
    monkeypatch.setattr(firebase_setup.firebase_admin, "get_app", get_app)
    monkeypatch.setattr(firebase_setup.credentials, "Certificate", certificate)
    monkeypatch.setattr(firebase_setup.firebase_admin, "initialize_app", initialize)
    monkeypatch.setattr(
        firebase_setup, "FIREBASE_SERVICE_ACCOUNT_FILE", credential_file
    )
    return get_app, certificate, initialize, credential_file


def test_existing_app_is_reused(startup):
    get_app, certificate, initialize, _ = startup
    get_app.side_effect = None
    firebase_setup.initialize_firebase_admin()
    certificate.assert_not_called()
    initialize.assert_not_called()


def test_environment_credential_takes_precedence(monkeypatch, startup):
    _, certificate, initialize, credential_file = startup
    credential_file.write_text('{}', encoding='utf-8')
    monkeypatch.setenv("FIREBASE_SERVICE_ACCOUNT_JSON", '{"project_id":"test"}')
    firebase_setup.initialize_firebase_admin()
    certificate.assert_called_once_with({"project_id": "test"})
    initialize.assert_called_once_with(certificate.return_value)


def test_local_file_is_used_when_environment_is_empty(monkeypatch, startup):
    _, certificate, initialize, credential_file = startup
    credential_file.write_text('{}', encoding='utf-8')
    monkeypatch.setenv("FIREBASE_SERVICE_ACCOUNT_JSON", "  ")
    firebase_setup.initialize_firebase_admin()
    certificate.assert_called_once_with(str(credential_file))
    initialize.assert_called_once_with(certificate.return_value)


def test_missing_credentials_fail_with_setup_instructions(startup):
    _, certificate, initialize, _ = startup
    with pytest.raises(RuntimeError, match="Firebase credentials were not found"):
        firebase_setup.initialize_firebase_admin()
    certificate.assert_not_called()
    initialize.assert_not_called()


def test_malformed_environment_does_not_fall_back_to_another_project(
    monkeypatch, startup
):
    _, certificate, initialize, credential_file = startup
    credential_file.write_text('{}', encoding='utf-8')
    monkeypatch.setenv("FIREBASE_SERVICE_ACCOUNT_JSON", "invalid json")
    with pytest.raises(RuntimeError, match="contains invalid JSON"):
        firebase_setup.initialize_firebase_admin()
    certificate.assert_not_called()
    initialize.assert_not_called()


def test_invalid_certificate_is_reported_without_initializing(monkeypatch, startup):
    _, certificate, initialize, _ = startup
    monkeypatch.setenv("FIREBASE_SERVICE_ACCOUNT_JSON", '{}')
    certificate.side_effect = ValueError("Invalid certificate")
    with pytest.raises(RuntimeError, match="from environment variable"):
        firebase_setup.initialize_firebase_admin()
    initialize.assert_not_called()

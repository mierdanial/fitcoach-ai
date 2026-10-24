"""Firebase Admin startup shared by local and hosted deployments."""

import json
import os
from pathlib import Path

import firebase_admin
from firebase_admin import credentials


BACKEND_DIR = Path(__file__).resolve().parent.parent
FIREBASE_SERVICE_ACCOUNT_FILE = BACKEND_DIR / "firebase-service-account.json"
FIREBASE_SERVICE_ACCOUNT_ENV = "FIREBASE_SERVICE_ACCOUNT_JSON"


def initialize_firebase_admin():
    """Use an existing app, an environment credential, or the local JSON file."""
    try:
        firebase_admin.get_app()
        return
    except ValueError:
        pass

    service_account_json = os.getenv(FIREBASE_SERVICE_ACCOUNT_ENV, "").strip()
    if service_account_json:
        try:
            service_account_data = json.loads(service_account_json)
        except json.JSONDecodeError as error:
            raise RuntimeError(
                "FIREBASE_SERVICE_ACCOUNT_JSON contains invalid JSON."
            ) from error

        try:
            credential = credentials.Certificate(service_account_data)
            firebase_admin.initialize_app(credential)
        except Exception as error:
            raise RuntimeError(
                "Unable to initialise Firebase Admin from environment variable."
            ) from error
        return

    if FIREBASE_SERVICE_ACCOUNT_FILE.exists():
        credential = credentials.Certificate(str(FIREBASE_SERVICE_ACCOUNT_FILE))
        firebase_admin.initialize_app(credential)
        return

    raise RuntimeError(
        "Firebase credentials were not found.\n"
        f"For local development, provide: {FIREBASE_SERVICE_ACCOUNT_FILE}\n"
        f"For hosting, set: {FIREBASE_SERVICE_ACCOUNT_ENV}"
    )

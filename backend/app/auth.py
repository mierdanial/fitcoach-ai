"""Firebase ID-token verification shared by every authenticated endpoint."""

import asyncio
import threading
import time

from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from firebase_admin import auth as firebase_auth


# ======================================================
# FIREBASE AUTHENTICATION
# ======================================================

bearer_scheme = HTTPBearer(
    auto_error=False,
)

# Tokens that passed the full check (signature, expiry, revocation, disabled
# account) recently. Re-checking revocation costs a ~250 ms call to Firebase,
# so a token is re-checked at most once a minute: a disabled or signed-out
# account loses access within REVOCATION_RECHECK_SECONDS.
REVOCATION_RECHECK_SECONDS = 60
_MAX_CACHED_TOKENS = 10_000
_verified: dict[str, tuple[float, dict]] = {}
_verified_lock = threading.Lock()


def clear_verification_cache() -> None:
    with _verified_lock:
        _verified.clear()


def _cached(token: str) -> dict | None:
    now = time.monotonic()
    with _verified_lock:
        entry = _verified.get(token)
        if entry is None:
            return None
        if entry[0] <= now:
            del _verified[token]
            return None
        return entry[1]


def _remember(token: str, decoded: dict) -> None:
    now = time.monotonic()
    ttl = REVOCATION_RECHECK_SECONDS
    exp = decoded.get("exp")
    if isinstance(exp, (int, float)):
        ttl = min(ttl, max(0.0, exp - time.time()))
    with _verified_lock:
        if len(_verified) >= _MAX_CACHED_TOKENS:
            for key in [k for k, (until, _) in _verified.items() if until <= now] or list(_verified)[:1000]:
                _verified.pop(key, None)
        _verified[token] = (now + ttl, decoded)


def _verify(token: str) -> dict:
    """Full Firebase check, at most once a minute per token."""
    decoded = _cached(token)
    if decoded is None:
        decoded = firebase_auth.verify_id_token(token, check_revoked=True)
        if decoded.get("email_verified", False):
            _remember(token, decoded)
    return decoded


async def require_firebase_user(
    authorization:
        HTTPAuthorizationCredentials
        | None = Depends(
            bearer_scheme
        ),
):
    """
    Verify the Firebase ID token sent
    by the Flutter application.
    """

    if authorization is None:
        raise HTTPException(
            status_code=401,
            detail='Authentication required.',
            headers={
                'WWW-Authenticate': 'Bearer',
            },
        )

    if (
        authorization.scheme.lower()
        != 'bearer'
    ):
        raise HTTPException(
            status_code=401,
            detail=(
                'Invalid authentication scheme.'
            ),
            headers={
                'WWW-Authenticate': 'Bearer',
            },
        )

    token = authorization.credentials

    if not token:
        raise HTTPException(
            status_code=401,
            detail=(
                'Firebase ID token is missing.'
            ),
        )

    try:
        # Firebase verification is synchronous.
        # Run it in another thread so it does not
        # block FastAPI's event loop.
        # _verify also asks Firebase whether the account was disabled or
        # signed out everywhere (re-checked at least once a minute).
        decoded_token = await asyncio.to_thread(_verify, token)

        uid = decoded_token.get(
            'uid'
        )

        if not uid:
            raise HTTPException(
                status_code=401,
                detail=(
                    'Firebase user ID '
                    'was not found.'
                ),
            )

        email_verified = decoded_token.get(
            'email_verified',
            False,
        )

        if not email_verified:
            raise HTTPException(
                status_code=403,
                detail=(
                    'Please verify your email '
                    'before using FitCoach AI.'
                ),
            )

        return decoded_token

    except HTTPException:
        raise

    except firebase_auth.ExpiredIdTokenError:
        raise HTTPException(
            status_code=401,
            detail=(
                'Your login session has expired. '
                'Please sign in again.'
            ),
        )

    except firebase_auth.RevokedIdTokenError:
        raise HTTPException(
            status_code=401,
            detail=(
                'Your login session is no '
                'longer valid.'
            ),
        )

    except firebase_auth.UserDisabledError:
        raise HTTPException(
            status_code=403,
            detail=(
                'This Firebase account '
                'has been disabled.'
            ),
        )

    except firebase_auth.InvalidIdTokenError:
        raise HTTPException(
            status_code=401,
            detail=(
                'Invalid Firebase '
                'authentication token.'
            ),
        )

    except Exception as error:
        print(
            'Firebase authentication error:',
            error,
        )

        raise HTTPException(
            status_code=401,
            detail=(
                'Unable to verify Firebase '
                'authentication.'
            ),
        )

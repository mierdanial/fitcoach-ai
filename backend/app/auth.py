"""Firebase ID-token verification shared by every authenticated endpoint."""

import asyncio

from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from firebase_admin import auth as firebase_auth


# ======================================================
# FIREBASE AUTHENTICATION
# ======================================================

bearer_scheme = HTTPBearer(
    auto_error=False,
)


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
        decoded_token = await asyncio.to_thread(
            firebase_auth.verify_id_token,
            token,
        )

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

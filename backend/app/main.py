import asyncio
import json
import os

from contextlib import asynccontextmanager
from pathlib import Path

import firebase_admin
import httpx

from firebase_admin import auth as firebase_auth
from firebase_admin import credentials

from fastapi import (
    Depends,
    FastAPI,
    HTTPException,
    Request,
)

from fastapi.middleware.cors import CORSMiddleware

from fastapi.security import (
    HTTPAuthorizationCredentials,
    HTTPBearer,
)

from .analytics import (
    calculate_stats,
    overload_analysis,
)

from .config import get_settings
from .llm import LlmService
from .rag import RagService, build_context

from .schemas import (
    AdaptiveRequest,
    AdaptiveResponse,
    ChatRequest,
    ChatResponse,
    PlanRequest,
    PlanResponse,
    RagRequest,
    RagSource,
)


settings = get_settings()


# ======================================================
# FIREBASE ADMIN
# ======================================================

BACKEND_DIR = (
    Path(__file__)
    .resolve()
    .parent
    .parent
)

FIREBASE_SERVICE_ACCOUNT_FILE = (
    BACKEND_DIR
    / 'firebase-service-account.json'
)

FIREBASE_SERVICE_ACCOUNT_ENV = (
    'FIREBASE_SERVICE_ACCOUNT_JSON'
)


def initialize_firebase_admin():
    """
    Initialize Firebase Admin once.

    Local development:
        Uses firebase-service-account.json

    Production / Railway:
        Uses FIREBASE_SERVICE_ACCOUNT_JSON
        environment variable.
    """

    try:
        firebase_admin.get_app()
        return

    except ValueError:
        pass

    # ==================================================
    # OPTION 1:
    # Production environment variable
    # ==================================================

    service_account_json = os.getenv(
        FIREBASE_SERVICE_ACCOUNT_ENV,
        '',
    ).strip()

    if service_account_json:
        try:
            service_account_data = json.loads(
                service_account_json
            )

            credential = credentials.Certificate(
                service_account_data
            )

            firebase_admin.initialize_app(
                credential
            )

            print(
                'Firebase Admin initialised '
                'from environment variable.'
            )

            return

        except json.JSONDecodeError as error:
            raise RuntimeError(
                'FIREBASE_SERVICE_ACCOUNT_JSON '
                'contains invalid JSON.'
            ) from error

        except Exception as error:
            raise RuntimeError(
                'Unable to initialise Firebase '
                'Admin from environment variable.'
            ) from error

    # ==================================================
    # OPTION 2:
    # Local service-account JSON file
    # ==================================================

    if FIREBASE_SERVICE_ACCOUNT_FILE.exists():
        credential = credentials.Certificate(
            str(
                FIREBASE_SERVICE_ACCOUNT_FILE
            )
        )

        firebase_admin.initialize_app(
            credential
        )

        print(
            'Firebase Admin initialised '
            'from local service account file.'
        )

        return

    # ==================================================
    # NO FIREBASE CREDENTIALS FOUND
    # ==================================================

    raise RuntimeError(
        'Firebase credentials were not found.\n'
        'For local development, provide:\n'
        f'  {FIREBASE_SERVICE_ACCOUNT_FILE}\n'
        'For production, set:\n'
        f'  {FIREBASE_SERVICE_ACCOUNT_ENV}'
    )

def initialize_firebase_admin():
    """
    Initialize Firebase Admin once when
    the FastAPI backend starts.
    """

    try:
        firebase_admin.get_app()

        return

    except ValueError:
        pass

    if not FIREBASE_SERVICE_ACCOUNT_FILE.exists():
        raise RuntimeError(
            'Firebase service account file '
            'was not found.\n'
            f'Expected location: '
            f'{FIREBASE_SERVICE_ACCOUNT_FILE}'
        )

    credential = credentials.Certificate(
        str(
            FIREBASE_SERVICE_ACCOUNT_FILE
        )
    )

    firebase_admin.initialize_app(
        credential
    )

    print(
        'Firebase Admin initialised.'
    )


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


# ======================================================
# APPLICATION STARTUP / SHUTDOWN
# ======================================================

@asynccontextmanager
async def lifespan(
    app: FastAPI,
):

    # ----------------------------------------------
    # FIREBASE
    # ----------------------------------------------

    initialize_firebase_admin()

    # ----------------------------------------------
    # RAG
    # ----------------------------------------------

    rag_service = RagService(
        settings
    )

    rag_service.load()

    # ----------------------------------------------
    # HTTP CLIENT
    # ----------------------------------------------

    http_client = httpx.AsyncClient(
        timeout=httpx.Timeout(
            settings.request_timeout,
            connect=15,
        )
    )

    # ----------------------------------------------
    # LLM
    # ----------------------------------------------

    llm_service = LlmService(
        settings,
        http_client,
    )

    app.state.rag = rag_service
    app.state.llm = llm_service

    yield

    await http_client.aclose()


# ======================================================
# FASTAPI APP
# ======================================================

app = FastAPI(
    title=settings.app_name,
    version=settings.app_version,
    lifespan=lifespan,
)


# ======================================================
# CORS
# ======================================================

app.add_middleware(
    CORSMiddleware,
    allow_origins=['*'],
    allow_methods=['*'],
    allow_headers=['*'],
    allow_credentials=False,
)


# ======================================================
# SERVICE HELPERS
# ======================================================

def rag(
    request: Request,
) -> RagService:
    return request.app.state.rag


def llm(
    request: Request,
) -> LlmService:
    return request.app.state.llm


# ======================================================
# PUBLIC ENDPOINTS
# ======================================================

@app.get('/')
async def root():
    return {
        'name':
            settings.app_name,

        'version':
            settings.app_version,

        'docs':
            '/docs',
    }


@app.get(
    f'{settings.api_prefix}/health'
)
async def health(
    request: Request,
):

    service = rag(
        request
    )

    return {
        'status':
            'ok',

        'version':
            settings.app_version,

        'embedding_model':
            settings.embedding_model,

        'llm_model':
            settings.openrouter_model,

        'openrouter_configured':
            bool(
                settings.openrouter_api_key
            ),

        'firebase_auth':
            True,

        'knowledge_chunks':
            len(
                service.chunks
            ),
    }


# ======================================================
# RAG RETRIEVAL
# ======================================================

@app.post(
    f'{settings.api_prefix}/rag/retrieve',
    response_model=list[RagSource],
)
async def retrieve(
    body: RagRequest,
    request: Request,

    firebase_user=Depends(
        require_firebase_user
    ),
):

    return rag(
        request
    ).retrieve(
        body.query,
        body.k,
    )


# ======================================================
# PLAN GENERATION
# ======================================================

@app.post(
    f'{settings.api_prefix}/plans/generate',
    response_model=PlanResponse,
)
async def generate_plan(
    body: PlanRequest,
    request: Request,

    firebase_user=Depends(
        require_firebase_user
    ),
):

    profile = body.profile

    query = ' '.join(
        [
            *profile.goals,

            profile.level,

            'exercise programming',

            'training plan',

            'progressive overload',

            'nutrition',

            'recovery',

            profile.injuries,
        ]
    )

    sources = rag(
        request
    ).retrieve(
        query,
        settings.top_k,
    )

    plan = await llm(
        request
    ).generate_plan(
        profile,
        build_context(
            sources
        ),
    )

    return PlanResponse(
        plan=plan,
        sources=sources,
    )


# ======================================================
# ADAPTIVE ANALYSIS
# ======================================================

@app.post(
    f'{settings.api_prefix}/adaptive/analyze',
    response_model=AdaptiveResponse,
)
async def adaptive_analysis(
    body: AdaptiveRequest,
    request: Request,

    firebase_user=Depends(
        require_firebase_user
    ),
):

    if len(
        body.workouts
    ) < 3:
        raise HTTPException(
            status_code=400,
            detail=(
                'At least 3 workout entries are '
                'required for adaptive analysis.'
            ),
        )

    sources = rag(
        request
    ).retrieve(
        (
            'progressive overload training '
            'adaptation periodization '
            'progression recovery'
        ),
        settings.top_k,
    )

    report = await llm(
        request
    ).adaptive_analysis(
        body.profile,
        body.workouts,
        build_context(
            sources
        ),
    )

    return AdaptiveResponse(
        report=report,
        sources=sources,
    )


# ======================================================
# AI COACH
# ======================================================

@app.post(
    f'{settings.api_prefix}/coach/chat',
    response_model=ChatResponse,
)
async def coach(
    body: ChatRequest,
    request: Request,

    firebase_user=Depends(
        require_firebase_user
    ),
):

    sources = rag(
        request
    ).retrieve(
        body.message,
        settings.top_k,
    )

    reply = await llm(
        request
    ).chat(
        body,
        build_context(
            sources
        ),
    )

    return ChatResponse(
        reply=reply,
        sources=sources,
    )


# ======================================================
# ANALYTICS
# ======================================================

@app.post(
    f'{settings.api_prefix}/analytics/stats',
)
async def stats(
    body: AdaptiveRequest,

    firebase_user=Depends(
        require_firebase_user
    ),
):

    return calculate_stats(
        body.workouts,
        body.client_today,
    )


@app.post(
    f'{settings.api_prefix}/analytics/overload',
)
async def overload(
    body: AdaptiveRequest,

    firebase_user=Depends(
        require_firebase_user
    ),
):

    return overload_analysis(
        body.workouts
    )
import asyncio
import logging
from contextlib import asynccontextmanager

import httpx

from fastapi import (
    Depends,
    FastAPI,
    HTTPException,
    Request,
)

from fastapi.middleware.cors import CORSMiddleware

from .analytics import (
    calculate_stats,
    overload_analysis,
)

from .auth import require_firebase_user
from .config import get_settings
from .db import run_migrations
from .firebase_setup import initialize_firebase_admin
from .llm import LlmService
from .platform.routes import router as platform_router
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
    # DATABASE (workspaces, roles, relationships)
    # ----------------------------------------------

    if settings.auto_migrate:
        run_migrations(settings.resolved_database_url)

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

    # ----------------------------------------------
    # BILLING CYCLE (trials, renewals, retries, grace)
    # ----------------------------------------------

    billing_task = None
    if settings.billing_cycle_minutes > 0:
        billing_task = asyncio.create_task(_billing_loop(settings.billing_cycle_minutes))

    yield

    if billing_task is not None:
        billing_task.cancel()
    await http_client.aclose()


def _run_billing_cycle_once() -> dict:
    from .db import _session_factory
    from .platform.billing import run_billing_cycle
    session = _session_factory()()
    try:
        result = run_billing_cycle(session)
        session.commit()
        return result
    except Exception:
        session.rollback()
        raise
    finally:
        session.close()


async def _billing_loop(minutes: int) -> None:
    log = logging.getLogger("fitcoach.billing")
    while True:
        try:
            result = await asyncio.to_thread(_run_billing_cycle_once)
            if any(result.values()):
                log.info("Billing cycle: %s", result)
        except asyncio.CancelledError:
            raise
        except Exception:  # keep the loop alive; the next run retries
            log.exception("Billing cycle failed")
        await asyncio.sleep(minutes * 60)


# ======================================================
# FASTAPI APP
# ======================================================

app = FastAPI(
    title=settings.app_name,
    version=settings.app_version,
    lifespan=lifespan,
)

app.include_router(platform_router, prefix=settings.api_prefix)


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
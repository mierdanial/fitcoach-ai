import json
import re
from typing import TypeVar

import httpx
from fastapi import HTTPException
from pydantic import BaseModel

from .analytics import (
    calculate_stats,
    overload_analysis,
)
from .config import Settings
from .schemas import (
    AdaptiveReport,
    ChatRequest,
    TrainingPlan,
    UserProfile,
    WorkoutEntry,
)


T = TypeVar("T", bound=BaseModel)


class LlmService:
    def __init__(
        self,
        settings: Settings,
        client: httpx.AsyncClient,
    ):
        self.settings = settings
        self.client = client

    async def _call(
        self,
        messages: list[dict],
        *,
        max_tokens: int,
        response_model: type[T] | None = None,
    ) -> str | T:

        if not self.settings.openrouter_api_key:
            raise HTTPException(
                status_code=503,
                detail=(
                    "OPENROUTER_API_KEY is not configured."
                ),
            )

        payload: dict = {
            "model": self.settings.openrouter_model,
            "messages": messages,
            "temperature": 0.3,
            "max_tokens": max_tokens,
        }

        if response_model is not None:
            payload["provider"] = {
                "require_parameters": True,
            }

            payload["response_format"] = {
                "type": "json_schema",
                "json_schema": {
                    "name": response_model.__name__,
                    "strict": True,
                    "schema": response_model.model_json_schema(),
                },
            }

        try:
            response = await self.client.post(
                self.settings.openrouter_url,
                headers={
                    "Authorization": (
                        "Bearer "
                        + self.settings.openrouter_api_key
                    ),
                    "Content-Type": "application/json",
                    "HTTP-Referer": "https://coachring.local",
                    "X-Title": "CoachRing",
                },
                json=payload,
            )

            response.raise_for_status()

        except httpx.TimeoutException:
            raise HTTPException(
                status_code=504,
                detail="OpenRouter request timed out.",
            )

        except httpx.HTTPStatusError as exc:
            raise HTTPException(
                status_code=502,
                detail=(
                    "OpenRouter error "
                    f"{exc.response.status_code}: "
                    f"{exc.response.text[:500]}"
                ),
            )

        except httpx.RequestError as exc:
            raise HTTPException(
                status_code=502,
                detail=(
                    "Unable to connect to OpenRouter: "
                    f"{exc}"
                ),
            )

        try:
            data = response.json()

            content = (
                data["choices"][0]
                ["message"]["content"]
            )

        except (
            KeyError,
            IndexError,
            TypeError,
            ValueError,
        ):
            raise HTTPException(
                status_code=502,
                detail=(
                    "Unexpected response from OpenRouter."
                ),
            )

        content = str(content).strip()

        if response_model is None:
            return content

        # Remove markdown code fences if model
        # returns ```json ... ```
        content = re.sub(
            r"^```(?:json)?\s*",
            "",
            content,
            flags=re.IGNORECASE,
        )

        content = re.sub(
            r"\s*```$",
            "",
            content,
        )

        try:
            return response_model.model_validate_json(
                content
            )

        except Exception as exc:
            raise HTTPException(
                status_code=502,
                detail=(
                    "The model returned invalid "
                    f"structured output: {exc}"
                ),
            )

    # ==================================================
    # PLAN GENERATION
    # ==================================================

    async def generate_plan(
        self,
        profile: UserProfile,
        rag_context: str,
    ) -> TrainingPlan:

        profile_json = json.dumps(
            profile.model_dump(),
            indent=2,
            default=str,
        )

        prompt = f"""
You are the CoachRing AI coach, an evidence-grounded
fitness coaching assistant.

CLOSED-KNOWLEDGE RULE
=====================

For fitness, training, nutrition, recovery and
exercise recommendations, use ONLY the SPORT
SCIENCE KNOWLEDGE supplied below.

The CLIENT PROFILE may be used only for
personalisation.

Never add fitness facts from your pretrained
knowledge.

If the retrieved evidence does not support an
exact claim, dosage, calorie figure, macro value,
progression percentage or medical recommendation,
do not invent one.

SPORT SCIENCE KNOWLEDGE
=======================

{rag_context}

CLIENT PROFILE
==============

{profile_json}

TASK
====

Create a personalised {profile.days}-day-per-week,
12-week fitness plan.

weekly_workout_plan:
Create exactly {profile.days} training days.

For each day include:
- focus
- exercises
- sets
- reps
- rest
- one coaching cue

progressive_overload_strategy:
Give measurable progression instructions supported
by the supplied sport-science evidence.

nutrition_guide:
Respect the client's dietary preferences.

Only provide exact calories or macros if the
supplied knowledge supports determining them from
the available client information.

recovery_protocol:
Give evidence-grounded recovery recommendations.

milestones:
Give milestones for weeks 2, 4, 8 and 12.

coach_notes:
Give 3 to 5 personalised practical notes.

Do not diagnose an injury or medical condition.
"""

        result = await self._call(
            [
                {
                    "role": "system",
                    "content": (
                        "You are the CoachRing AI coach. "
                        "Follow the closed-knowledge "
                        "rule exactly."
                    ),
                },
                {
                    "role": "user",
                    "content": prompt,
                },
            ],
            max_tokens=6000,
            response_model=TrainingPlan,
        )

        assert isinstance(
            result,
            TrainingPlan,
        )

        return result

    # ==================================================
    # ADAPTIVE ANALYSIS
    # ==================================================

    async def adaptive_analysis(
        self,
        profile: UserProfile,
        workouts: list[WorkoutEntry],
        rag_context: str,
    ) -> AdaptiveReport:

        recent = workouts[-15:]

        prompt = f"""
You are the CoachRing AI coach analysing a user's actual
training history.

Use ONLY:

1. supplied sport-science evidence
2. supplied profile
3. supplied workout history

SPORT SCIENCE KNOWLEDGE
=======================

{rag_context}

CLIENT PROFILE
==============

{json.dumps(
    profile.model_dump(),
    indent=2,
    default=str,
)}

RECENT WORKOUT HISTORY
======================

{json.dumps(
    [
        item.model_dump()
        for item in recent
    ],
    indent=2,
    default=str,
)}

Analyse:
- training consistency
- volume trends
- strength progression
- plateaus or regressions
- what appears to be working

Then provide evidence-grounded adaptive
recommendations and 3 to 5 measurable targets
for the next training week.

Do not invent performance data.
Do not diagnose injuries.
"""

        result = await self._call(
            [
                {
                    "role": "user",
                    "content": prompt,
                }
            ],
            max_tokens=2500,
            response_model=AdaptiveReport,
        )

        assert isinstance(
            result,
            AdaptiveReport,
        )

        return result

    # ==================================================
    # AI COACH CHAT
    # ==================================================

    async def chat(
        self,
        request: ChatRequest,
        rag_context: str,
    ) -> str:

        stats = calculate_stats(
            request.workouts,
            request.client_today,
        )

        overload = overload_analysis(
            request.workouts,
        )

        context = f"""
You are the CoachRing AI coach, a friendly and practical
evidence-grounded fitness coach.

IMPORTANT: CLOSED-KNOWLEDGE ENVIRONMENT.

You may use ONLY:

1. SPORT SCIENCE KNOWLEDGE
2. CLIENT PROFILE
3. CURRENT TRAINING PLAN
4. WORKOUT HISTORY
5. DASHBOARD ANALYTICS
6. PROGRESSIVE OVERLOAD ANALYSIS

For fitness, nutrition, recovery and training
questions, never introduce outside facts.

If the answer cannot be supported by the provided
information, say:

"I don't have that information in my available
knowledge."

Do not diagnose medical conditions.

SPORT SCIENCE KNOWLEDGE
=======================

{rag_context}

CLIENT PROFILE
==============

{json.dumps(
    request.profile.model_dump(),
    indent=2,
    default=str,
)}

CURRENT TRAINING PLAN
=====================

{json.dumps(
    (
        request.plan.model_dump()
        if request.plan
        else None
    ),
    indent=2,
    default=str,
)}

DASHBOARD ANALYTICS
===================

{json.dumps(
    stats.model_dump(),
    indent=2,
    default=str,
)}

PROGRESSIVE OVERLOAD ANALYSIS
=============================

{json.dumps(
    [
        item.model_dump()
        for item in overload
    ],
    indent=2,
    default=str,
)}

RECENT WORKOUT HISTORY
======================

{json.dumps(
    [
        item.model_dump()
        for item in request.workouts[-15:]
    ],
    indent=2,
    default=str,
)}

Use dashboard information only when relevant to
progress, consistency, performance, volume,
records or training trends.

Keep normal answers below roughly 200 words
unless the user explicitly requests detail.
"""

        history = [
            item.model_dump()
            for item in request.history[-10:]
        ]

        result = await self._call(
            [
                {
                    "role": "system",
                    "content": context,
                },
                *history,
                {
                    "role": "user",
                    "content": request.message,
                },
            ],
            max_tokens=1500,
        )

        assert isinstance(
            result,
            str,
        )

        return result
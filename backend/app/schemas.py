from datetime import date
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, model_validator


class StrictModel(BaseModel):
    model_config = ConfigDict(extra="forbid")


class UserProfile(StrictModel):
    name: str = Field(default="Client", max_length=100)

    age: int = Field(ge=10, le=90)
    gender: str

    weight: float = Field(gt=0, le=500)
    height: float = Field(gt=0, le=300)
    bmi: float | None = None

    level: Literal[
        "Beginner",
        "Intermediate",
        "Advanced",
        "Athlete",
    ] = "Beginner"

    days: int = Field(default=4, ge=2, le=6)

    goals: list[str] = Field(default_factory=list)
    target: str = ""

    equipment: list[str] = Field(default_factory=list)
    diet: list[str] = Field(default_factory=list)

    injuries: str = ""

    @model_validator(mode="after")
    def calculate_bmi(self):
        if self.bmi is None:
            height_m = self.height / 100
            self.bmi = round(
                self.weight / (height_m * height_m),
                1,
            )

        return self


class WorkoutEntry(StrictModel):
    id: int | None = None
    date: date

    exercise: str
    category: Literal[
        "Strength",
        "Cardio",
        "Flexibility",
        "Recovery",
    ]

    sets: int = Field(default=0, ge=0)
    reps: int = Field(default=0, ge=0)
    weight: float = Field(default=0, ge=0)
    volume: float = Field(default=0, ge=0)

    duration: int = Field(default=0, ge=0)
    distance: float = Field(default=0, ge=0)

    notes: str = ""


class ChatMessage(StrictModel):
    role: Literal["user", "assistant"]
    content: str


class RagSource(StrictModel):
    source: str
    chunk_id: str
    score: float
    text: str


class WorkoutExercise(StrictModel):
    exercise: str
    sets: str
    reps: str
    rest: str
    coaching_cue: str


class WorkoutDay(StrictModel):
    day: str
    focus: str
    exercises: list[WorkoutExercise]


class Milestone(StrictModel):
    week: int
    target: str


class TrainingPlan(StrictModel):
    weekly_workout_plan: list[WorkoutDay]

    progressive_overload_strategy: list[str]

    nutrition_guide: str
    recovery_protocol: str

    milestones: list[Milestone]
    coach_notes: list[str]


class AdaptiveReport(StrictModel):
    progress_analysis: str
    adaptive_recommendations: list[str]
    next_week_targets: list[str]


class PlanRequest(StrictModel):
    profile: UserProfile


class PlanResponse(StrictModel):
    plan: TrainingPlan
    sources: list[RagSource]


class AdaptiveRequest(StrictModel):
    profile: UserProfile
    workouts: list[WorkoutEntry]
    client_today: date = Field(default_factory=date.today)


class AdaptiveResponse(StrictModel):
    report: AdaptiveReport
    sources: list[RagSource]


class ChatRequest(StrictModel):
    message: str = Field(min_length=1, max_length=4000)

    history: list[ChatMessage] = Field(
        default_factory=list,
    )

    profile: UserProfile

    plan: TrainingPlan | None = None

    workouts: list[WorkoutEntry] = Field(
        default_factory=list,
    )

    client_today: date = Field(default_factory=date.today)


class ChatResponse(StrictModel):
    reply: str
    sources: list[RagSource]


class RagRequest(StrictModel):
    query: str = Field(min_length=1)
    k: int = Field(default=5, ge=1, le=20)


class StatsResponse(StrictModel):
    sessions: int
    volume: float
    average_volume: float
    streak: int
    weekly_sessions: int

    top_exercise: str | None

    categories: dict[str, int]
    personal_records: dict[str, float]


class OverloadResult(StrictModel):
    exercise: str

    status: Literal[
        "progressing",
        "plateau",
        "regressing",
    ]

    previous_volume: float
    current_volume: float
    difference: float
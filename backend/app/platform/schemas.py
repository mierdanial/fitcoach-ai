"""Request and response models for the platform API."""

from datetime import datetime
from typing import Literal

import re

from pydantic import BaseModel, ConfigDict, Field, field_validator

AccountType = Literal["personal_trainer", "gym_owner", "gym_staff", "client"]
WorkspaceType = Literal["solo", "gym"]
InviteRole = Literal["manager", "trainer", "client"]
HomeKind = Literal[
    "onboarding",
    "create_workspace",
    "awaiting_invite",
    "gym_admin",
    "solo_trainer",
    "gym_trainer",
    "client",
]


class Strict(BaseModel):
    model_config = ConfigDict(extra="forbid")


_EMAIL = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


def normalise_email(value: str) -> str:
    value = value.strip().lower()
    if len(value) > 320 or not _EMAIL.match(value):
        raise ValueError("must be a valid email address")
    return value


def _clean_name(value: str) -> str:
    value = " ".join(value.split())
    if not value:
        raise ValueError("must not be empty")
    return value


# ---------------------------------------------------------------- requests


class AccountTypeUpdate(Strict):
    account_type: AccountType
    display_name: str | None = Field(default=None, max_length=120)

    @field_validator("display_name")
    @classmethod
    def _name(cls, value: str | None) -> str | None:
        return None if value is None else _clean_name(value)


class ProfileUpdate(Strict):
    display_name: str = Field(min_length=1, max_length=120)

    _clean = field_validator("display_name")(classmethod(lambda cls, v: _clean_name(v)))


class WorkspaceCreate(Strict):
    type: WorkspaceType
    name: str = Field(min_length=2, max_length=120)

    _clean = field_validator("name")(classmethod(lambda cls, v: _clean_name(v)))


class WorkspaceUpdate(Strict):
    name: str | None = Field(default=None, min_length=2, max_length=120)
    # IANA time zone, e.g. Asia/Kuala_Lumpur. Working hours are kept as local
    # wall-clock times, so they stay the same after a change.
    timezone: str | None = Field(default=None, max_length=64)

    @field_validator("name")
    @classmethod
    def _name(cls, value: str | None) -> str | None:
        return None if value is None else _clean_name(value)

    @field_validator("timezone")
    @classmethod
    def _tz(cls, value: str | None) -> str | None:
        if value is None:
            return None
        from zoneinfo import available_timezones
        if value not in available_timezones():
            raise ValueError("must be a time zone such as Asia/Kuala_Lumpur")
        return value

    def model_post_init(self, _context) -> None:
        if self.name is None and self.timezone is None:
            raise ValueError("give a name or a time zone to change")


class InvitationCreate(Strict):
    email: str
    role: InviteRole
    # Client invitations: which trainer the client is assigned to on accept.
    # Trainers inviting their own clients may omit it.
    trainer_member_id: str | None = None

    _email = field_validator("email")(classmethod(lambda cls, v: normalise_email(v)))


class ConnectionRequestCreate(Strict):
    trainer_code: str = Field(min_length=4, max_length=20)
    message: str = Field(default="", max_length=500)

    @field_validator("trainer_code")
    @classmethod
    def _code(cls, value: str) -> str:
        cleaned = "".join(ch for ch in value.upper() if ch.isalnum())
        if len(cleaned) != 8:
            raise ValueError("must be the 8-character code from your trainer")
        return cleaned

    _msg = field_validator("message")(classmethod(lambda cls, v: v.strip()))


class AssignmentUpdate(Strict):
    # None unassigns the client.
    trainer_member_id: str | None


# --------------------------------------------------------------- responses


class UserOut(BaseModel):
    id: str
    email: str
    display_name: str
    account_type: AccountType | None
    is_platform_admin: bool = False


class MembershipOut(BaseModel):
    member_id: str
    workspace_id: str
    workspace_name: str
    workspace_type: WorkspaceType
    role: str
    trainer_code: str | None = None


class HomeOut(BaseModel):
    kind: HomeKind
    workspace_id: str | None = None


class MeOut(BaseModel):
    user: UserOut
    memberships: list[MembershipOut]
    pending_invitations: int
    home: HomeOut


class WorkspaceOut(BaseModel):
    id: str
    type: WorkspaceType
    name: str
    timezone: str
    status: str
    my_roles: list[str]
    allow_any_trainer_booking: bool = False
    admins_see_private_notes: bool = False


class MemberOut(BaseModel):
    member_id: str
    user_id: str
    display_name: str
    email: str
    role: str
    trainer_code: str | None = None
    joined_at: datetime


class InvitationOut(BaseModel):
    id: str
    workspace_id: str
    workspace_name: str
    workspace_type: WorkspaceType
    email: str
    role: str
    trainer_member_id: str | None
    trainer_name: str | None
    invited_by_name: str
    status: str
    expires_at: datetime
    created_at: datetime


class ConnectionRequestOut(BaseModel):
    id: str
    workspace_id: str
    workspace_name: str
    trainer_member_id: str
    trainer_name: str
    client_user_id: str
    client_name: str
    client_email: str
    message: str
    status: str
    created_at: datetime
    decided_at: datetime | None


class ClientOut(BaseModel):
    member_id: str
    user_id: str
    display_name: str
    email: str
    trainer_member_id: str | None
    trainer_name: str | None
    joined_at: datetime


class CoachingOut(BaseModel):
    workspace_id: str
    workspace_name: str
    workspace_type: WorkspaceType
    client_member_id: str
    trainer_member_id: str | None
    trainer_name: str | None
    trainer_email: str | None
    since: datetime


# ------------------------------------------------- Task 4: dashboards


class TrainerLoadOut(BaseModel):
    member_id: str
    name: str
    clients: int
    pending_requests: int


class ActivityOut(BaseModel):
    text: str
    at: datetime


class RecentClientOut(BaseModel):
    member_id: str
    name: str
    since: datetime


class DashboardOut(BaseModel):
    view: Literal["business", "trainer"]
    workspace_name: str
    workspace_type: WorkspaceType
    # Business view (gym owners and managers)
    trainers: int | None = None
    managers: int | None = None
    clients: int
    unassigned_clients: int | None = None
    pending_requests: int
    pending_invitations: int
    new_clients_30d: int
    trainer_load: list[TrainerLoadOut] = []
    activity: list[ActivityOut] = []
    # Trainer view (independent and gym trainers)
    trainer_code: str | None = None
    recent_clients: list[RecentClientOut] = []
    # Scheduling: confirmed sessions in the next 7 days, and requests to answer
    upcoming_sessions_7d: int = 0
    pending_bookings: int = 0
    conflicts: int = 0
    # Training: completed in the last 30 days, drafts, past appointments with no record
    sessions_completed_30d: int = 0
    draft_sessions: int = 0
    sessions_to_record: int = 0


# ------------------------------------------------------------ scheduling

from datetime import date as _date  # noqa: E402


def _hhmm(value: str) -> int:
    """'09:30' -> 570 minutes after midnight. '24:00' is allowed as an end."""
    try:
        hours, minutes = value.split(":")
        total = int(hours) * 60 + int(minutes)
    except (ValueError, AttributeError):
        raise ValueError("use HH:MM, e.g. 09:00")
    if not (0 <= int(minutes) < 60) or not (0 <= total <= 1440):
        raise ValueError("use HH:MM between 00:00 and 24:00")
    return total


def minutes_to_hhmm(total: int) -> str:
    return f"{total // 60:02d}:{total % 60:02d}"


class WeeklyWindow(Strict):
    weekday: int = Field(ge=0, le=6)  # Monday = 0
    start: str
    end: str

    @property
    def start_minute(self) -> int:
        return _hhmm(self.start)

    @property
    def end_minute(self) -> int:
        return _hhmm(self.end)

    @field_validator("start", "end")
    @classmethod
    def _valid(cls, value: str) -> str:
        _hhmm(value)
        return value

    def model_post_init(self, _context) -> None:
        if self.start_minute >= self.end_minute:
            raise ValueError("end must be after start")


class AvailabilityUpdate(Strict):
    slot_minutes: int = Field(ge=5, le=240)
    durations: list[int] = Field(min_length=1, max_length=6)
    min_notice_minutes: int = Field(ge=0, le=20160)
    max_days_ahead: int = Field(ge=1, le=365)
    buffer_minutes: int = Field(default=0, ge=0, le=120)
    weekly: list[WeeklyWindow] = Field(max_length=50)

    @field_validator("durations")
    @classmethod
    def _durations(cls, values: list[int]) -> list[int]:
        for value in values:
            if not (15 <= value <= 240) or value % 5:
                raise ValueError("session lengths are 15 to 240 minutes, in steps of 5")
        return values

    def model_post_init(self, _context) -> None:
        by_day: dict[int, list[WeeklyWindow]] = {}
        for window in self.weekly:
            by_day.setdefault(window.weekday, []).append(window)
        for windows in by_day.values():
            windows.sort(key=lambda w: w.start_minute)
            for earlier, later in zip(windows, windows[1:]):
                if later.start_minute < earlier.end_minute:
                    raise ValueError("working hours on the same day must not overlap")


class BlockCreate(Strict):
    start_date: _date
    end_date: _date | None = None
    # Optional part-day block on a single date.
    start_time: str | None = None
    end_time: str | None = None
    reason: str = Field(default="", max_length=200)

    def model_post_init(self, _context) -> None:
        end = self.end_date or self.start_date
        if end < self.start_date:
            raise ValueError("end date must not be before start date")
        if (end - self.start_date).days > 366:
            raise ValueError("block at most one year at a time")
        if (self.start_time is None) != (self.end_time is None):
            raise ValueError("give both start and end times, or neither")
        if self.start_time is not None:
            if end != self.start_date:
                raise ValueError("part-day blocks cover a single date")
            if _hhmm(self.start_time) >= _hhmm(self.end_time):
                raise ValueError("end time must be after start time")


class BlockOut(BaseModel):
    id: str
    starts_at: datetime
    ends_at: datetime
    local_start: datetime
    local_end: datetime
    reason: str


class AvailabilityOut(BaseModel):
    trainer_member_id: str
    trainer_name: str
    timezone: str
    slot_minutes: int
    durations: list[int]
    min_notice_minutes: int
    max_days_ahead: int
    buffer_minutes: int = 0
    weekly: list[dict]
    blocks: list[BlockOut]
    affected_bookings: int = 0


class SlotOut(BaseModel):
    starts_at: datetime
    ends_at: datetime
    local_start: datetime
    local_end: datetime


class BookableTrainerOut(BaseModel):
    member_id: str
    name: str
    durations: list[int]
    timezone: str


class AppointmentCreate(Strict):
    trainer_member_id: str
    # Set when a trainer or gym staff books on a client's behalf.
    client_member_id: str | None = None
    starts_at: datetime
    duration_minutes: int
    note: str = Field(default="", max_length=500)


class RescheduleBody(Strict):
    starts_at: datetime
    duration_minutes: int
    reason: str = Field(default="", max_length=500)


class ReasonBody(Strict):
    reason: str = Field(default="", max_length=500)


class RespondBody(Strict):
    accept: bool
    note: str = Field(default="", max_length=500)


class NotesBody(Strict):
    notes: str = Field(max_length=2000)


class BookingSettingUpdate(Strict):
    allow_any_trainer_booking: bool


class AppointmentEventOut(BaseModel):
    action: str
    from_status: str | None
    to_status: str
    note: str
    actor_name: str
    at: datetime


class AppointmentOut(BaseModel):
    id: str
    workspace_id: str
    workspace_name: str
    timezone: str
    trainer_member_id: str
    trainer_name: str
    trainer_email: str
    client_member_id: str
    client_name: str
    # Staff only (None for clients).
    client_email: str | None = None
    starts_at: datetime
    ends_at: datetime
    local_start: datetime
    local_end: datetime
    duration_minutes: int
    status: str
    client_note: str
    # Private to the trainer and gym staff; None for clients.
    trainer_notes: str | None
    change_request: str | None
    requested_local_start: datetime | None
    requested_local_end: datetime | None
    change_reason: str
    rescheduled_from_id: str | None
    can_manage: bool
    created_at: datetime
    updated_at: datetime
    # Staff only: why an upcoming booking no longer fits (outside_hours,
    # blocked, overlap), e.g. after the trainer changed their hours.
    conflict: str | None = None
    # The training record for this appointment, if one was made, and the
    # client's attendance as recorded there (e.g. no_show).
    training_session_id: str | None = None
    attendance: str | None = None
    history: list[AppointmentEventOut] = []


class NotificationOut(BaseModel):
    id: str
    kind: str
    title: str
    body: str
    workspace_id: str | None
    appointment_id: str | None
    read: bool
    created_at: datetime


class UnreadCountOut(BaseModel):
    count: int


class TrainerAvailabilityRow(BaseModel):
    trainer_member_id: str
    name: str
    weekly: list[dict]
    durations: list[int]
    buffer_minutes: int
    upcoming_blocks: list[BlockOut]
    sessions_next_7d: int
    open_requests: int
    conflicts: int


# ------------------------------------------------------ training sessions

ExerciseCategory = Literal["chest", "back", "shoulders", "arms", "legs", "core", "cardio",
                           "full_body"]
ExerciseMeasure = Literal["weight_reps", "reps", "duration", "duration_distance"]
SessionType = Literal["personal_training", "assessment", "online", "group", "other"]


class ExerciseIn(Strict):
    name: str = Field(min_length=2, max_length=120)
    category: ExerciseCategory
    measure: ExerciseMeasure = "weight_reps"
    muscle_group: str = Field(default="", max_length=80)
    equipment: str = Field(default="", max_length=80)
    description: str = Field(default="", max_length=1000)
    instructions: str = Field(default="", max_length=2000)

    _clean = field_validator("name")(classmethod(lambda cls, v: _clean_name(v)))


class ExerciseOut(BaseModel):
    id: str
    name: str
    category: str
    measure: str
    muscle_group: str
    equipment: str
    description: str
    instructions: str
    custom: bool


class SetIn(Strict):
    reps: int | None = Field(default=None, ge=0, le=1000)
    weight_kg: float | None = Field(default=None, ge=0, le=1000)
    duration_seconds: int | None = Field(default=None, ge=0, le=86400)
    distance_m: float | None = Field(default=None, ge=0, le=1_000_000)


class SessionExerciseIn(Strict):
    exercise_id: str
    rest_seconds: int | None = Field(default=None, ge=0, le=3600)
    notes: str = Field(default="", max_length=1000)
    sets: list[SetIn] = Field(min_length=1, max_length=30)


class SessionCreate(Strict):
    appointment_id: str | None = None
    client_member_id: str | None = None
    starts_at: datetime | None = None
    duration_minutes: int | None = None
    session_type: SessionType = "personal_training"

    def model_post_init(self, _context) -> None:
        if (self.appointment_id is None) == (self.client_member_id is None):
            raise ValueError("give either an appointment or a client")


class SessionUpdate(Strict):
    starts_at: datetime | None = None
    duration_minutes: int | None = None
    session_type: SessionType | None = None
    notes: str | None = Field(default=None, max_length=4000)
    trainer_feedback: str | None = Field(default=None, max_length=4000)
    private_notes: str | None = Field(default=None, max_length=4000)
    # Full list in order: replaces the session's exercises (add, edit,
    # remove and reorder in one atomic save).
    exercises: list[SessionExerciseIn] | None = Field(default=None, max_length=40)


class CompleteBody(Strict):
    attendance: Literal["attended", "late"] = "attended"


class TrainingSettingUpdate(Strict):
    admins_see_private_notes: bool


class SetOut(BaseModel):
    set_number: int
    reps: int | None
    weight_kg: float | None
    duration_seconds: int | None
    distance_m: float | None


class SessionExerciseOut(BaseModel):
    exercise_id: str
    exercise_name: str
    measure: str
    position: int
    rest_seconds: int | None
    notes: str
    sets: list[SetOut]


class SessionOut(BaseModel):
    id: str
    workspace_id: str
    workspace_name: str
    timezone: str
    trainer_member_id: str
    trainer_name: str
    client_member_id: str
    client_name: str
    appointment_id: str | None
    starts_at: datetime
    ends_at: datetime
    local_start: datetime
    local_end: datetime
    duration_minutes: int
    session_type: str
    status: str
    attendance: str
    notes: str
    trainer_feedback: str
    # None when the viewer may not read private notes.
    private_notes: str | None
    shared_with_client: bool
    can_edit: bool
    exercise_count: int
    set_count: int
    total_volume_kg: float
    exercises: list[SessionExerciseOut] = []
    completed_at: datetime | None
    created_at: datetime
    updated_at: datetime


class ConsistencyOut(BaseModel):
    total_completed: int
    this_month: int
    weekly_counts: list[int]
    week_streak: int
    last_session_at: datetime | None


class MyTrainingOut(BaseModel):
    consistency: ConsistencyOut
    sessions: list[SessionOut]


class TrainingSummaryOut(BaseModel):
    total: int
    completed: int
    drafts: int
    missed: int
    cancelled: int
    attended: int
    late: int
    no_show: int
    attendance_rate: float | None
    by_trainer: list[dict]
    by_client: list[dict]
    recent: list[SessionOut]
    to_record: list[dict] = []


# ------------------------------------------------------ client progression

GoalCategory = Literal["body_weight", "body_fat", "waist", "strength", "sessions", "general"]
GoalStatus = Literal["not_started", "in_progress", "completed", "paused", "cancelled"]
PhotoView = Literal["front", "side", "back", "custom"]


class MeasurementIn(Strict):
    measured_on: _date
    weight_kg: float | None = Field(default=None, ge=20, le=400)
    body_fat_pct: float | None = Field(default=None, ge=2, le=75)
    waist_cm: float | None = Field(default=None, ge=10, le=300)
    chest_cm: float | None = Field(default=None, ge=10, le=300)
    arm_left_cm: float | None = Field(default=None, ge=10, le=300)
    arm_right_cm: float | None = Field(default=None, ge=10, le=300)
    thigh_left_cm: float | None = Field(default=None, ge=10, le=300)
    thigh_right_cm: float | None = Field(default=None, ge=10, le=300)
    hip_cm: float | None = Field(default=None, ge=10, le=300)
    notes: str = Field(default="", max_length=1000)

    def model_post_init(self, _context) -> None:
        fields = ("weight_kg", "body_fat_pct", "waist_cm", "chest_cm", "arm_left_cm",
                  "arm_right_cm", "thigh_left_cm", "thigh_right_cm", "hip_cm")
        if all(getattr(self, f) is None for f in fields):
            raise ValueError("record at least one measurement")


class MeasurementOut(BaseModel):
    id: str
    measured_on: _date
    weight_kg: float | None
    body_fat_pct: float | None
    waist_cm: float | None
    chest_cm: float | None
    arm_left_cm: float | None
    arm_right_cm: float | None
    thigh_left_cm: float | None
    thigh_right_cm: float | None
    hip_cm: float | None
    notes: str
    recorded_by_role: str
    recorded_by_name: str
    can_edit: bool
    created_at: datetime


class GoalIn(Strict):
    category: GoalCategory
    title: str = Field(min_length=2, max_length=120)
    description: str = Field(default="", max_length=2000)
    exercise_id: str | None = None
    unit: str = Field(default="", max_length=16)
    start_value: float | None = Field(default=None, ge=0, le=100000)
    target_value: float | None = Field(default=None, ge=0, le=100000)
    manual_value: float | None = Field(default=None, ge=0, le=100000)
    start_date: _date | None = None
    target_date: _date | None = None
    status: GoalStatus = "in_progress"

    _clean = field_validator("title")(classmethod(lambda cls, v: _clean_name(v)))


class GoalPatch(Strict):
    title: str | None = Field(default=None, min_length=2, max_length=120)
    description: str | None = Field(default=None, max_length=2000)
    target_value: float | None = Field(default=None, ge=0, le=100000)
    manual_value: float | None = Field(default=None, ge=0, le=100000)
    target_date: _date | None = None
    status: GoalStatus | None = None
    note: str = Field(default="", max_length=2000)


class GoalNoteIn(Strict):
    note: str = Field(min_length=1, max_length=2000)


class GoalUpdateOut(BaseModel):
    note: str
    value: float | None
    from_status: str | None
    to_status: str | None
    author_name: str
    at: datetime


class GoalOut(BaseModel):
    id: str
    category: str
    title: str
    description: str
    exercise_id: str | None
    exercise_name: str | None
    unit: str
    start_value: float | None
    target_value: float | None
    current_value: float | None
    progress_pct: float | None
    start_date: _date
    target_date: _date | None
    status: str
    completed_at: datetime | None
    updates: list[GoalUpdateOut] = []


class ProgressNoteIn(Strict):
    body: str = Field(min_length=1, max_length=4000)
    visible_to_client: bool = True


class ProgressNoteOut(BaseModel):
    id: str
    body: str
    visible_to_client: bool
    author_name: str
    created_at: datetime


class ConsentIn(Strict):
    granted: bool
    # When withdrawing: also erase every existing progress photo.
    delete_photos: bool = False


class PhotoIn(Strict):
    view: PhotoView
    custom_label: str = Field(default="", max_length=60)
    taken_on: _date
    notes: str = Field(default="", max_length=1000)
    # JPEG or PNG, base64-encoded, up to 8 MB decoded.
    image_base64: str = Field(min_length=8, max_length=11_500_000)


class PhotoOut(BaseModel):
    id: str
    view: str
    custom_label: str
    taken_on: _date
    notes: str
    uploaded_by_role: str
    can_delete: bool
    content_type: str
    byte_size: int
    created_at: datetime


# ================================================== Phase 5: billing

Interval = Literal["month", "year"]


class TrialIn(Strict):
    plan_code: str = Field(min_length=3, max_length=40)
    interval: Interval = "month"


class CheckoutIn(Strict):
    plan_code: str = Field(min_length=3, max_length=40)
    interval: Interval = "month"


class CancelIn(Strict):
    reason: str = Field(default="", max_length=300)


class BillingAccessIn(Strict):
    managers_see_billing: bool


class SandboxOutcomeIn(Strict):
    outcome: Literal["succeed", "succeed_then_decline", "fail", "pending"]


class PlanIn(Strict):
    code: str = Field(min_length=3, max_length=40)
    segment: Literal["trainer", "gym"]
    name: str = Field(min_length=2, max_length=60)
    description: str = Field(default="", max_length=2000)
    monthly_price_cents: int = Field(ge=0, le=10_000_000)
    annual_price_cents: int = Field(ge=0, le=100_000_000)
    is_active: bool = True
    sort_order: int = Field(default=0, ge=0, le=1000)
    features: list[str] = Field(default_factory=list, max_length=40)
    limits: dict[str, int | None] = Field(default_factory=dict)


class PlanPatch(Strict):
    name: str | None = Field(default=None, min_length=2, max_length=60)
    description: str | None = Field(default=None, max_length=2000)
    monthly_price_cents: int | None = Field(default=None, ge=0, le=10_000_000)
    annual_price_cents: int | None = Field(default=None, ge=0, le=100_000_000)
    is_active: bool | None = None
    sort_order: int | None = Field(default=None, ge=0, le=1000)
    features: list[str] | None = Field(default=None, max_length=40)
    limits: dict[str, int | None] | None = None


class SuspendIn(Strict):
    reason: str = Field(min_length=3, max_length=300)


class RefundIn(Strict):
    amount_cents: int | None = Field(default=None, gt=0)

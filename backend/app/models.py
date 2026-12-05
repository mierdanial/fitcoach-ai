"""ORM models for accounts, workspaces and trainer-client relationships.

Portable across PostgreSQL (production) and SQLite (local development/tests):
UUIDs are stored as 36-char strings and enums as checked strings.
"""

import uuid
from datetime import date, datetime, timezone

from sqlalchemy import (
    JSON,
    Boolean,
    CheckConstraint,
    Date,
    DateTime,
    Float,
    ForeignKey,
    Index,
    Integer,
    String,
    Text,
    UniqueConstraint,
    text,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from .db import Base

ACCOUNT_TYPES = ("personal_trainer", "gym_owner", "gym_staff", "client")
WORKSPACE_TYPES = ("solo", "gym")
MEMBER_ROLES = ("owner", "manager", "trainer", "client")
MEMBER_STATUSES = ("active", "removed")
INVITE_ROLES = ("manager", "trainer", "client")
INVITE_STATUSES = ("pending", "accepted", "declined", "revoked")
REQUEST_STATUSES = ("pending", "approved", "declined", "cancelled")
APPOINTMENT_STATUSES = ("pending", "confirmed", "completed", "cancelled", "rejected", "rescheduled")
# Statuses that hold the trainer's time and block other bookings.
ACTIVE_APPOINTMENT_STATUSES = ("pending", "confirmed")
CHANGE_REQUESTS = ("cancel", "reschedule")


def new_id() -> str:
    return str(uuid.uuid4())


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _in(column: str, values: tuple[str, ...]) -> str:
    quoted = ", ".join(f"'{value}'" for value in values)
    return f"{column} IN ({quoted})"


class User(Base):
    __tablename__ = "users"
    __table_args__ = (
        CheckConstraint(
            f"account_type IS NULL OR {_in('account_type', ACCOUNT_TYPES)}",
            name="ck_users_account_type",
        ),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    firebase_uid: Mapped[str] = mapped_column(String(128), unique=True)
    email: Mapped[str] = mapped_column(String(320), index=True)
    display_name: Mapped[str] = mapped_column(String(120), default="")
    account_type: Mapped[str | None] = mapped_column(String(32), nullable=True)
    is_platform_admin: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow
    )


class Workspace(Base):
    __tablename__ = "workspaces"
    __table_args__ = (
        CheckConstraint(_in("type", WORKSPACE_TYPES), name="ck_workspaces_type"),
        CheckConstraint(
            _in("status", ("active", "read_only", "suspended")),
            name="ck_workspaces_status",
        ),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    type: Mapped[str] = mapped_column(String(16))
    name: Mapped[str] = mapped_column(String(120))
    timezone: Mapped[str] = mapped_column(String(64), default="Asia/Kuala_Lumpur")
    status: Mapped[str] = mapped_column(String(16), default="active")
    # Gym setting: clients may book any trainer, not only their assigned one.
    allow_any_trainer_booking: Mapped[bool] = mapped_column(Boolean, default=False)
    # Gym setting: owners and managers may read trainers' private session notes.
    admins_see_private_notes: Mapped[bool] = mapped_column(Boolean, default=False)
    created_by_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)

    members: Mapped[list["WorkspaceMember"]] = relationship(back_populates="workspace")


class WorkspaceMember(Base):
    __tablename__ = "workspace_members"
    __table_args__ = (
        UniqueConstraint("workspace_id", "user_id", "role", name="uq_member_role"),
        CheckConstraint(_in("role", MEMBER_ROLES), name="ck_members_role"),
        CheckConstraint(_in("status", MEMBER_STATUSES), name="ck_members_status"),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    workspace_id: Mapped[str] = mapped_column(ForeignKey("workspaces.id"), index=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    role: Mapped[str] = mapped_column(String(16))
    status: Mapped[str] = mapped_column(String(16), default="active")
    # Code a client enters to request this trainer; trainers only.
    trainer_code: Mapped[str | None] = mapped_column(String(16), unique=True, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    removed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)

    workspace: Mapped[Workspace] = relationship(back_populates="members")
    user: Mapped[User] = relationship()


class Invitation(Base):
    __tablename__ = "invitations"
    __table_args__ = (
        CheckConstraint(_in("role", INVITE_ROLES), name="ck_invitations_role"),
        CheckConstraint(_in("status", INVITE_STATUSES), name="ck_invitations_status"),
        Index("ix_invitations_email_status", "email", "status"),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    workspace_id: Mapped[str] = mapped_column(ForeignKey("workspaces.id"), index=True)
    email: Mapped[str] = mapped_column(String(320))
    role: Mapped[str] = mapped_column(String(16))
    # For client invitations: the trainer the client will be assigned to.
    trainer_member_id: Mapped[str | None] = mapped_column(
        ForeignKey("workspace_members.id"), nullable=True
    )
    invited_by_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    status: Mapped[str] = mapped_column(String(16), default="pending")
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    responded_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)

    workspace: Mapped[Workspace] = relationship()


class ConnectionRequest(Base):
    __tablename__ = "connection_requests"
    __table_args__ = (
        CheckConstraint(_in("status", REQUEST_STATUSES), name="ck_requests_status"),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    workspace_id: Mapped[str] = mapped_column(ForeignKey("workspaces.id"), index=True)
    trainer_member_id: Mapped[str] = mapped_column(ForeignKey("workspace_members.id"), index=True)
    client_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    message: Mapped[str] = mapped_column(Text, default="")
    status: Mapped[str] = mapped_column(String(16), default="pending")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    decided_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    decided_by_user_id: Mapped[str | None] = mapped_column(ForeignKey("users.id"), nullable=True)

    workspace: Mapped[Workspace] = relationship()
    trainer: Mapped[WorkspaceMember] = relationship()
    client: Mapped[User] = relationship(foreign_keys=[client_user_id])


class TrainerClientAssignment(Base):
    __tablename__ = "trainer_client_assignments"
    __table_args__ = (
        # One active trainer per client per workspace.
        Index(
            "uq_active_assignment",
            "client_member_id",
            unique=True,
            sqlite_where=text("ended_at IS NULL"),
            postgresql_where=text("ended_at IS NULL"),
        ),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    workspace_id: Mapped[str] = mapped_column(ForeignKey("workspaces.id"), index=True)
    trainer_member_id: Mapped[str] = mapped_column(ForeignKey("workspace_members.id"), index=True)
    client_member_id: Mapped[str] = mapped_column(ForeignKey("workspace_members.id"))
    assigned_by_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    started_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    ended_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)

    trainer: Mapped[WorkspaceMember] = relationship(foreign_keys=[trainer_member_id])
    client: Mapped[WorkspaceMember] = relationship(foreign_keys=[client_member_id])


class AuditLog(Base):
    __tablename__ = "audit_log"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    workspace_id: Mapped[str | None] = mapped_column(
        ForeignKey("workspaces.id"), nullable=True, index=True
    )
    actor_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    action: Mapped[str] = mapped_column(String(64))
    entity: Mapped[str] = mapped_column(String(64))
    entity_id: Mapped[str] = mapped_column(String(36))
    details: Mapped[dict] = mapped_column(JSON, default=dict)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


# ------------------------------------------------------------- scheduling


class TrainerSchedule(Base):
    """Booking settings per trainer. Also the row locked to serialise
    bookings for one trainer, so concurrent requests cannot double-book."""

    __tablename__ = "trainer_schedules"
    __table_args__ = (
        CheckConstraint("slot_minutes BETWEEN 5 AND 240", name="ck_schedule_slot"),
        CheckConstraint("min_notice_minutes BETWEEN 0 AND 20160", name="ck_schedule_notice"),
        CheckConstraint("max_days_ahead BETWEEN 1 AND 365", name="ck_schedule_window"),
        CheckConstraint("buffer_minutes BETWEEN 0 AND 120", name="ck_schedule_buffer"),
    )

    trainer_member_id: Mapped[str] = mapped_column(
        ForeignKey("workspace_members.id"), primary_key=True)
    workspace_id: Mapped[str] = mapped_column(ForeignKey("workspaces.id"), index=True)
    slot_minutes: Mapped[int] = mapped_column(Integer, default=30)
    durations: Mapped[list] = mapped_column(JSON, default=lambda: [60])
    min_notice_minutes: Mapped[int] = mapped_column(Integer, default=120)
    max_days_ahead: Mapped[int] = mapped_column(Integer, default=60)
    # Minimum gap kept free between this trainer's sessions.
    buffer_minutes: Mapped[int] = mapped_column(Integer, default=0)
    lock_version: Mapped[int] = mapped_column(Integer, default=0)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow)


class AvailabilityRule(Base):
    """Weekly working hours in the workspace's local time. Weekdays with no
    rule are rest days. Minutes are counted from local midnight."""

    __tablename__ = "availability_rules"
    __table_args__ = (
        CheckConstraint("weekday BETWEEN 0 AND 6", name="ck_rule_weekday"),
        CheckConstraint("start_minute >= 0 AND end_minute <= 1440 AND start_minute < end_minute",
                        name="ck_rule_range"),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    workspace_id: Mapped[str] = mapped_column(ForeignKey("workspaces.id"), index=True)
    trainer_member_id: Mapped[str] = mapped_column(
        ForeignKey("workspace_members.id"), index=True)
    weekday: Mapped[int] = mapped_column(Integer)  # Monday = 0
    start_minute: Mapped[int] = mapped_column(Integer)
    end_minute: Mapped[int] = mapped_column(Integer)


class AvailabilityBlock(Base):
    """Unavailable period (leave, holiday, personal time), stored in UTC."""

    __tablename__ = "availability_blocks"
    __table_args__ = (
        CheckConstraint("starts_at < ends_at", name="ck_block_range"),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    workspace_id: Mapped[str] = mapped_column(ForeignKey("workspaces.id"), index=True)
    trainer_member_id: Mapped[str] = mapped_column(
        ForeignKey("workspace_members.id"), index=True)
    starts_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    ends_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    reason: Mapped[str] = mapped_column(String(200), default="")
    created_by_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class Appointment(Base):
    __tablename__ = "appointments"
    __table_args__ = (
        CheckConstraint(_in("status", APPOINTMENT_STATUSES), name="ck_appointments_status"),
        CheckConstraint(
            f"change_request IS NULL OR {_in('change_request', CHANGE_REQUESTS)}",
            name="ck_appointments_change_request"),
        CheckConstraint("starts_at < ends_at", name="ck_appointments_range"),
        Index("ix_appointments_trainer_start", "trainer_member_id", "starts_at"),
        Index("ix_appointments_client_start", "client_member_id", "starts_at"),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    workspace_id: Mapped[str] = mapped_column(ForeignKey("workspaces.id"), index=True)
    trainer_member_id: Mapped[str] = mapped_column(ForeignKey("workspace_members.id"))
    client_member_id: Mapped[str] = mapped_column(ForeignKey("workspace_members.id"))
    starts_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    ends_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    status: Mapped[str] = mapped_column(String(16))
    created_by_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    client_note: Mapped[str] = mapped_column(Text, default="")
    # Visible to the trainer and gym staff only.
    trainer_notes: Mapped[str] = mapped_column(Text, default="")
    # A client's open request to cancel or move a confirmed appointment.
    change_request: Mapped[str | None] = mapped_column(String(16), nullable=True)
    requested_starts_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True)
    requested_ends_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True)
    change_reason: Mapped[str] = mapped_column(Text, default="")
    rescheduled_from_id: Mapped[str | None] = mapped_column(
        ForeignKey("appointments.id"), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow)

    workspace: Mapped[Workspace] = relationship()
    trainer: Mapped[WorkspaceMember] = relationship(foreign_keys=[trainer_member_id])
    client: Mapped[WorkspaceMember] = relationship(foreign_keys=[client_member_id])


class AppointmentEvent(Base):
    """Status history: every change to an appointment, who made it and why."""

    __tablename__ = "appointment_events"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    appointment_id: Mapped[str] = mapped_column(ForeignKey("appointments.id"), index=True)
    workspace_id: Mapped[str] = mapped_column(ForeignKey("workspaces.id"))
    actor_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    action: Mapped[str] = mapped_column(String(32))
    from_status: Mapped[str | None] = mapped_column(String(16), nullable=True)
    to_status: Mapped[str] = mapped_column(String(16))
    note: Mapped[str] = mapped_column(Text, default="")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


NOTIFICATION_KINDS = (
    "booking_requested", "booking_confirmed", "booking_declined", "booking_cancelled",
    "booking_withdrawn", "booking_rescheduled", "booking_booked", "cancel_requested",
    "reschedule_requested", "change_declined", "time_changed",
)


class Notification(Base):
    """In-app notification for one user. Email/WhatsApp/push can later be
    sent from the same records."""

    __tablename__ = "notifications"
    __table_args__ = (
        CheckConstraint(_in("kind", NOTIFICATION_KINDS), name="ck_notifications_kind"),
        Index("ix_notifications_user_read", "user_id", "read_at"),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    workspace_id: Mapped[str | None] = mapped_column(ForeignKey("workspaces.id"), nullable=True)
    appointment_id: Mapped[str | None] = mapped_column(ForeignKey("appointments.id"), nullable=True)
    kind: Mapped[str] = mapped_column(String(32))
    title: Mapped[str] = mapped_column(String(120))
    body: Mapped[str] = mapped_column(Text, default="")
    read_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


# ------------------------------------------------------- training sessions

EXERCISE_CATEGORIES = ("chest", "back", "shoulders", "arms", "legs", "core", "cardio",
                       "full_body")
# How an exercise is measured, which decides the set fields the app shows.
EXERCISE_MEASURES = ("weight_reps", "reps", "duration", "duration_distance")
SESSION_TYPES = ("personal_training", "assessment", "online", "group", "other")
SESSION_STATUSES = ("scheduled", "in_progress", "completed", "cancelled", "missed")
ATTENDANCE = ("unknown", "attended", "late", "no_show", "cancelled")


class Exercise(Base):
    """Exercise library. workspace_id NULL = the built-in library shared by
    everyone; otherwise a custom exercise owned by that workspace."""

    __tablename__ = "exercises"
    __table_args__ = (
        CheckConstraint(_in("category", EXERCISE_CATEGORIES), name="ck_exercises_category"),
        CheckConstraint(_in("measure", EXERCISE_MEASURES), name="ck_exercises_measure"),
        UniqueConstraint("workspace_id", "name_key", name="uq_exercise_name"),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    workspace_id: Mapped[str | None] = mapped_column(
        ForeignKey("workspaces.id"), nullable=True, index=True)
    name: Mapped[str] = mapped_column(String(120))
    name_key: Mapped[str] = mapped_column(String(120))  # lower-case, for uniqueness/search
    category: Mapped[str] = mapped_column(String(16))
    muscle_group: Mapped[str] = mapped_column(String(80), default="")
    equipment: Mapped[str] = mapped_column(String(80), default="")
    description: Mapped[str] = mapped_column(Text, default="")
    instructions: Mapped[str] = mapped_column(Text, default="")
    measure: Mapped[str] = mapped_column(String(20), default="weight_reps")
    created_by_user_id: Mapped[str | None] = mapped_column(ForeignKey("users.id"), nullable=True)
    archived: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow)


class TrainingSession(Base):
    """What actually happened in a training session, recorded by the trainer.
    Separate from the appointment (the booking) and from attendance."""

    __tablename__ = "training_sessions"
    __table_args__ = (
        CheckConstraint(_in("status", SESSION_STATUSES), name="ck_sessions_status"),
        CheckConstraint(_in("attendance", ATTENDANCE), name="ck_sessions_attendance"),
        CheckConstraint(_in("session_type", SESSION_TYPES), name="ck_sessions_type"),
        CheckConstraint("starts_at < ends_at", name="ck_sessions_range"),
        # Status and attendance must agree.
        CheckConstraint(
            "(status = 'completed' AND attendance IN ('attended', 'late')) OR "
            "(status = 'missed' AND attendance = 'no_show') OR "
            "(status = 'cancelled' AND attendance IN ('cancelled', 'unknown')) OR "
            "(status IN ('scheduled', 'in_progress') AND attendance = 'unknown')",
            name="ck_sessions_status_attendance"),
        # One training record per appointment.
        UniqueConstraint("appointment_id", name="uq_sessions_appointment"),
        Index("ix_sessions_client_start", "client_member_id", "starts_at"),
        Index("ix_sessions_trainer_start", "trainer_member_id", "starts_at"),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    workspace_id: Mapped[str] = mapped_column(ForeignKey("workspaces.id"), index=True)
    trainer_member_id: Mapped[str] = mapped_column(ForeignKey("workspace_members.id"))
    client_member_id: Mapped[str] = mapped_column(ForeignKey("workspace_members.id"))
    appointment_id: Mapped[str | None] = mapped_column(
        ForeignKey("appointments.id"), nullable=True)
    starts_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    ends_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    session_type: Mapped[str] = mapped_column(String(24), default="personal_training")
    status: Mapped[str] = mapped_column(String(16), default="in_progress")
    attendance: Mapped[str] = mapped_column(String(16), default="unknown")
    # Shared with the client once the session is completed or shared.
    notes: Mapped[str] = mapped_column(Text, default="")
    trainer_feedback: Mapped[str] = mapped_column(Text, default="")
    # Only the trainer (and gym admins if the gym allows it) can read these.
    private_notes: Mapped[str] = mapped_column(Text, default="")
    shared_with_client: Mapped[bool] = mapped_column(Boolean, default=False)
    created_by_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow)

    workspace: Mapped[Workspace] = relationship()
    trainer: Mapped[WorkspaceMember] = relationship(foreign_keys=[trainer_member_id])
    client: Mapped[WorkspaceMember] = relationship(foreign_keys=[client_member_id])
    exercises: Mapped[list["SessionExercise"]] = relationship(
        back_populates="session", order_by="SessionExercise.position",
        cascade="all, delete-orphan")


class SessionExercise(Base):
    __tablename__ = "session_exercises"
    __table_args__ = (
        CheckConstraint("position >= 0", name="ck_session_exercises_position"),
        CheckConstraint("rest_seconds IS NULL OR rest_seconds BETWEEN 0 AND 3600",
                        name="ck_session_exercises_rest"),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    session_id: Mapped[str] = mapped_column(ForeignKey("training_sessions.id"), index=True)
    exercise_id: Mapped[str] = mapped_column(ForeignKey("exercises.id"), index=True)
    # Name and measure as recorded, so later library edits never rewrite history.
    exercise_name: Mapped[str] = mapped_column(String(120))
    measure: Mapped[str] = mapped_column(String(20))
    position: Mapped[int] = mapped_column(Integer)
    rest_seconds: Mapped[int | None] = mapped_column(Integer, nullable=True)
    notes: Mapped[str] = mapped_column(Text, default="")

    session: Mapped[TrainingSession] = relationship(back_populates="exercises")
    sets: Mapped[list["ExerciseSet"]] = relationship(
        back_populates="session_exercise", order_by="ExerciseSet.set_number",
        cascade="all, delete-orphan")


class ExerciseSet(Base):
    """One performed set: the unit later progression analysis compares."""

    __tablename__ = "exercise_sets"
    __table_args__ = (
        CheckConstraint("set_number >= 1", name="ck_sets_number"),
        CheckConstraint("reps IS NULL OR reps BETWEEN 0 AND 1000", name="ck_sets_reps"),
        CheckConstraint("weight_kg IS NULL OR weight_kg BETWEEN 0 AND 1000", name="ck_sets_weight"),
        CheckConstraint("duration_seconds IS NULL OR duration_seconds BETWEEN 0 AND 86400",
                        name="ck_sets_duration"),
        CheckConstraint("distance_m IS NULL OR distance_m BETWEEN 0 AND 1000000",
                        name="ck_sets_distance"),
        CheckConstraint("reps IS NOT NULL OR duration_seconds IS NOT NULL OR distance_m IS NOT NULL",
                        name="ck_sets_has_result"),
        UniqueConstraint("session_exercise_id", "set_number", name="uq_set_number"),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    session_exercise_id: Mapped[str] = mapped_column(
        ForeignKey("session_exercises.id"), index=True)
    set_number: Mapped[int] = mapped_column(Integer)
    reps: Mapped[int | None] = mapped_column(Integer, nullable=True)
    weight_kg: Mapped[float | None] = mapped_column(Float, nullable=True)
    duration_seconds: Mapped[int | None] = mapped_column(Integer, nullable=True)
    distance_m: Mapped[float | None] = mapped_column(Float, nullable=True)

    session_exercise: Mapped[SessionExercise] = relationship(back_populates="sets")


# ------------------------------------------------------- client progression

MEASUREMENT_FIELDS = ("weight_kg", "body_fat_pct", "waist_cm", "chest_cm", "arm_left_cm",
                      "arm_right_cm", "thigh_left_cm", "thigh_right_cm", "hip_cm")
GOAL_CATEGORIES = ("body_weight", "body_fat", "waist", "strength", "sessions", "general")
GOAL_STATUSES = ("not_started", "in_progress", "completed", "paused", "cancelled")
PHOTO_VIEWS = ("front", "side", "back", "custom")
CONSENT_SCOPES = ("progress_photos",)


class BodyMeasurement(Base):
    """One measuring occasion. New measurements add rows; corrections are
    audited with the previous values and deletions are soft."""

    __tablename__ = "body_measurements"
    __table_args__ = (
        CheckConstraint("recorded_by_role IN ('trainer', 'client')", name="ck_measure_role"),
        CheckConstraint("weight_kg IS NULL OR weight_kg BETWEEN 20 AND 400", name="ck_measure_weight"),
        CheckConstraint("body_fat_pct IS NULL OR body_fat_pct BETWEEN 2 AND 75", name="ck_measure_fat"),
        CheckConstraint(" AND ".join(f"({f} IS NULL OR {f} BETWEEN 10 AND 300)" for f in (
            "waist_cm", "chest_cm", "arm_left_cm", "arm_right_cm", "thigh_left_cm",
            "thigh_right_cm", "hip_cm")), name="ck_measure_lengths"),
        CheckConstraint(" OR ".join(f"{f} IS NOT NULL" for f in MEASUREMENT_FIELDS),
                        name="ck_measure_has_value"),
        Index("ix_measurements_client_date", "client_member_id", "measured_on"),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    workspace_id: Mapped[str] = mapped_column(ForeignKey("workspaces.id"), index=True)
    client_member_id: Mapped[str] = mapped_column(ForeignKey("workspace_members.id"))
    # The trainer member who recorded it (None when the client recorded it).
    trainer_member_id: Mapped[str | None] = mapped_column(
        ForeignKey("workspace_members.id"), nullable=True)
    recorded_by_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    recorded_by_role: Mapped[str] = mapped_column(String(10))
    measured_on: Mapped[date] = mapped_column(Date)
    weight_kg: Mapped[float | None] = mapped_column(Float, nullable=True)
    body_fat_pct: Mapped[float | None] = mapped_column(Float, nullable=True)
    waist_cm: Mapped[float | None] = mapped_column(Float, nullable=True)
    chest_cm: Mapped[float | None] = mapped_column(Float, nullable=True)
    arm_left_cm: Mapped[float | None] = mapped_column(Float, nullable=True)
    arm_right_cm: Mapped[float | None] = mapped_column(Float, nullable=True)
    thigh_left_cm: Mapped[float | None] = mapped_column(Float, nullable=True)
    thigh_right_cm: Mapped[float | None] = mapped_column(Float, nullable=True)
    hip_cm: Mapped[float | None] = mapped_column(Float, nullable=True)
    notes: Mapped[str] = mapped_column(Text, default="")
    deleted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow)


class FitnessGoal(Base):
    __tablename__ = "fitness_goals"
    __table_args__ = (
        CheckConstraint(_in("category", GOAL_CATEGORIES), name="ck_goals_category"),
        CheckConstraint(_in("status", GOAL_STATUSES), name="ck_goals_status"),
        CheckConstraint("category <> 'strength' OR exercise_id IS NOT NULL",
                        name="ck_goals_strength_exercise"),
        CheckConstraint("target_date IS NULL OR target_date >= start_date", name="ck_goals_dates"),
        Index("ix_goals_client_status", "client_member_id", "status"),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    workspace_id: Mapped[str] = mapped_column(ForeignKey("workspaces.id"), index=True)
    client_member_id: Mapped[str] = mapped_column(ForeignKey("workspace_members.id"))
    created_by_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    category: Mapped[str] = mapped_column(String(16))
    title: Mapped[str] = mapped_column(String(120))
    description: Mapped[str] = mapped_column(Text, default="")
    exercise_id: Mapped[str | None] = mapped_column(ForeignKey("exercises.id"), nullable=True)
    unit: Mapped[str] = mapped_column(String(16), default="")
    start_value: Mapped[float | None] = mapped_column(Float, nullable=True)
    target_value: Mapped[float | None] = mapped_column(Float, nullable=True)
    # Only for general goals; measurable goals read their current value from data.
    manual_value: Mapped[float | None] = mapped_column(Float, nullable=True)
    start_date: Mapped[date] = mapped_column(Date)
    target_date: Mapped[date | None] = mapped_column(Date, nullable=True)
    status: Mapped[str] = mapped_column(String(16), default="in_progress")
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow)


class GoalUpdate(Base):
    """Progress history: notes, status changes and recorded values."""

    __tablename__ = "goal_updates"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    goal_id: Mapped[str] = mapped_column(ForeignKey("fitness_goals.id"), index=True)
    author_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    note: Mapped[str] = mapped_column(Text, default="")
    value: Mapped[float | None] = mapped_column(Float, nullable=True)
    from_status: Mapped[str | None] = mapped_column(String(16), nullable=True)
    to_status: Mapped[str | None] = mapped_column(String(16), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class ProgressNote(Base):
    """Trainer observations on a client's progress."""

    __tablename__ = "progress_notes"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    workspace_id: Mapped[str] = mapped_column(ForeignKey("workspaces.id"), index=True)
    client_member_id: Mapped[str] = mapped_column(ForeignKey("workspace_members.id"), index=True)
    author_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    body: Mapped[str] = mapped_column(Text)
    visible_to_client: Mapped[bool] = mapped_column(Boolean, default=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class ClientConsent(Base):
    """A client's permission for their trainer(s) in one workspace, e.g. to
    take and view progress photos. Revoking keeps the record (revoked_at)."""

    __tablename__ = "client_consents"
    __table_args__ = (
        CheckConstraint(_in("scope", CONSENT_SCOPES), name="ck_consents_scope"),
        Index("ix_consents_client_scope", "client_member_id", "scope"),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    workspace_id: Mapped[str] = mapped_column(ForeignKey("workspaces.id"), index=True)
    client_member_id: Mapped[str] = mapped_column(ForeignKey("workspace_members.id"))
    scope: Mapped[str] = mapped_column(String(32))
    granted_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)


class ProgressPhoto(Base):
    """Metadata for a private photo. The image lives in private storage under
    storage_key and is only ever streamed through an authorised request."""

    __tablename__ = "progress_photos"
    __table_args__ = (
        CheckConstraint(_in("view", PHOTO_VIEWS), name="ck_photos_view"),
        CheckConstraint("content_type IN ('image/jpeg', 'image/png')", name="ck_photos_type"),
        CheckConstraint("byte_size > 0", name="ck_photos_size"),
        Index("ix_photos_client_date", "client_member_id", "taken_on"),
    )

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    workspace_id: Mapped[str] = mapped_column(ForeignKey("workspaces.id"), index=True)
    client_member_id: Mapped[str] = mapped_column(ForeignKey("workspace_members.id"))
    uploaded_by_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    uploaded_by_role: Mapped[str] = mapped_column(String(10))
    view: Mapped[str] = mapped_column(String(10))
    custom_label: Mapped[str] = mapped_column(String(60), default="")
    taken_on: Mapped[date] = mapped_column(Date)
    notes: Mapped[str] = mapped_column(Text, default="")
    storage_key: Mapped[str] = mapped_column(String(80), unique=True)
    content_type: Mapped[str] = mapped_column(String(20))
    byte_size: Mapped[int] = mapped_column(Integer)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)

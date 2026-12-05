"""ORM models for accounts, workspaces and trainer-client relationships.

Portable across PostgreSQL (production) and SQLite (local development/tests):
UUIDs are stored as 36-char strings and enums as checked strings.
"""

import uuid
from datetime import datetime, timezone

from sqlalchemy import (
    JSON,
    Boolean,
    CheckConstraint,
    DateTime,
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

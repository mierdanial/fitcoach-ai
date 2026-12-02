"""Trainer availability, appointments and appointment status history.

Revision ID: 0003
Revises: 0002
Create Date: 2026-12-03
"""

from alembic import op
import sqlalchemy as sa

revision = "0003"
down_revision = "0002"
branch_labels = None
depends_on = None


def _fk(table: str) -> sa.ForeignKey:
    return sa.ForeignKey(f"{table}.id")


def upgrade() -> None:
    # Plain ADD COLUMN (no table rebuild): rebuilding "workspaces" on SQLite
    # fails once other tables reference it.
    op.add_column("workspaces", sa.Column("allow_any_trainer_booking", sa.Boolean(),
                                          nullable=False, server_default=sa.false()))

    op.create_table(
        "trainer_schedules",
        sa.Column("trainer_member_id", sa.String(36), _fk("workspace_members"), primary_key=True),
        sa.Column("workspace_id", sa.String(36), _fk("workspaces"), nullable=False),
        sa.Column("slot_minutes", sa.Integer, nullable=False, server_default="30"),
        sa.Column("durations", sa.JSON, nullable=False),
        sa.Column("min_notice_minutes", sa.Integer, nullable=False, server_default="120"),
        sa.Column("max_days_ahead", sa.Integer, nullable=False, server_default="60"),
        sa.Column("lock_version", sa.Integer, nullable=False, server_default="0"),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("slot_minutes BETWEEN 5 AND 240", name="ck_schedule_slot"),
        sa.CheckConstraint("min_notice_minutes BETWEEN 0 AND 20160", name="ck_schedule_notice"),
        sa.CheckConstraint("max_days_ahead BETWEEN 1 AND 365", name="ck_schedule_window"),
    )
    op.create_index("ix_trainer_schedules_workspace_id", "trainer_schedules", ["workspace_id"])

    op.create_table(
        "availability_rules",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("workspace_id", sa.String(36), _fk("workspaces"), nullable=False),
        sa.Column("trainer_member_id", sa.String(36), _fk("workspace_members"), nullable=False),
        sa.Column("weekday", sa.Integer, nullable=False),
        sa.Column("start_minute", sa.Integer, nullable=False),
        sa.Column("end_minute", sa.Integer, nullable=False),
        sa.CheckConstraint("weekday BETWEEN 0 AND 6", name="ck_rule_weekday"),
        sa.CheckConstraint(
            "start_minute >= 0 AND end_minute <= 1440 AND start_minute < end_minute",
            name="ck_rule_range"),
    )
    op.create_index("ix_availability_rules_workspace_id", "availability_rules", ["workspace_id"])
    op.create_index("ix_availability_rules_trainer_member_id", "availability_rules",
                    ["trainer_member_id"])

    op.create_table(
        "availability_blocks",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("workspace_id", sa.String(36), _fk("workspaces"), nullable=False),
        sa.Column("trainer_member_id", sa.String(36), _fk("workspace_members"), nullable=False),
        sa.Column("starts_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("ends_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("reason", sa.String(200), nullable=False, server_default=""),
        sa.Column("created_by_user_id", sa.String(36), _fk("users"), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("starts_at < ends_at", name="ck_block_range"),
    )
    op.create_index("ix_availability_blocks_workspace_id", "availability_blocks", ["workspace_id"])
    op.create_index("ix_availability_blocks_trainer_member_id", "availability_blocks",
                    ["trainer_member_id"])

    op.create_table(
        "appointments",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("workspace_id", sa.String(36), _fk("workspaces"), nullable=False),
        sa.Column("trainer_member_id", sa.String(36), _fk("workspace_members"), nullable=False),
        sa.Column("client_member_id", sa.String(36), _fk("workspace_members"), nullable=False),
        sa.Column("starts_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("ends_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("status", sa.String(16), nullable=False),
        sa.Column("created_by_user_id", sa.String(36), _fk("users"), nullable=False),
        sa.Column("client_note", sa.Text, nullable=False, server_default=""),
        sa.Column("trainer_notes", sa.Text, nullable=False, server_default=""),
        sa.Column("change_request", sa.String(16), nullable=True),
        sa.Column("requested_starts_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("requested_ends_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("change_reason", sa.Text, nullable=False, server_default=""),
        sa.Column("rescheduled_from_id", sa.String(36), _fk("appointments"), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint(
            "status IN ('pending', 'confirmed', 'completed', 'cancelled', 'rejected', "
            "'rescheduled')", name="ck_appointments_status"),
        sa.CheckConstraint(
            "change_request IS NULL OR change_request IN ('cancel', 'reschedule')",
            name="ck_appointments_change_request"),
        sa.CheckConstraint("starts_at < ends_at", name="ck_appointments_range"),
    )
    op.create_index("ix_appointments_workspace_id", "appointments", ["workspace_id"])
    op.create_index("ix_appointments_trainer_start", "appointments",
                    ["trainer_member_id", "starts_at"])
    op.create_index("ix_appointments_client_start", "appointments",
                    ["client_member_id", "starts_at"])

    op.create_table(
        "appointment_events",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("appointment_id", sa.String(36), _fk("appointments"), nullable=False),
        sa.Column("workspace_id", sa.String(36), _fk("workspaces"), nullable=False),
        sa.Column("actor_user_id", sa.String(36), _fk("users"), nullable=False),
        sa.Column("action", sa.String(32), nullable=False),
        sa.Column("from_status", sa.String(16), nullable=True),
        sa.Column("to_status", sa.String(16), nullable=False),
        sa.Column("note", sa.Text, nullable=False, server_default=""),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_appointment_events_appointment_id", "appointment_events",
                    ["appointment_id"])

    if op.get_bind().dialect.name == "postgresql":
        # Database-level guarantee: one trainer can never hold two active
        # bookings whose times overlap, even if application code is bypassed.
        op.execute("CREATE EXTENSION IF NOT EXISTS btree_gist")
        op.execute(
            "ALTER TABLE appointments ADD CONSTRAINT ex_appointments_no_overlap "
            "EXCLUDE USING gist (trainer_member_id WITH =, "
            "tstzrange(starts_at, ends_at, '[)') WITH &&) "
            "WHERE (status IN ('pending', 'confirmed'))")

    # Every existing trainer gets default booking settings (no working hours
    # yet, so nothing is bookable until they set them). One INSERT ... SELECT
    # works online and when generating SQL scripts offline.
    op.execute(
        "INSERT INTO trainer_schedules (trainer_member_id, workspace_id, slot_minutes, "
        "durations, min_notice_minutes, max_days_ahead, lock_version, updated_at) "
        "SELECT id, workspace_id, 30, '[60]', 120, 60, 0, CURRENT_TIMESTAMP "
        "FROM workspace_members WHERE role = 'trainer'")


def downgrade() -> None:
    op.drop_table("appointment_events")
    op.drop_table("appointments")
    op.drop_table("availability_blocks")
    op.drop_table("availability_rules")
    op.drop_table("trainer_schedules")
    # SQLite 3.35+ and PostgreSQL both support DROP COLUMN directly.
    op.execute("ALTER TABLE workspaces DROP COLUMN allow_any_trainer_booking")

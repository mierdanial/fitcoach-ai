"""Buffer time between sessions, and in-app notifications.

Revision ID: 0004
Revises: 0003
Create Date: 2026-12-05
"""

from alembic import op
import sqlalchemy as sa

revision = "0004"
down_revision = "0003"
branch_labels = None
depends_on = None

KINDS = ("'booking_requested', 'booking_confirmed', 'booking_declined', 'booking_cancelled', "
         "'booking_withdrawn', 'booking_rescheduled', 'booking_booked', 'cancel_requested', "
         "'reschedule_requested', 'change_declined', 'time_changed'")


def upgrade() -> None:
    # Plain ADD COLUMN; the CHECK is enforced by the application on SQLite
    # (adding a constraint there would rebuild the table) and by the
    # database on PostgreSQL.
    op.add_column("trainer_schedules", sa.Column("buffer_minutes", sa.Integer(),
                                                 nullable=False, server_default="0"))
    if op.get_bind().dialect.name == "postgresql":
        op.create_check_constraint("ck_schedule_buffer", "trainer_schedules",
                                   "buffer_minutes BETWEEN 0 AND 120")

    op.create_table(
        "notifications",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("user_id", sa.String(36), sa.ForeignKey("users.id"), nullable=False),
        sa.Column("workspace_id", sa.String(36), sa.ForeignKey("workspaces.id"), nullable=True),
        sa.Column("appointment_id", sa.String(36), sa.ForeignKey("appointments.id"), nullable=True),
        sa.Column("kind", sa.String(32), nullable=False),
        sa.Column("title", sa.String(120), nullable=False),
        sa.Column("body", sa.Text, nullable=False, server_default=""),
        sa.Column("read_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint(f"kind IN ({KINDS})", name="ck_notifications_kind"),
    )
    op.create_index("ix_notifications_user_read", "notifications", ["user_id", "read_at"])


def downgrade() -> None:
    op.drop_table("notifications")
    if op.get_bind().dialect.name == "postgresql":
        op.drop_constraint("ck_schedule_buffer", "trainer_schedules")
    op.execute("ALTER TABLE trainer_schedules DROP COLUMN buffer_minutes")

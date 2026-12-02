"""Trainer-client connection requests and assignments (Phase 1, Task 3).

Revision ID: 0002
Revises: 0001
Create Date: 2026-12-02
"""

from alembic import op
import sqlalchemy as sa

revision = "0002"
down_revision = "0001"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "connection_requests",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("workspace_id", sa.String(36), sa.ForeignKey("workspaces.id"), nullable=False),
        sa.Column(
            "trainer_member_id",
            sa.String(36),
            sa.ForeignKey("workspace_members.id"),
            nullable=False,
        ),
        sa.Column("client_user_id", sa.String(36), sa.ForeignKey("users.id"), nullable=False),
        sa.Column("message", sa.Text, nullable=False, server_default=""),
        sa.Column("status", sa.String(16), nullable=False, server_default="pending"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("decided_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("decided_by_user_id", sa.String(36), sa.ForeignKey("users.id"), nullable=True),
        sa.CheckConstraint(
            "status IN ('pending', 'approved', 'declined', 'cancelled')",
            name="ck_requests_status",
        ),
    )
    op.create_index("ix_connection_requests_workspace_id", "connection_requests", ["workspace_id"])
    op.create_index(
        "ix_connection_requests_trainer_member_id", "connection_requests", ["trainer_member_id"]
    )
    op.create_index(
        "ix_connection_requests_client_user_id", "connection_requests", ["client_user_id"]
    )

    op.create_table(
        "trainer_client_assignments",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("workspace_id", sa.String(36), sa.ForeignKey("workspaces.id"), nullable=False),
        sa.Column(
            "trainer_member_id",
            sa.String(36),
            sa.ForeignKey("workspace_members.id"),
            nullable=False,
        ),
        sa.Column(
            "client_member_id",
            sa.String(36),
            sa.ForeignKey("workspace_members.id"),
            nullable=False,
        ),
        sa.Column("assigned_by_user_id", sa.String(36), sa.ForeignKey("users.id"), nullable=False),
        sa.Column("started_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("ended_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_index(
        "ix_trainer_client_assignments_workspace_id",
        "trainer_client_assignments",
        ["workspace_id"],
    )
    op.create_index(
        "ix_trainer_client_assignments_trainer_member_id",
        "trainer_client_assignments",
        ["trainer_member_id"],
    )
    op.create_index(
        "uq_active_assignment",
        "trainer_client_assignments",
        ["client_member_id"],
        unique=True,
        sqlite_where=sa.text("ended_at IS NULL"),
        postgresql_where=sa.text("ended_at IS NULL"),
    )


def downgrade() -> None:
    op.drop_table("trainer_client_assignments")
    op.drop_table("connection_requests")

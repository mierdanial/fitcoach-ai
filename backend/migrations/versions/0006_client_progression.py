"""Body measurements, fitness goals and their history, progress notes,
client consents and private progress photos.

Revision ID: 0006
Revises: 0005
Create Date: 2026-12-06
"""

from alembic import op
import sqlalchemy as sa

revision = "0006"
down_revision = "0005"
branch_labels = None
depends_on = None

FIELDS = ("weight_kg", "body_fat_pct", "waist_cm", "chest_cm", "arm_left_cm", "arm_right_cm",
          "thigh_left_cm", "thigh_right_cm", "hip_cm")
LENGTHS = ("waist_cm", "chest_cm", "arm_left_cm", "arm_right_cm", "thigh_left_cm",
           "thigh_right_cm", "hip_cm")


def _fk(table: str) -> sa.ForeignKey:
    return sa.ForeignKey(f"{table}.id")


def _ts(name: str, nullable: bool = False) -> sa.Column:
    return sa.Column(name, sa.DateTime(timezone=True), nullable=nullable)


def upgrade() -> None:
    op.create_table(
        "body_measurements",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("workspace_id", sa.String(36), _fk("workspaces"), nullable=False),
        sa.Column("client_member_id", sa.String(36), _fk("workspace_members"), nullable=False),
        sa.Column("trainer_member_id", sa.String(36), _fk("workspace_members"), nullable=True),
        sa.Column("recorded_by_user_id", sa.String(36), _fk("users"), nullable=False),
        sa.Column("recorded_by_role", sa.String(10), nullable=False),
        sa.Column("measured_on", sa.Date, nullable=False),
        *[sa.Column(f, sa.Float, nullable=True) for f in FIELDS],
        sa.Column("notes", sa.Text, nullable=False, server_default=""),
        _ts("deleted_at", nullable=True),
        _ts("created_at"),
        _ts("updated_at"),
        sa.CheckConstraint("recorded_by_role IN ('trainer', 'client')", name="ck_measure_role"),
        sa.CheckConstraint("weight_kg IS NULL OR weight_kg BETWEEN 20 AND 400",
                           name="ck_measure_weight"),
        sa.CheckConstraint("body_fat_pct IS NULL OR body_fat_pct BETWEEN 2 AND 75",
                           name="ck_measure_fat"),
        sa.CheckConstraint(" AND ".join(f"({f} IS NULL OR {f} BETWEEN 10 AND 300)" for f in LENGTHS),
                           name="ck_measure_lengths"),
        sa.CheckConstraint(" OR ".join(f"{f} IS NOT NULL" for f in FIELDS),
                           name="ck_measure_has_value"),
    )
    op.create_index("ix_body_measurements_workspace_id", "body_measurements", ["workspace_id"])
    op.create_index("ix_measurements_client_date", "body_measurements",
                    ["client_member_id", "measured_on"])

    op.create_table(
        "fitness_goals",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("workspace_id", sa.String(36), _fk("workspaces"), nullable=False),
        sa.Column("client_member_id", sa.String(36), _fk("workspace_members"), nullable=False),
        sa.Column("created_by_user_id", sa.String(36), _fk("users"), nullable=False),
        sa.Column("category", sa.String(16), nullable=False),
        sa.Column("title", sa.String(120), nullable=False),
        sa.Column("description", sa.Text, nullable=False, server_default=""),
        sa.Column("exercise_id", sa.String(36), _fk("exercises"), nullable=True),
        sa.Column("unit", sa.String(16), nullable=False, server_default=""),
        sa.Column("start_value", sa.Float, nullable=True),
        sa.Column("target_value", sa.Float, nullable=True),
        sa.Column("manual_value", sa.Float, nullable=True),
        sa.Column("start_date", sa.Date, nullable=False),
        sa.Column("target_date", sa.Date, nullable=True),
        sa.Column("status", sa.String(16), nullable=False, server_default="in_progress"),
        _ts("completed_at", nullable=True),
        _ts("created_at"),
        _ts("updated_at"),
        sa.CheckConstraint("category IN ('body_weight', 'body_fat', 'waist', 'strength', "
                           "'sessions', 'general')", name="ck_goals_category"),
        sa.CheckConstraint("status IN ('not_started', 'in_progress', 'completed', 'paused', "
                           "'cancelled')", name="ck_goals_status"),
        sa.CheckConstraint("category <> 'strength' OR exercise_id IS NOT NULL",
                           name="ck_goals_strength_exercise"),
        sa.CheckConstraint("target_date IS NULL OR target_date >= start_date",
                           name="ck_goals_dates"),
    )
    op.create_index("ix_fitness_goals_workspace_id", "fitness_goals", ["workspace_id"])
    op.create_index("ix_goals_client_status", "fitness_goals", ["client_member_id", "status"])

    op.create_table(
        "goal_updates",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("goal_id", sa.String(36), _fk("fitness_goals"), nullable=False),
        sa.Column("author_user_id", sa.String(36), _fk("users"), nullable=False),
        sa.Column("note", sa.Text, nullable=False, server_default=""),
        sa.Column("value", sa.Float, nullable=True),
        sa.Column("from_status", sa.String(16), nullable=True),
        sa.Column("to_status", sa.String(16), nullable=True),
        _ts("created_at"),
    )
    op.create_index("ix_goal_updates_goal_id", "goal_updates", ["goal_id"])

    op.create_table(
        "progress_notes",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("workspace_id", sa.String(36), _fk("workspaces"), nullable=False),
        sa.Column("client_member_id", sa.String(36), _fk("workspace_members"), nullable=False),
        sa.Column("author_user_id", sa.String(36), _fk("users"), nullable=False),
        sa.Column("body", sa.Text, nullable=False),
        sa.Column("visible_to_client", sa.Boolean, nullable=False, server_default=sa.true()),
        _ts("created_at"),
    )
    op.create_index("ix_progress_notes_workspace_id", "progress_notes", ["workspace_id"])
    op.create_index("ix_progress_notes_client_member_id", "progress_notes", ["client_member_id"])

    op.create_table(
        "client_consents",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("workspace_id", sa.String(36), _fk("workspaces"), nullable=False),
        sa.Column("client_member_id", sa.String(36), _fk("workspace_members"), nullable=False),
        sa.Column("scope", sa.String(32), nullable=False),
        _ts("granted_at"),
        _ts("revoked_at", nullable=True),
        sa.CheckConstraint("scope IN ('progress_photos')", name="ck_consents_scope"),
    )
    op.create_index("ix_client_consents_workspace_id", "client_consents", ["workspace_id"])
    op.create_index("ix_consents_client_scope", "client_consents", ["client_member_id", "scope"])

    op.create_table(
        "progress_photos",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("workspace_id", sa.String(36), _fk("workspaces"), nullable=False),
        sa.Column("client_member_id", sa.String(36), _fk("workspace_members"), nullable=False),
        sa.Column("uploaded_by_user_id", sa.String(36), _fk("users"), nullable=False),
        sa.Column("uploaded_by_role", sa.String(10), nullable=False),
        sa.Column("view", sa.String(10), nullable=False),
        sa.Column("custom_label", sa.String(60), nullable=False, server_default=""),
        sa.Column("taken_on", sa.Date, nullable=False),
        sa.Column("notes", sa.Text, nullable=False, server_default=""),
        sa.Column("storage_key", sa.String(80), nullable=False, unique=True),
        sa.Column("content_type", sa.String(20), nullable=False),
        sa.Column("byte_size", sa.Integer, nullable=False),
        _ts("created_at"),
        sa.CheckConstraint("view IN ('front', 'side', 'back', 'custom')", name="ck_photos_view"),
        sa.CheckConstraint("content_type IN ('image/jpeg', 'image/png')", name="ck_photos_type"),
        sa.CheckConstraint("byte_size > 0", name="ck_photos_size"),
    )
    op.create_index("ix_progress_photos_workspace_id", "progress_photos", ["workspace_id"])
    op.create_index("ix_photos_client_date", "progress_photos", ["client_member_id", "taken_on"])


def downgrade() -> None:
    for table in ("progress_photos", "client_consents", "progress_notes", "goal_updates",
                  "fitness_goals", "body_measurements"):
        op.drop_table(table)

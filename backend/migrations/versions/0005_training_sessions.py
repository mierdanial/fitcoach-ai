"""Exercise library, training sessions, session exercises and sets.

Revision ID: 0005
Revises: 0004
Create Date: 2026-12-06
"""

import uuid

from alembic import op
import sqlalchemy as sa

revision = "0005"
down_revision = "0004"
branch_labels = None
depends_on = None

CATEGORIES = "'chest', 'back', 'shoulders', 'arms', 'legs', 'core', 'cardio', 'full_body'"
MEASURES = "'weight_reps', 'reps', 'duration', 'duration_distance'"

# Built-in library: (name, category, muscle group, equipment, measure, description, instructions)
LIBRARY = [
    ("Bench Press", "chest", "Chest, triceps, front shoulders", "Barbell, bench", "weight_reps",
     "Horizontal press for upper-body pushing strength.",
     "Lie on the bench, grip just wider than shoulders, lower the bar to mid-chest, press up."),
    ("Incline Dumbbell Press", "chest", "Upper chest, shoulders", "Dumbbells, incline bench", "weight_reps",
     "Press on an incline to bias the upper chest.",
     "Set the bench to 30-45 degrees, press the dumbbells up and slightly in, lower under control."),
    ("Push-Up", "chest", "Chest, triceps, core", "Bodyweight", "reps",
     "Bodyweight horizontal press.",
     "Hands under shoulders, body straight, lower chest towards the floor and push back up."),
    ("Cable Fly", "chest", "Chest", "Cable machine", "weight_reps",
     "Isolation for the chest through a long range.",
     "Slight bend in the elbows, bring handles together in front of the chest, return slowly."),
    ("Chest Dip", "chest", "Lower chest, triceps", "Dip bars", "reps",
     "Bodyweight press with a forward lean.",
     "Lean forward slightly, lower until shoulders are just below elbows, press up."),
    ("Deadlift", "back", "Hamstrings, glutes, back", "Barbell", "weight_reps",
     "Hip hinge lifting the bar from the floor.",
     "Bar over mid-foot, hinge and grip, brace, push the floor away keeping the bar close."),
    ("Pull-Up", "back", "Lats, biceps", "Pull-up bar", "reps",
     "Vertical pull with bodyweight.",
     "Hang with straight arms, pull until the chin passes the bar, lower fully."),
    ("Lat Pulldown", "back", "Lats, biceps", "Cable machine", "weight_reps",
     "Machine vertical pull.",
     "Pull the bar to the upper chest, elbows down and back, return with control."),
    ("Bent-Over Row", "back", "Upper back, lats", "Barbell", "weight_reps",
     "Horizontal pull from a hinged position.",
     "Hinge to about 45 degrees, pull the bar to the lower ribs, keep the back neutral."),
    ("Seated Cable Row", "back", "Mid back, lats", "Cable machine", "weight_reps",
     "Horizontal pull from a seated position.",
     "Sit tall, pull the handle to the stomach, squeeze shoulder blades, return slowly."),
    ("One-Arm Dumbbell Row", "back", "Lats, mid back", "Dumbbell, bench", "weight_reps",
     "Single-arm horizontal pull.",
     "Support on the bench, pull the dumbbell to the hip, lower to a full stretch."),
    ("Overhead Press", "shoulders", "Shoulders, triceps", "Barbell", "weight_reps",
     "Standing vertical press.",
     "Brace, press the bar overhead in a straight line, finish with arms locked out."),
    ("Dumbbell Shoulder Press", "shoulders", "Shoulders, triceps", "Dumbbells", "weight_reps",
     "Seated or standing dumbbell press.",
     "Start at shoulder height, press up until arms are straight, lower under control."),
    ("Lateral Raise", "shoulders", "Side shoulders", "Dumbbells", "weight_reps",
     "Isolation for the side of the shoulder.",
     "Raise the dumbbells out to the side to shoulder height, lower slowly."),
    ("Face Pull", "shoulders", "Rear shoulders, upper back", "Cable machine, rope", "weight_reps",
     "Pull for rear shoulders and posture.",
     "Pull the rope towards the face, elbows high, separate the hands at the end."),
    ("Barbell Curl", "arms", "Biceps", "Barbell", "weight_reps",
     "Classic biceps curl.",
     "Elbows by the sides, curl the bar up without swinging, lower fully."),
    ("Dumbbell Curl", "arms", "Biceps", "Dumbbells", "weight_reps",
     "Biceps curl with dumbbells.",
     "Curl with palms up, keep elbows still, lower under control."),
    ("Hammer Curl", "arms", "Biceps, forearms", "Dumbbells", "weight_reps",
     "Neutral-grip curl.",
     "Palms facing each other, curl up, keep upper arms still."),
    ("Triceps Pushdown", "arms", "Triceps", "Cable machine", "weight_reps",
     "Cable isolation for the triceps.",
     "Elbows tucked, push the bar down until arms are straight, return slowly."),
    ("Overhead Triceps Extension", "arms", "Triceps", "Dumbbell", "weight_reps",
     "Triceps work in a stretched position.",
     "Hold the dumbbell overhead, lower behind the head, extend back up."),
    ("Back Squat", "legs", "Quadriceps, glutes", "Barbell, rack", "weight_reps",
     "Barbell squat with the bar on the upper back.",
     "Brace, sit down between the hips to at least parallel, drive up through mid-foot."),
    ("Goblet Squat", "legs", "Quadriceps, glutes", "Dumbbell or kettlebell", "weight_reps",
     "Front-loaded squat, good for learning.",
     "Hold the weight at the chest, squat down keeping the chest up, stand tall."),
    ("Romanian Deadlift", "legs", "Hamstrings, glutes", "Barbell or dumbbells", "weight_reps",
     "Hip hinge emphasising the hamstrings.",
     "Soft knees, push the hips back lowering the weight along the legs, return to standing."),
    ("Leg Press", "legs", "Quadriceps, glutes", "Leg press machine", "weight_reps",
     "Machine squat pattern.",
     "Feet shoulder-width, lower until knees are about 90 degrees, press without locking."),
    ("Walking Lunge", "legs", "Quadriceps, glutes", "Dumbbells or bodyweight", "weight_reps",
     "Single-leg strength and balance.",
     "Step forward, lower the back knee towards the floor, push through to the next step."),
    ("Leg Curl", "legs", "Hamstrings", "Leg curl machine", "weight_reps",
     "Machine isolation for the hamstrings.",
     "Curl the pad towards the glutes, pause, return slowly."),
    ("Leg Extension", "legs", "Quadriceps", "Leg extension machine", "weight_reps",
     "Machine isolation for the quadriceps.",
     "Extend the knees fully, pause, lower under control."),
    ("Hip Thrust", "legs", "Glutes", "Barbell, bench", "weight_reps",
     "Glute-focused hip extension.",
     "Upper back on the bench, drive the hips up until level, squeeze, lower."),
    ("Standing Calf Raise", "legs", "Calves", "Machine or dumbbells", "weight_reps",
     "Calf strength and ankle stability.",
     "Rise onto the toes, pause, lower the heels below the step."),
    ("Plank", "core", "Abdominals, deep core", "Bodyweight", "duration",
     "Static hold for trunk stability.",
     "Forearms under shoulders, body in a straight line, hold without sagging."),
    ("Side Plank", "core", "Obliques", "Bodyweight", "duration",
     "Static hold for the sides of the trunk.",
     "Elbow under shoulder, hips lifted in line with the body, hold."),
    ("Hanging Knee Raise", "core", "Lower abdominals, hip flexors", "Pull-up bar", "reps",
     "Hanging core flexion.",
     "Hang still, raise the knees towards the chest, lower without swinging."),
    ("Cable Crunch", "core", "Abdominals", "Cable machine, rope", "weight_reps",
     "Loaded spinal flexion.",
     "Kneel, hold the rope by the head, crunch down by flexing the spine."),
    ("Dead Bug", "core", "Deep core", "Bodyweight", "reps",
     "Anti-extension control drill.",
     "On your back, lower the opposite arm and leg while keeping the lower back down."),
    ("Russian Twist", "core", "Obliques", "Medicine ball or bodyweight", "reps",
     "Rotational core work.",
     "Sit with the torso leaning back, rotate side to side with control."),
    ("Treadmill Run", "cardio", "Heart and lungs, legs", "Treadmill", "duration_distance",
     "Running on a treadmill.", "Set the pace and incline, record time and distance."),
    ("Outdoor Run", "cardio", "Heart and lungs, legs", "None", "duration_distance",
     "Running outdoors.", "Warm up, run at the planned effort, record time and distance."),
    ("Stationary Bike", "cardio", "Heart and lungs, legs", "Exercise bike", "duration_distance",
     "Low-impact cycling.", "Set the resistance, keep a steady cadence, record time and distance."),
    ("Rowing Machine", "cardio", "Full body, heart and lungs", "Rowing machine", "duration_distance",
     "Full-body cardio.", "Drive with the legs, then lean back and pull; return in reverse."),
    ("Elliptical", "cardio", "Heart and lungs", "Elliptical trainer", "duration",
     "Low-impact cardio.", "Keep an upright posture and steady rhythm."),
    ("Skipping Rope", "cardio", "Calves, heart and lungs", "Skipping rope", "duration",
     "Rope jumping for conditioning.", "Small jumps on the balls of the feet, wrists turning the rope."),
    ("Burpee", "full_body", "Full body", "Bodyweight", "reps",
     "Squat, plank and jump combined.",
     "Squat down, jump the feet back to a plank, return and jump up."),
    ("Kettlebell Swing", "full_body", "Glutes, hamstrings, core", "Kettlebell", "weight_reps",
     "Explosive hip hinge.",
     "Hinge and hike the bell back, snap the hips forward to swing it to chest height."),
    ("Clean and Press", "full_body", "Full body", "Barbell or dumbbells", "weight_reps",
     "Lift from the floor to overhead.",
     "Pull the weight to the shoulders in one motion, then press it overhead."),
    ("Thruster", "full_body", "Legs, shoulders", "Barbell or dumbbells", "weight_reps",
     "Front squat into an overhead press.",
     "Squat with the weight at the shoulders, drive up and press overhead in one motion."),
    ("Farmer's Carry", "full_body", "Grip, core, traps", "Dumbbells or kettlebells", "duration_distance",
     "Loaded walk for grip and trunk strength.",
     "Hold heavy weights at the sides, walk tall with short steps."),
]
NAMESPACE = uuid.UUID("6f1d2c1e-4a1b-4c64-9a66-6a1f6b0c7e21")


def upgrade() -> None:
    op.add_column("workspaces", sa.Column("admins_see_private_notes", sa.Boolean(),
                                          nullable=False, server_default=sa.false()))

    op.create_table(
        "exercises",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("workspace_id", sa.String(36), sa.ForeignKey("workspaces.id"), nullable=True),
        sa.Column("name", sa.String(120), nullable=False),
        sa.Column("name_key", sa.String(120), nullable=False),
        sa.Column("category", sa.String(16), nullable=False),
        sa.Column("muscle_group", sa.String(80), nullable=False, server_default=""),
        sa.Column("equipment", sa.String(80), nullable=False, server_default=""),
        sa.Column("description", sa.Text, nullable=False, server_default=""),
        sa.Column("instructions", sa.Text, nullable=False, server_default=""),
        sa.Column("measure", sa.String(20), nullable=False, server_default="weight_reps"),
        sa.Column("created_by_user_id", sa.String(36), sa.ForeignKey("users.id"), nullable=True),
        sa.Column("archived", sa.Boolean, nullable=False, server_default=sa.false()),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint(f"category IN ({CATEGORIES})", name="ck_exercises_category"),
        sa.CheckConstraint(f"measure IN ({MEASURES})", name="ck_exercises_measure"),
        sa.UniqueConstraint("workspace_id", "name_key", name="uq_exercise_name"),
    )
    op.create_index("ix_exercises_workspace_id", "exercises", ["workspace_id"])

    op.create_table(
        "training_sessions",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("workspace_id", sa.String(36), sa.ForeignKey("workspaces.id"), nullable=False),
        sa.Column("trainer_member_id", sa.String(36), sa.ForeignKey("workspace_members.id"),
                  nullable=False),
        sa.Column("client_member_id", sa.String(36), sa.ForeignKey("workspace_members.id"),
                  nullable=False),
        sa.Column("appointment_id", sa.String(36), sa.ForeignKey("appointments.id"), nullable=True),
        sa.Column("starts_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("ends_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("session_type", sa.String(24), nullable=False, server_default="personal_training"),
        sa.Column("status", sa.String(16), nullable=False, server_default="in_progress"),
        sa.Column("attendance", sa.String(16), nullable=False, server_default="unknown"),
        sa.Column("notes", sa.Text, nullable=False, server_default=""),
        sa.Column("trainer_feedback", sa.Text, nullable=False, server_default=""),
        sa.Column("private_notes", sa.Text, nullable=False, server_default=""),
        sa.Column("shared_with_client", sa.Boolean, nullable=False, server_default=sa.false()),
        sa.Column("created_by_user_id", sa.String(36), sa.ForeignKey("users.id"), nullable=False),
        sa.Column("completed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint(
            "status IN ('scheduled', 'in_progress', 'completed', 'cancelled', 'missed')",
            name="ck_sessions_status"),
        sa.CheckConstraint(
            "attendance IN ('unknown', 'attended', 'late', 'no_show', 'cancelled')",
            name="ck_sessions_attendance"),
        sa.CheckConstraint(
            "session_type IN ('personal_training', 'assessment', 'online', 'group', 'other')",
            name="ck_sessions_type"),
        sa.CheckConstraint("starts_at < ends_at", name="ck_sessions_range"),
        sa.CheckConstraint(
            "(status = 'completed' AND attendance IN ('attended', 'late')) OR "
            "(status = 'missed' AND attendance = 'no_show') OR "
            "(status = 'cancelled' AND attendance IN ('cancelled', 'unknown')) OR "
            "(status IN ('scheduled', 'in_progress') AND attendance = 'unknown')",
            name="ck_sessions_status_attendance"),
        sa.UniqueConstraint("appointment_id", name="uq_sessions_appointment"),
    )
    op.create_index("ix_training_sessions_workspace_id", "training_sessions", ["workspace_id"])
    op.create_index("ix_sessions_client_start", "training_sessions",
                    ["client_member_id", "starts_at"])
    op.create_index("ix_sessions_trainer_start", "training_sessions",
                    ["trainer_member_id", "starts_at"])

    op.create_table(
        "session_exercises",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("session_id", sa.String(36), sa.ForeignKey("training_sessions.id"), nullable=False),
        sa.Column("exercise_id", sa.String(36), sa.ForeignKey("exercises.id"), nullable=False),
        sa.Column("exercise_name", sa.String(120), nullable=False),
        sa.Column("measure", sa.String(20), nullable=False),
        sa.Column("position", sa.Integer, nullable=False),
        sa.Column("rest_seconds", sa.Integer, nullable=True),
        sa.Column("notes", sa.Text, nullable=False, server_default=""),
        sa.CheckConstraint("position >= 0", name="ck_session_exercises_position"),
        sa.CheckConstraint("rest_seconds IS NULL OR rest_seconds BETWEEN 0 AND 3600",
                           name="ck_session_exercises_rest"),
    )
    op.create_index("ix_session_exercises_session_id", "session_exercises", ["session_id"])
    op.create_index("ix_session_exercises_exercise_id", "session_exercises", ["exercise_id"])

    op.create_table(
        "exercise_sets",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("session_exercise_id", sa.String(36), sa.ForeignKey("session_exercises.id"),
                  nullable=False),
        sa.Column("set_number", sa.Integer, nullable=False),
        sa.Column("reps", sa.Integer, nullable=True),
        sa.Column("weight_kg", sa.Float, nullable=True),
        sa.Column("duration_seconds", sa.Integer, nullable=True),
        sa.Column("distance_m", sa.Float, nullable=True),
        sa.CheckConstraint("set_number >= 1", name="ck_sets_number"),
        sa.CheckConstraint("reps IS NULL OR reps BETWEEN 0 AND 1000", name="ck_sets_reps"),
        sa.CheckConstraint("weight_kg IS NULL OR weight_kg BETWEEN 0 AND 1000", name="ck_sets_weight"),
        sa.CheckConstraint("duration_seconds IS NULL OR duration_seconds BETWEEN 0 AND 86400",
                           name="ck_sets_duration"),
        sa.CheckConstraint("distance_m IS NULL OR distance_m BETWEEN 0 AND 1000000",
                           name="ck_sets_distance"),
        sa.CheckConstraint(
            "reps IS NOT NULL OR duration_seconds IS NOT NULL OR distance_m IS NOT NULL",
            name="ck_sets_has_result"),
        sa.UniqueConstraint("session_exercise_id", "set_number", name="uq_set_number"),
    )
    op.create_index("ix_exercise_sets_session_exercise_id", "exercise_sets",
                    ["session_exercise_id"])

    table = sa.table(
        "exercises",
        sa.column("id", sa.String), sa.column("workspace_id", sa.String),
        sa.column("name", sa.String), sa.column("name_key", sa.String),
        sa.column("category", sa.String), sa.column("muscle_group", sa.String),
        sa.column("equipment", sa.String), sa.column("measure", sa.String),
        sa.column("description", sa.Text), sa.column("instructions", sa.Text),
        sa.column("archived", sa.Boolean),
        sa.column("created_at", sa.DateTime(timezone=True)),
        sa.column("updated_at", sa.DateTime(timezone=True)),
    )
    from datetime import datetime, timezone
    now = datetime(2026, 12, 6, tzinfo=timezone.utc)
    op.bulk_insert(table, [
        {"id": str(uuid.uuid5(NAMESPACE, name)), "workspace_id": None, "name": name,
         "name_key": name.lower(), "category": category, "muscle_group": muscles,
         "equipment": equipment, "measure": measure, "description": description,
         "instructions": instructions, "archived": False, "created_at": now, "updated_at": now}
        for name, category, muscles, equipment, measure, description, instructions in LIBRARY
    ])


def downgrade() -> None:
    op.drop_table("exercise_sets")
    op.drop_table("session_exercises")
    op.drop_table("training_sessions")
    op.drop_table("exercises")
    op.execute("ALTER TABLE workspaces DROP COLUMN admins_see_private_notes")

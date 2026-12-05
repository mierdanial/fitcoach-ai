"""Subscription plans, workspace subscriptions, payments, invoices, billing
history and webhook records. Seeds the initial plans and billing policy, and
gives every existing workspace a free trial so nothing stops working.

Revision ID: 0007
Revises: 0006
Create Date: 2026-12-06
"""

import hashlib
import uuid
from datetime import datetime, timedelta, timezone

import sqlalchemy as sa
from alembic import op

revision = "0007"
down_revision = "0006"
branch_labels = None
depends_on = None

OLD_KINDS = (
    "booking_requested", "booking_confirmed", "booking_declined", "booking_cancelled",
    "booking_withdrawn", "booking_rescheduled", "booking_booked", "cancel_requested",
    "reschedule_requested", "change_declined", "time_changed",
)
NEW_KINDS = OLD_KINDS + (
    "trial_ending", "trial_ended", "payment_succeeded", "payment_failed",
    "subscription_suspended", "subscription_expired", "subscription_cancelled",
    "plan_changed", "renewal_due",
)

# Initial business settings. After this migration they live in the database
# and the platform administrator changes them; the code never repeats them.
TRAINER_CORE = ["appointments", "training_sessions", "basic_progression"]
TRAINER_PRO = TRAINER_CORE + ["progress_photos", "attendance_tracking", "advanced_analytics",
                              "client_reports"]
TRAINER_PRO_PLUS = TRAINER_PRO + ["advanced_reporting", "automated_reminders", "priority_support"]
GYM_STARTER = ["gym_workspace", "trainer_management", "client_management", "appointments",
               "training_sessions", "basic_progression"]
GYM_GROWTH = GYM_STARTER + ["attendance_tracking", "advanced_analytics", "progress_photos",
                            "membership_tracking", "automated_notifications"]
GYM_ENTERPRISE = GYM_GROWTH + ["multi_branch", "advanced_reporting", "custom_permissions",
                               "priority_support"]

PLANS = [
    # code, segment, name, monthly RM, features, clients, trainers, branches
    ("trainer_solo", "trainer", "Solo", 49, TRAINER_CORE, 10, 1, 1,
     "For trainers starting out: appointments, sessions and basic progress."),
    ("trainer_pro", "trainer", "Pro", 89, TRAINER_PRO, 30, 1, 1,
     "Photos, attendance and deeper progress analytics."),
    ("trainer_pro_plus", "trainer", "Pro Plus", 129, TRAINER_PRO_PLUS, 60, 1, 1,
     "Everything in Pro with advanced reporting, reminders and priority support."),
    ("gym_starter", "gym", "Gym Starter", 199, GYM_STARTER, 100, 3, 1,
     "Run a small gym: trainers, clients and appointments in one place."),
    ("gym_growth", "gym", "Gym Growth", 349, GYM_GROWTH, 300, 10, 1,
     "Attendance, analytics, membership tracking and automated notifications."),
    ("gym_enterprise", "gym", "Gym Enterprise", 599, GYM_ENTERPRISE, 1000, 25, 5,
     "Multiple branches, business reporting, custom permissions and priority support."),
]

SETTINGS = {
    "trial": {"enabled": True, "days": 14},
    "grace": {"days": 7},
    "retry": {"days_after_failure": [1, 3, 5]},
    "reminders": {"trial_days_before": [3, 1], "renewal_days_before": [3]},
    "retention": {"days_before_expiry": 30},
    "annual": {"months_charged": 10},
}

# Existing workspaces get the fullest plan of their kind for the trial so no
# feature they use today disappears.
LEGACY_TRIAL_PLAN = {"solo": "trainer_pro_plus", "gym": "gym_enterprise"}


def _id() -> str:
    return str(uuid.uuid4())


def _fk(table: str) -> sa.ForeignKey:
    return sa.ForeignKey(f"{table}.id")


def _ts(name: str, nullable: bool = False) -> sa.Column:
    return sa.Column(name, sa.DateTime(timezone=True), nullable=nullable)


def email_key(email: str) -> str:
    """Same rule as app.platform.billing.email_key."""
    local, _, domain = email.strip().lower().partition("@")
    local = local.split("+", 1)[0]
    if domain in ("gmail.com", "googlemail.com"):
        local, domain = local.replace(".", ""), "gmail.com"
    return hashlib.sha256(f"{local}@{domain}".encode()).hexdigest()


def _set_notification_kinds(kinds: tuple[str, ...]) -> None:
    check = "kind IN ({})".format(", ".join(f"'{k}'" for k in kinds))
    bind = op.get_bind()
    if bind.dialect.name == "postgresql":
        op.drop_constraint("ck_notifications_kind", "notifications", type_="check")
        op.create_check_constraint("ck_notifications_kind", "notifications", check)
        return
    # SQLite cannot alter a CHECK constraint; rebuild the table (nothing
    # references notifications, so the copy is safe).
    op.execute("ALTER TABLE notifications RENAME TO notifications_old")
    op.drop_index("ix_notifications_user_read", table_name="notifications_old")
    op.create_table(
        "notifications",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("user_id", sa.String(36), _fk("users"), nullable=False),
        sa.Column("workspace_id", sa.String(36), _fk("workspaces"), nullable=True),
        sa.Column("appointment_id", sa.String(36), _fk("appointments"), nullable=True),
        sa.Column("kind", sa.String(32), nullable=False),
        sa.Column("title", sa.String(120), nullable=False),
        sa.Column("body", sa.Text, nullable=False, server_default=""),
        _ts("read_at", True),
        _ts("created_at"),
        sa.CheckConstraint(check, name="ck_notifications_kind"),
    )
    op.execute("INSERT INTO notifications (id, user_id, workspace_id, appointment_id, kind, title, "
               "body, read_at, created_at) SELECT id, user_id, workspace_id, appointment_id, kind, "
               "title, body, read_at, created_at FROM notifications_old")
    op.drop_table("notifications_old")
    op.create_index("ix_notifications_user_read", "notifications", ["user_id", "read_at"])


def upgrade() -> None:
    op.add_column("workspaces", sa.Column("managers_see_billing", sa.Boolean(), nullable=False,
                                          server_default=sa.false()))
    _set_notification_kinds(NEW_KINDS)

    plans = op.create_table(
        "subscription_plans",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("code", sa.String(40), nullable=False, unique=True),
        sa.Column("segment", sa.String(10), nullable=False),
        sa.Column("name", sa.String(60), nullable=False),
        sa.Column("description", sa.Text, nullable=False, server_default=""),
        sa.Column("currency", sa.String(3), nullable=False, server_default="MYR"),
        sa.Column("monthly_price_cents", sa.Integer, nullable=False),
        sa.Column("annual_price_cents", sa.Integer, nullable=False),
        sa.Column("is_active", sa.Boolean, nullable=False, server_default=sa.true()),
        sa.Column("sort_order", sa.Integer, nullable=False, server_default="0"),
        _ts("created_at"), _ts("updated_at"),
        sa.CheckConstraint("segment IN ('trainer', 'gym')", name="ck_plans_segment"),
        sa.CheckConstraint("monthly_price_cents >= 0 AND annual_price_cents >= 0", name="ck_plans_price"),
    )
    features = op.create_table(
        "plan_features",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("plan_id", sa.String(36), _fk("subscription_plans"), nullable=False),
        sa.Column("feature_key", sa.String(40), nullable=False),
        sa.UniqueConstraint("plan_id", "feature_key", name="uq_plan_feature"),
    )
    op.create_index("ix_plan_features_plan_id", "plan_features", ["plan_id"])
    limits = op.create_table(
        "plan_limits",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("plan_id", sa.String(36), _fk("subscription_plans"), nullable=False),
        sa.Column("limit_key", sa.String(40), nullable=False),
        sa.Column("value", sa.Integer, nullable=True),
        sa.UniqueConstraint("plan_id", "limit_key", name="uq_plan_limit"),
        sa.CheckConstraint("value IS NULL OR value >= 0", name="ck_plan_limit_value"),
    )
    op.create_index("ix_plan_limits_plan_id", "plan_limits", ["plan_id"])
    settings = op.create_table(
        "billing_settings",
        sa.Column("key", sa.String(40), primary_key=True),
        sa.Column("value", sa.JSON, nullable=False),
        _ts("updated_at"),
        sa.Column("updated_by_user_id", sa.String(36), _fk("users"), nullable=True),
    )
    subs = op.create_table(
        "workspace_subscriptions",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("workspace_id", sa.String(36), _fk("workspaces"), nullable=False, unique=True),
        sa.Column("plan_id", sa.String(36), _fk("subscription_plans"), nullable=False),
        sa.Column("billing_interval", sa.String(5), nullable=False, server_default="month"),
        sa.Column("status", sa.String(12), nullable=False),
        _ts("trial_started_at", True), _ts("trial_ends_at", True),
        _ts("current_period_start", True), _ts("current_period_end", True),
        _ts("cancelled_at", True),
        sa.Column("cancel_reason", sa.String(300), nullable=False, server_default=""),
        _ts("past_due_since", True), _ts("grace_ends_at", True),
        sa.Column("retry_count", sa.Integer, nullable=False, server_default="0"),
        _ts("next_retry_at", True), _ts("suspended_at", True),
        sa.Column("suspended_reason", sa.String(300), nullable=False, server_default=""),
        _ts("expired_at", True),
        sa.Column("scheduled_plan_id", sa.String(36), _fk("subscription_plans"), nullable=True),
        sa.Column("scheduled_interval", sa.String(5), nullable=True),
        sa.Column("provider", sa.String(20), nullable=False, server_default=""),
        _ts("created_at"), _ts("updated_at"),
        sa.CheckConstraint("status IN ('trialing', 'active', 'past_due', 'suspended', 'cancelled', "
                           "'expired')", name="ck_subs_status"),
        sa.CheckConstraint("billing_interval IN ('month', 'year')", name="ck_subs_interval"),
    )
    op.create_index("ix_subs_status", "workspace_subscriptions", ["status"])
    claims = op.create_table(
        "trial_claims",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("email_key", sa.String(64), nullable=False),
        sa.Column("segment", sa.String(10), nullable=False),
        sa.Column("user_id", sa.String(36), _fk("users"), nullable=False),
        sa.Column("workspace_id", sa.String(36), _fk("workspaces"), nullable=False),
        _ts("created_at"),
        sa.UniqueConstraint("email_key", "segment", name="uq_trial_claim"),
    )
    op.create_table(
        "billing_customers",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("workspace_id", sa.String(36), _fk("workspaces"), nullable=False, unique=True),
        sa.Column("provider", sa.String(20), nullable=False),
        sa.Column("provider_customer_id", sa.String(120), nullable=False),
        sa.Column("payment_method_ref", sa.String(120), nullable=True),
        sa.Column("payment_method_label", sa.String(60), nullable=False, server_default=""),
        _ts("created_at"), _ts("updated_at"),
        sa.UniqueConstraint("provider", "provider_customer_id", name="uq_billing_customer_ref"),
    )
    op.create_table(
        "payment_transactions",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("workspace_id", sa.String(36), _fk("workspaces"), nullable=False),
        sa.Column("subscription_id", sa.String(36), _fk("workspace_subscriptions"), nullable=False),
        sa.Column("plan_id", sa.String(36), _fk("subscription_plans"), nullable=False),
        sa.Column("billing_interval", sa.String(5), nullable=False),
        sa.Column("kind", sa.String(14), nullable=False),
        sa.Column("amount_cents", sa.Integer, nullable=False),
        sa.Column("currency", sa.String(3), nullable=False, server_default="MYR"),
        sa.Column("status", sa.String(20), nullable=False, server_default="pending"),
        sa.Column("provider", sa.String(20), nullable=False),
        sa.Column("provider_ref", sa.String(120), nullable=True),
        sa.Column("provider_payment_ref", sa.String(120), nullable=True),
        sa.Column("checkout_url", sa.String(500), nullable=True),
        sa.Column("failure_reason", sa.String(300), nullable=False, server_default=""),
        sa.Column("refunded_cents", sa.Integer, nullable=False, server_default="0"),
        _ts("period_start", True), _ts("period_end", True),
        sa.Column("initiated_by_user_id", sa.String(36), _fk("users"), nullable=True),
        _ts("created_at"), _ts("updated_at"), _ts("completed_at", True),
        sa.CheckConstraint("kind IN ('initial', 'renewal', 'upgrade', 'reactivation')", name="ck_tx_kind"),
        sa.CheckConstraint("status IN ('pending', 'succeeded', 'failed', 'cancelled', 'refunded', "
                           "'partially_refunded')", name="ck_tx_status"),
        sa.CheckConstraint("amount_cents >= 0 AND refunded_cents >= 0", name="ck_tx_amounts"),
        sa.UniqueConstraint("provider", "provider_ref", name="uq_tx_provider_ref"),
    )
    op.create_index("ix_tx_workspace_created", "payment_transactions", ["workspace_id", "created_at"])
    op.create_index("ix_tx_status", "payment_transactions", ["status"])
    op.create_index("ix_payment_transactions_subscription_id", "payment_transactions",
                    ["subscription_id"])
    op.create_table(
        "invoices",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("number", sa.String(30), nullable=False, unique=True),
        sa.Column("workspace_id", sa.String(36), _fk("workspaces"), nullable=False),
        sa.Column("subscription_id", sa.String(36), _fk("workspace_subscriptions"), nullable=False),
        sa.Column("transaction_id", sa.String(36), _fk("payment_transactions"), nullable=False,
                  unique=True),
        sa.Column("status", sa.String(20), nullable=False, server_default="paid"),
        sa.Column("description", sa.String(200), nullable=False),
        sa.Column("plan_name", sa.String(60), nullable=False),
        sa.Column("amount_cents", sa.Integer, nullable=False),
        sa.Column("refunded_cents", sa.Integer, nullable=False, server_default="0"),
        sa.Column("currency", sa.String(3), nullable=False),
        _ts("period_start", True), _ts("period_end", True),
        sa.Column("billed_to_name", sa.String(120), nullable=False),
        sa.Column("billed_to_email", sa.String(320), nullable=False),
        sa.Column("workspace_name", sa.String(120), nullable=False),
        _ts("issued_at"),
    )
    op.create_index("ix_invoices_workspace_id", "invoices", ["workspace_id"])
    events = op.create_table(
        "subscription_events",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("subscription_id", sa.String(36), _fk("workspace_subscriptions"), nullable=False),
        sa.Column("workspace_id", sa.String(36), _fk("workspaces"), nullable=False),
        sa.Column("kind", sa.String(40), nullable=False),
        sa.Column("from_status", sa.String(12), nullable=True),
        sa.Column("to_status", sa.String(12), nullable=True),
        sa.Column("details", sa.JSON, nullable=False),
        sa.Column("actor_user_id", sa.String(36), _fk("users"), nullable=True),
        _ts("created_at"),
    )
    op.create_index("ix_sub_events_sub_created", "subscription_events", ["subscription_id", "created_at"])
    op.create_table(
        "payment_webhook_events",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("provider", sa.String(20), nullable=False),
        sa.Column("event_id", sa.String(120), nullable=False),
        sa.Column("event_type", sa.String(80), nullable=False),
        sa.Column("payload_sha256", sa.String(64), nullable=False),
        sa.Column("status", sa.String(12), nullable=False),
        sa.Column("detail", sa.String(300), nullable=False, server_default=""),
        _ts("received_at"),
        sa.UniqueConstraint("provider", "event_id", name="uq_webhook_event"),
    )

    # ------------------------------------------------------------ seed data
    now = datetime.now(timezone.utc)
    plan_ids: dict[str, str] = {}
    plan_rows, feature_rows, limit_rows = [], [], []
    months = SETTINGS["annual"]["months_charged"]
    for order, (code, segment, name, monthly, feats, clients, trainers, branches, desc) in enumerate(PLANS):
        plan_id = plan_ids[code] = _id()
        plan_rows.append({"id": plan_id, "code": code, "segment": segment, "name": name,
                          "description": desc, "currency": "MYR",
                          "monthly_price_cents": monthly * 100,
                          "annual_price_cents": monthly * 100 * months,
                          "is_active": True, "sort_order": order,
                          "created_at": now, "updated_at": now})
        feature_rows += [{"id": _id(), "plan_id": plan_id, "feature_key": f} for f in feats]
        limit_rows += [{"id": _id(), "plan_id": plan_id, "limit_key": k, "value": v}
                       for k, v in (("max_clients", clients), ("max_trainers", trainers),
                                    ("max_branches", branches))]
    op.bulk_insert(plans, plan_rows)
    op.bulk_insert(features, feature_rows)
    op.bulk_insert(limits, limit_rows)
    op.bulk_insert(settings, [{"key": k, "value": v, "updated_at": now, "updated_by_user_id": None}
                              for k, v in SETTINGS.items()])

    bind = op.get_bind()
    trial_end = now + timedelta(days=SETTINGS["trial"]["days"])
    existing = bind.execute(sa.text(
        "SELECT w.id, w.type, w.created_by_user_id, u.email FROM workspaces w "
        "JOIN users u ON u.id = w.created_by_user_id")).fetchall()
    sub_rows, event_rows, claim_rows, claimed = [], [], [], set()
    for workspace_id, type_, owner_id, email in existing:
        sub_id = _id()
        sub_rows.append({
            "id": sub_id, "workspace_id": workspace_id, "plan_id": plan_ids[LEGACY_TRIAL_PLAN[type_]],
            "billing_interval": "month", "status": "trialing", "trial_started_at": now,
            "trial_ends_at": trial_end, "current_period_start": now, "current_period_end": trial_end,
            "cancelled_at": None, "cancel_reason": "", "past_due_since": None, "grace_ends_at": None,
            "retry_count": 0, "next_retry_at": None, "suspended_at": None, "suspended_reason": "",
            "expired_at": None, "scheduled_plan_id": None, "scheduled_interval": None,
            "provider": "", "created_at": now, "updated_at": now})
        event_rows.append({"id": _id(), "subscription_id": sub_id, "workspace_id": workspace_id,
                           "kind": "trial_started", "from_status": None, "to_status": "trialing",
                           "details": {"reason": "existing workspace at billing launch"},
                           "actor_user_id": None, "created_at": now})
        segment = "trainer" if type_ == "solo" else "gym"
        key = (email_key(email), segment)
        if key not in claimed:
            claimed.add(key)
            claim_rows.append({"id": _id(), "email_key": key[0], "segment": segment,
                               "user_id": owner_id, "workspace_id": workspace_id, "created_at": now})
    if sub_rows:
        op.bulk_insert(subs, sub_rows)
        op.bulk_insert(events, event_rows)
        op.bulk_insert(claims, claim_rows)


def downgrade() -> None:
    for table in ("payment_webhook_events", "subscription_events", "invoices", "payment_transactions",
                  "billing_customers", "trial_claims", "workspace_subscriptions", "billing_settings",
                  "plan_limits", "plan_features", "subscription_plans"):
        op.drop_table(table)
    op.execute("DELETE FROM notifications WHERE kind IN ({})".format(
        ", ".join(f"'{k}'" for k in NEW_KINDS if k not in OLD_KINDS)))
    _set_notification_kinds(OLD_KINDS)
    op.execute("ALTER TABLE workspaces DROP COLUMN managers_see_billing")

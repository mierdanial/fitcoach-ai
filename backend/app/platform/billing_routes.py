"""HTTP routes for plans, workspace billing, payment webhooks and the
platform administrator's billing tools."""

from __future__ import annotations

from datetime import datetime

from fastapi import APIRouter, Depends, Query, Request
from fastapi.responses import HTMLResponse
from sqlalchemy import select
from sqlalchemy.orm import Session

from ..config import get_settings
from ..db import get_db
from ..models import (
    BillingCustomer,
    Invoice,
    PaymentTransaction,
    PaymentWebhookEvent,
    SubscriptionEvent,
    SubscriptionPlan,
    User,
    Workspace,
    WorkspaceSubscription,
    utcnow,
)
from . import billing, errors
from .payment_gateways import GatewayError, SandboxGateway, WebhookVerificationError, get_gateway
from .permissions import WorkspaceContext
from .schemas import (
    BillingAccessIn,
    CancelIn,
    CheckoutIn,
    PlanIn,
    PlanPatch,
    RefundIn,
    SandboxOutcomeIn,
    SuspendIn,
    TrialIn,
)
from .webhooks import process_event

router = APIRouter(tags=["billing"])


def _deps():
    from .routes import current_user, workspace_context
    return current_user, workspace_context


current_user, workspace_context = _deps()
WS = "/workspaces/{workspace_id}/billing"


def _iso(value: datetime | None) -> str | None:
    value = billing.as_utc(value)
    return value.isoformat() if value else None


# ------------------------------------------------------------- serialisers


def plan_out(plan: SubscriptionPlan) -> dict:
    features = billing.features_of(plan)
    return {
        "code": plan.code, "segment": plan.segment, "name": plan.name, "description": plan.description,
        "currency": plan.currency, "monthly_price_cents": plan.monthly_price_cents,
        "annual_price_cents": plan.annual_price_cents, "is_active": plan.is_active,
        "sort_order": plan.sort_order,
        "features": [{"key": key, "label": label, "available": available}
                     for key, (label, available) in billing.FEATURES.items() if key in features],
        "limits": billing.limits_of(plan),
    }


def tx_out(tx: PaymentTransaction) -> dict:
    return {
        "id": tx.id, "kind": tx.kind, "status": tx.status, "amount_cents": tx.amount_cents,
        "refunded_cents": tx.refunded_cents, "currency": tx.currency, "provider": tx.provider,
        "plan_code": tx.plan.code, "plan_name": tx.plan.name, "interval": tx.billing_interval,
        "checkout_url": tx.checkout_url if tx.status == "pending" else None,
        "failure_reason": tx.failure_reason, "period_start": _iso(tx.period_start),
        "period_end": _iso(tx.period_end), "created_at": _iso(tx.created_at),
        "completed_at": _iso(tx.completed_at),
    }


def invoice_out(inv: Invoice, detail: bool = False) -> dict:
    out = {
        "id": inv.id, "number": inv.number, "status": inv.status, "description": inv.description,
        "amount_cents": inv.amount_cents, "refunded_cents": inv.refunded_cents, "currency": inv.currency,
        "issued_at": _iso(inv.issued_at), "period_start": _iso(inv.period_start),
        "period_end": _iso(inv.period_end),
    }
    if detail:
        out.update({
            "seller": get_settings().billing_company_name, "billed_to_name": inv.billed_to_name,
            "billed_to_email": inv.billed_to_email, "workspace_name": inv.workspace_name,
            "plan_name": inv.plan_name, "transaction_id": inv.transaction_id,
            "lines": [{"description": inv.description, "amount_cents": inv.amount_cents}],
            "total_cents": inv.amount_cents, "paid_cents": inv.amount_cents,
        })
    return out


def entitlements_out(db: Session, workspace: Workspace, now: datetime) -> dict:
    ent = billing.entitlements(db, workspace, now)
    sub = billing.subscription_for(db, workspace.id)
    counts = billing.usage(db, workspace)
    return {
        "status": ent.status, "access": ent.access, "reason": ent.reason,
        "plan": {"code": ent.plan.code, "name": ent.plan.name} if ent.plan else None,
        "features": sorted(ent.features),
        "limits": ent.limits,
        "usage": counts,
        "over_limits": billing.over_limits(db, workspace, ent.plan) if ent.plan else [],
        "trial_ends_at": _iso(sub.trial_ends_at) if sub else None,
        "access_until": _iso(billing.access_until(sub)) if sub else None,
        "grace_ends_at": _iso(sub.grace_ends_at) if sub and sub.status == "past_due" else None,
    }


def subscription_out(db: Session, workspace: Workspace, user: User, now: datetime) -> dict:
    sub = billing.subscription_for(db, workspace.id)
    customer = db.scalar(select(BillingCustomer).where(BillingCustomer.workspace_id == workspace.id))
    segment = billing.segment_for(workspace)
    eligible, why_not = billing.trial_eligibility(db, user, segment)
    pending = None
    if sub is not None:
        tx = db.scalar(select(PaymentTransaction).where(
            PaymentTransaction.subscription_id == sub.id, PaymentTransaction.status == "pending"
        ).order_by(PaymentTransaction.created_at.desc()))
        pending = tx_out(tx) if tx else None
    out = {
        "workspace_id": workspace.id, "workspace_name": workspace.name, "segment": segment,
        "entitlements": entitlements_out(db, workspace, now),
        "trial": {**billing.get_setting(db, "trial"), "eligible": eligible and sub is None,
                  "reason": why_not},
        "payment_method": customer.payment_method_label if customer and customer.payment_method_ref else None,
        "provider": get_settings().billing_provider,
        "sandbox": get_settings().billing_provider == "sandbox",
        "pending_payment": pending,
        "managers_see_billing": workspace.managers_see_billing,
        "subscription": None,
    }
    if sub is not None:
        price = billing.price_for(sub.plan, sub.billing_interval)
        next_billing = None
        if sub.status == "active" and not sub.cancelled_at:
            next_billing = _iso(sub.current_period_end)
        elif sub.status == "trialing":
            next_billing = _iso(sub.trial_ends_at)
        scheduled = sub.scheduled_plan
        out["subscription"] = {
            "id": sub.id, "status": sub.status, "plan": plan_out(sub.plan), "interval": sub.billing_interval,
            "amount_cents": price, "currency": sub.plan.currency,
            "trial_started_at": _iso(sub.trial_started_at), "trial_ends_at": _iso(sub.trial_ends_at),
            "current_period_start": _iso(sub.current_period_start),
            "current_period_end": _iso(sub.current_period_end),
            "next_billing_at": next_billing,
            "next_billing_amount_cents": billing.price_for(scheduled or sub.plan,
                                                           sub.scheduled_interval or sub.billing_interval),
            "cancelled_at": _iso(sub.cancelled_at), "access_until": _iso(billing.access_until(sub)),
            "past_due_since": _iso(sub.past_due_since), "grace_ends_at": _iso(sub.grace_ends_at),
            "next_retry_at": _iso(sub.next_retry_at), "suspended_reason": sub.suspended_reason,
            "scheduled_change": {"plan_code": scheduled.code, "plan_name": scheduled.name,
                                 "interval": sub.scheduled_interval or sub.billing_interval,
                                 "effective_at": _iso(sub.current_period_end)} if scheduled else None,
        }
    return out


# ----------------------------------------------------------- permissions


def _can_view(ctx: WorkspaceContext) -> bool:
    if "owner" in ctx.roles:
        return True
    return (ctx.can("billing.view") and ctx.workspace.type == "gym"
            and bool(ctx.workspace.managers_see_billing))


def _require_view(ctx: WorkspaceContext) -> None:
    if not _can_view(ctx):
        raise errors.forbidden("Only the workspace owner can see billing.")


def _require_manage(ctx: WorkspaceContext) -> None:
    if not ctx.can("billing.manage"):
        raise errors.forbidden("Only the workspace owner can change the subscription.")


def _user(db: Session, ctx: WorkspaceContext) -> User:
    return db.get(User, ctx.user_id)


def _gateway_call(fn):
    try:
        return fn()
    except GatewayError as exc:
        raise errors.api_error(502, "payment_provider_error", str(exc)) from exc


# ------------------------------------------------------------- public


@router.get("/billing/plans")
def get_plans(segment: str | None = Query(default=None, pattern="^(trainer|gym)$"),
              user: User = Depends(current_user), db: Session = Depends(get_db)) -> dict:
    trial = billing.get_setting(db, "trial")
    eligibility = {}
    for seg in ("trainer", "gym"):
        ok, reason = billing.trial_eligibility(db, user, seg)
        eligibility[seg] = {"eligible": ok, "reason": reason}
    return {
        "plans": [plan_out(p) for p in billing.list_plans(db, segment)],
        "trial": {**trial, "eligibility": eligibility},
        "annual_months_charged": billing.get_setting(db, "annual")["months_charged"],
        "limits": billing.LIMITS,
    }


@router.get("/billing/return", response_class=HTMLResponse, include_in_schema=False)
def checkout_return(status: str = "success") -> str:
    """Landing page after the provider's hosted checkout. It confirms nothing:
    the app waits for the verified payment event."""
    message = ("Payment submitted. Return to FitCoach AI; your plan updates as soon as the "
               "payment is confirmed." if status == "success" else
               "Payment cancelled. Return to FitCoach AI to try again.")
    return f"<html><body style='font-family:sans-serif;padding:32px'><h2>FitCoach AI</h2><p>{message}</p></body></html>"


@router.post("/billing/webhooks/{provider}")
async def webhook(provider: str, request: Request, db: Session = Depends(get_db)) -> dict:
    body = await request.body()
    try:
        gateway = get_gateway(provider)
    except GatewayError as exc:
        raise errors.not_found("Unknown payment provider.") from exc
    try:
        result = process_event(db, gateway, _raw(dict(request.headers), body))
    except WebhookVerificationError as exc:
        raise errors.api_error(400, "invalid_signature", str(exc)) from exc
    return {"status": result}


def _raw(headers: dict, body: bytes):
    from .payment_gateways import RawEvent
    return RawEvent(headers=headers, body=body)


# ---------------------------------------------------------- workspace


@router.get("/workspaces/{workspace_id}/entitlements")
def get_entitlements(ctx: WorkspaceContext = Depends(workspace_context),
                     db: Session = Depends(get_db)) -> dict:
    if not ctx.can("entitlements.view"):
        raise errors.forbidden()
    return entitlements_out(db, ctx.workspace, utcnow())


@router.get(WS)
def get_billing(ctx: WorkspaceContext = Depends(workspace_context), db: Session = Depends(get_db)) -> dict:
    _require_view(ctx)
    out = subscription_out(db, ctx.workspace, _user(db, ctx), utcnow())
    out["can_manage"] = ctx.can("billing.manage")
    return out


@router.post(f"{WS}/trial", status_code=201)
def post_trial(body: TrialIn, ctx: WorkspaceContext = Depends(workspace_context),
               db: Session = Depends(get_db)) -> dict:
    _require_manage(ctx)
    user = _user(db, ctx)
    billing.start_trial(db, ctx.workspace, user, billing.plan_by_code(db, body.plan_code), body.interval)
    return subscription_out(db, ctx.workspace, user, utcnow())


@router.post(f"{WS}/checkout", status_code=201)
def post_checkout(body: CheckoutIn, ctx: WorkspaceContext = Depends(workspace_context),
                  db: Session = Depends(get_db)) -> dict:
    _require_manage(ctx)
    plan = billing.plan_by_code(db, body.plan_code)
    tx = _gateway_call(lambda: billing.begin_checkout(db, ctx.workspace, _user(db, ctx), plan, body.interval))
    return tx_out(tx)


@router.post(f"{WS}/change-plan")
def post_change_plan(body: CheckoutIn, ctx: WorkspaceContext = Depends(workspace_context),
                     db: Session = Depends(get_db)) -> dict:
    _require_manage(ctx)
    plan = billing.plan_by_code(db, body.plan_code)
    result = _gateway_call(lambda: billing.change_plan(db, ctx.workspace, _user(db, ctx), plan, body.interval))
    return {"effective": result["effective"], "over_limits": result["over_limits"],
            "transaction": tx_out(result["transaction"]) if result["transaction"] else None,
            "billing": subscription_out(db, ctx.workspace, _user(db, ctx), utcnow())}


@router.post(f"{WS}/cancel")
def post_cancel(body: CancelIn = CancelIn(), ctx: WorkspaceContext = Depends(workspace_context),
                db: Session = Depends(get_db)) -> dict:
    _require_manage(ctx)
    billing.cancel(db, ctx.workspace, _user(db, ctx), body.reason)
    return subscription_out(db, ctx.workspace, _user(db, ctx), utcnow())


@router.post(f"{WS}/resume")
def post_resume(ctx: WorkspaceContext = Depends(workspace_context), db: Session = Depends(get_db)) -> dict:
    _require_manage(ctx)
    billing.resume(db, ctx.workspace, _user(db, ctx))
    return subscription_out(db, ctx.workspace, _user(db, ctx), utcnow())


@router.put(f"{WS}/access")
def put_access(body: BillingAccessIn, ctx: WorkspaceContext = Depends(workspace_context),
               db: Session = Depends(get_db)) -> dict:
    _require_manage(ctx)
    if ctx.workspace.type != "gym":
        raise errors.invalid("gym_only", "Only gyms have managers.")
    ctx.workspace.managers_see_billing = body.managers_see_billing
    from .service import audit
    audit(db, _user(db, ctx), "billing.manager_access", "workspace", ctx.workspace.id, ctx.workspace.id,
          managers_see_billing=body.managers_see_billing)
    return {"managers_see_billing": ctx.workspace.managers_see_billing}


def _own_tx(db: Session, ctx: WorkspaceContext, tx_id: str) -> PaymentTransaction:
    tx = db.get(PaymentTransaction, tx_id)
    if tx is None or tx.workspace_id != ctx.workspace.id:
        raise errors.not_found("Payment not found.")
    return tx


@router.get(f"{WS}/transactions/{{tx_id}}")
def get_transaction(tx_id: str, ctx: WorkspaceContext = Depends(workspace_context),
                    db: Session = Depends(get_db)) -> dict:
    _require_view(ctx)
    return tx_out(_own_tx(db, ctx, tx_id))


@router.get(f"{WS}/payments")
def get_payments(ctx: WorkspaceContext = Depends(workspace_context), db: Session = Depends(get_db)) -> list[dict]:
    _require_view(ctx)
    rows = db.scalars(select(PaymentTransaction).where(
        PaymentTransaction.workspace_id == ctx.workspace.id).order_by(PaymentTransaction.created_at.desc()))
    return [tx_out(t) for t in rows]


@router.get(f"{WS}/invoices")
def get_invoices(ctx: WorkspaceContext = Depends(workspace_context), db: Session = Depends(get_db)) -> list[dict]:
    _require_view(ctx)
    rows = db.scalars(select(Invoice).where(Invoice.workspace_id == ctx.workspace.id)
                      .order_by(Invoice.issued_at.desc()))
    return [invoice_out(i) for i in rows]


@router.get(f"{WS}/invoices/{{invoice_id}}")
def get_invoice(invoice_id: str, ctx: WorkspaceContext = Depends(workspace_context),
                db: Session = Depends(get_db)) -> dict:
    _require_view(ctx)
    inv = db.get(Invoice, invoice_id)
    if inv is None or inv.workspace_id != ctx.workspace.id:
        raise errors.not_found("Invoice not found.")
    return invoice_out(inv, detail=True)


@router.get(f"{WS}/history")
def get_history(ctx: WorkspaceContext = Depends(workspace_context), db: Session = Depends(get_db)) -> list[dict]:
    _require_view(ctx)
    rows = db.scalars(select(SubscriptionEvent).where(SubscriptionEvent.workspace_id == ctx.workspace.id)
                      .order_by(SubscriptionEvent.created_at.desc()).limit(100))
    return [{"kind": e.kind, "from_status": e.from_status, "to_status": e.to_status, "details": e.details,
             "at": _iso(e.created_at)} for e in rows]


@router.post(f"{WS}/sandbox/{{tx_id}}/complete")
def post_sandbox_complete(tx_id: str, body: SandboxOutcomeIn,
                          ctx: WorkspaceContext = Depends(workspace_context),
                          db: Session = Depends(get_db)) -> dict:
    """Test checkout only. The outcome becomes a signed sandbox event that is
    verified and processed exactly like a real provider's webhook."""
    _require_manage(ctx)
    tx = _own_tx(db, ctx, tx_id)
    gateway = _gateway_call(lambda: get_gateway("sandbox"))
    if tx.provider != "sandbox" or not isinstance(gateway, SandboxGateway):
        raise errors.conflict("not_sandbox", "This payment is not a sandbox payment.")
    if tx.status != "pending":
        raise errors.conflict("payment_closed", f"This payment is already {tx.status}.")
    process_event(db, gateway, gateway.checkout_outcome(tx, body.outcome))
    db.refresh(tx)
    return tx_out(tx)


# --------------------------------------------------------------- admin


def platform_admin(user: User = Depends(current_user)) -> User:
    if not user.is_platform_admin:
        raise errors.not_found("Not found.")  # do not reveal that the area exists
    return user


@router.get("/admin/billing/overview")
def admin_overview(_: User = Depends(platform_admin), db: Session = Depends(get_db)) -> dict:
    return billing.platform_overview(db)


@router.get("/admin/plans")
def admin_plans(_: User = Depends(platform_admin), db: Session = Depends(get_db)) -> dict:
    return {"plans": [plan_out(p) for p in billing.list_plans(db, include_inactive=True)],
            "features": [{"key": k, "label": label, "available": available}
                         for k, (label, available) in billing.FEATURES.items()],
            "limits": billing.LIMITS}


@router.post("/admin/plans", status_code=201)
def admin_create_plan(body: PlanIn, admin: User = Depends(platform_admin), db: Session = Depends(get_db)) -> dict:
    return plan_out(billing.create_plan(db, admin, body.model_dump()))


@router.patch("/admin/plans/{code}")
def admin_update_plan(code: str, body: PlanPatch, admin: User = Depends(platform_admin),
                      db: Session = Depends(get_db)) -> dict:
    plan = billing.plan_by_code(db, code)
    return plan_out(billing.update_plan(db, admin, plan, body.model_dump(exclude_unset=True)))


@router.get("/admin/billing/settings")
def admin_settings(_: User = Depends(platform_admin), db: Session = Depends(get_db)) -> dict:
    return billing.all_settings(db)


@router.put("/admin/billing/settings")
def admin_update_settings(body: dict, admin: User = Depends(platform_admin),
                          db: Session = Depends(get_db)) -> dict:
    return billing.update_settings(db, admin, body)


def _admin_sub_out(db: Session, sub: WorkspaceSubscription) -> dict:
    ws = sub.workspace
    owner = (billing.owners(db, ws.id) or [None])[0]
    return {"id": sub.id, "workspace_id": ws.id, "workspace_name": ws.name, "segment": sub.plan.segment,
            "owner_name": owner.display_name if owner else "", "owner_email": owner.email if owner else "",
            "status": sub.status, "plan_code": sub.plan.code, "plan_name": sub.plan.name,
            "interval": sub.billing_interval, "amount_cents": billing.price_for(sub.plan, sub.billing_interval),
            "trial_ends_at": _iso(sub.trial_ends_at), "current_period_end": _iso(sub.current_period_end),
            "grace_ends_at": _iso(sub.grace_ends_at), "suspended_reason": sub.suspended_reason,
            "usage": billing.usage(db, ws), "created_at": _iso(sub.created_at)}


@router.get("/admin/subscriptions")
def admin_subscriptions(status: str | None = None, segment: str | None = None,
                        _: User = Depends(platform_admin), db: Session = Depends(get_db)) -> list[dict]:
    query = select(WorkspaceSubscription).order_by(WorkspaceSubscription.created_at.desc())
    if status:
        query = query.where(WorkspaceSubscription.status == status)
    rows = [s for s in db.scalars(query) if not segment or s.plan.segment == segment]
    return [_admin_sub_out(db, s) for s in rows]


def _sub(db: Session, sub_id: str) -> WorkspaceSubscription:
    sub = db.get(WorkspaceSubscription, sub_id)
    if sub is None:
        raise errors.not_found("Subscription not found.")
    return sub


@router.post("/admin/subscriptions/{sub_id}/suspend")
def admin_suspend(sub_id: str, body: SuspendIn, admin: User = Depends(platform_admin),
                  db: Session = Depends(get_db)) -> dict:
    return _admin_sub_out(db, billing.admin_suspend(db, admin, _sub(db, sub_id), body.reason))


@router.post("/admin/subscriptions/{sub_id}/reinstate")
def admin_reinstate(sub_id: str, admin: User = Depends(platform_admin), db: Session = Depends(get_db)) -> dict:
    return _admin_sub_out(db, billing.admin_reinstate(db, admin, _sub(db, sub_id)))


@router.get("/admin/transactions")
def admin_transactions(status: str | None = None, limit: int = Query(default=100, le=500),
                       _: User = Depends(platform_admin), db: Session = Depends(get_db)) -> list[dict]:
    query = select(PaymentTransaction).order_by(PaymentTransaction.created_at.desc()).limit(limit)
    if status:
        query = query.where(PaymentTransaction.status == status)
    out = []
    for tx in db.scalars(query):
        row = tx_out(tx)
        row["workspace_id"] = tx.workspace_id
        row["workspace_name"] = db.get(Workspace, tx.workspace_id).name
        out.append(row)
    return out


@router.post("/admin/transactions/{tx_id}/refund")
def admin_refund(tx_id: str, body: RefundIn = RefundIn(), admin: User = Depends(platform_admin),
                 db: Session = Depends(get_db)) -> dict:
    tx = db.get(PaymentTransaction, tx_id)
    if tx is None:
        raise errors.not_found("Payment not found.")
    _gateway_call(lambda: billing.request_refund(db, admin, tx, body.amount_cents))
    db.refresh(tx)
    return tx_out(tx)


@router.get("/admin/webhook-events")
def admin_webhooks(_: User = Depends(platform_admin), db: Session = Depends(get_db)) -> list[dict]:
    rows = db.scalars(select(PaymentWebhookEvent).order_by(PaymentWebhookEvent.received_at.desc()).limit(100))
    return [{"provider": e.provider, "event_id": e.event_id, "type": e.event_type, "status": e.status,
             "detail": e.detail, "received_at": _iso(e.received_at)} for e in rows]


@router.post("/admin/billing/run-cycle")
def admin_run_cycle(admin: User = Depends(platform_admin), db: Session = Depends(get_db)) -> dict:
    return billing.run_billing_cycle(db)

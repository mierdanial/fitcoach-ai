"""Verified, idempotent processing of payment provider events.

The only path by which a payment changes a subscription. A success message
shown in the app is never trusted: the provider's signed event is.

* Signature checked first (bad or stale signature -> rejected, nothing stored).
* Each event id is recorded once (unique key). A duplicate delivery is a
  no-op, and the record is written in the same database transaction as its
  effects, so a crash mid-way lets the provider's retry process it again.
* The amount and currency must match what we asked for before anything
  is activated.
"""

from __future__ import annotations

import hashlib
from datetime import datetime

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ..models import PaymentTransaction, PaymentWebhookEvent, utcnow
from . import billing
from .payment_gateways import GatewayEvent, PaymentGateway, RawEvent


def _find_transaction(db: Session, provider: str, event: GatewayEvent) -> PaymentTransaction | None:
    if event.transaction_id:
        tx = db.get(PaymentTransaction, event.transaction_id)
        if tx is not None and tx.provider == provider:
            return tx
    for column, value in ((PaymentTransaction.provider_ref, event.provider_ref),
                          (PaymentTransaction.provider_payment_ref, event.provider_payment_ref)):
        if value:
            tx = db.scalar(select(PaymentTransaction).where(PaymentTransaction.provider == provider,
                                                            column == value))
            if tx is not None:
                return tx
    return None


def process_event(db: Session, gateway: PaymentGateway, raw: RawEvent,
                  now: datetime | None = None) -> str:
    """Returns processed | duplicate | ignored | rejected. Raises
    WebhookVerificationError for events that are not authentic.

    `now` is the business time the effects are dated with (the billing cycle
    passes its own); signatures are always checked against the real clock."""
    event = gateway.verify_and_parse(raw.headers, raw.body, None)
    now = now or utcnow()
    record = PaymentWebhookEvent(provider=gateway.name, event_id=event.event_id, event_type=event.type,
                                 payload_sha256=hashlib.sha256(raw.body).hexdigest(), status="processing")
    try:
        with db.begin_nested():
            db.add(record)
            db.flush()
    except IntegrityError:
        return "duplicate"

    def finish(status: str, detail: str = "") -> str:
        record.status, record.detail = status, detail[:300]
        db.flush()
        return status

    if event.outcome == "ignored":
        return finish("ignored", "Event type not used.")
    tx = _find_transaction(db, gateway.name, event)
    if tx is None:
        return finish("ignored", "No matching transaction.")
    if event.outcome == "succeeded":
        if event.amount_cents is not None and event.amount_cents != tx.amount_cents:
            return finish("rejected", f"Amount {event.amount_cents} does not match {tx.amount_cents}.")
        if event.currency and event.currency.upper() != tx.currency:
            return finish("rejected", f"Currency {event.currency} does not match {tx.currency}.")
        if event.provider_payment_ref and not tx.provider_payment_ref:
            tx.provider_payment_ref = event.provider_payment_ref
        billing.payment_succeeded(db, tx, now, event.payment_method_ref, event.payment_method_label)
    elif event.outcome == "failed":
        billing.payment_failed(db, tx, now, event.failure_reason)
    elif event.outcome == "pending":
        billing.payment_pending(db, tx, event.provider_payment_ref)
    elif event.outcome == "refunded":
        billing.refund_recorded(db, tx, event.refunded_total_cents or 0, now)
    return finish("processed", f"{event.type} -> transaction {tx.id}")

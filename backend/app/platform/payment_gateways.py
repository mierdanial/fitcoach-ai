"""Payment gateway abstraction.

The billing code talks to a `PaymentGateway`; providers plug in behind it.

* `SandboxGateway` – built in, moves no money. It signs its events exactly
  like a real provider and they go through the same verification and
  idempotent processing, so the whole lifecycle can be exercised locally.
* `StripeGateway` – Stripe's REST API over httpx (no SDK dependency):
  Checkout for the first payment (card, optionally FPX), saved cards charged
  off-session for renewals, refunds, and `Stripe-Signature` verification.
  Refuses live keys unless live mode is explicitly enabled.

Never stored or handled here: card numbers, CVCs or bank credentials. The
provider's hosted page collects those; we keep only provider references.
"""

from __future__ import annotations

import hashlib
import hmac
import json
import secrets
import time
from dataclasses import dataclass
from urllib.parse import urlencode
from datetime import datetime

import httpx

from ..config import get_settings
from ..models import PaymentTransaction, utcnow

SIGNATURE_TOLERANCE_SECONDS = 300
SANDBOX_CARD_OK = "sbx_pm_card_ok"
SANDBOX_CARD_DECLINES_LATER = "sbx_pm_card_declines_renewals"


class GatewayError(Exception):
    """The provider refused or could not be reached."""


class WebhookVerificationError(Exception):
    """The event is not authentic (bad or stale signature, malformed body)."""


@dataclass
class RawEvent:
    headers: dict[str, str]
    body: bytes


@dataclass
class CheckoutResult:
    provider_ref: str
    checkout_url: str


@dataclass
class ChargeResult:
    provider_ref: str
    immediate_event: RawEvent | None = None


@dataclass
class GatewayEvent:
    """A provider event reduced to what billing needs."""
    event_id: str
    type: str
    outcome: str  # succeeded | failed | pending | refunded | ignored
    transaction_id: str | None = None
    provider_ref: str | None = None
    provider_payment_ref: str | None = None
    amount_cents: int | None = None
    currency: str | None = None
    payment_method_ref: str | None = None
    payment_method_label: str = ""
    failure_reason: str = ""
    refunded_total_cents: int | None = None


class PaymentGateway:
    name = ""
    supports_saved_methods = False
    supports_refunds = False

    def create_customer(self, *, workspace_id: str, name: str, email: str) -> str:
        raise NotImplementedError

    def create_checkout(self, *, tx: PaymentTransaction, customer_ref: str, description: str,
                        customer_email: str) -> CheckoutResult:
        raise NotImplementedError

    def charge_saved(self, *, tx: PaymentTransaction, customer_ref: str, payment_method_ref: str,
                     description: str) -> ChargeResult:
        raise NotImplementedError

    def refund(self, *, tx: PaymentTransaction, amount_cents: int) -> ChargeResult:
        raise NotImplementedError

    def verify_and_parse(self, headers: dict[str, str], body: bytes,
                         now: datetime | None = None) -> GatewayEvent:
        raise NotImplementedError


def _sign(secret: str, timestamp: int, body: bytes) -> str:
    return hmac.new(secret.encode(), f"{timestamp}.".encode() + body, hashlib.sha256).hexdigest()


def verify_timestamped_signature(header: str | None, body: bytes, secret: str,
                                 now: datetime | None = None) -> None:
    """`t=<unix>,v1=<hex>[,v1=...]` - the scheme Stripe documents; the sandbox
    uses the same one. Constant-time compare, replay window enforced."""
    if not secret:
        raise WebhookVerificationError("Webhook secret is not configured.")
    if not header:
        raise WebhookVerificationError("Missing signature header.")
    timestamp, signatures = None, []
    for part in header.split(","):
        key, _, value = part.strip().partition("=")
        if key == "t" and value.isdigit():
            timestamp = int(value)
        elif key == "v1":  # ignore other schemes (downgrade protection)
            signatures.append(value)
    if timestamp is None or not signatures:
        raise WebhookVerificationError("Malformed signature header.")
    expected = _sign(secret, timestamp, body)
    if not any(hmac.compare_digest(expected, s) for s in signatures):
        raise WebhookVerificationError("Signature does not match.")
    current = (now or utcnow()).timestamp()
    if abs(current - timestamp) > SIGNATURE_TOLERANCE_SECONDS:
        raise WebhookVerificationError("Signature timestamp is outside the allowed window.")


def _header(headers: dict[str, str], name: str) -> str | None:
    lowered = {k.lower(): v for k, v in headers.items()}
    return lowered.get(name.lower())


# ------------------------------------------------------------------ sandbox

_process_sandbox_secret = secrets.token_hex(32)


class SandboxGateway(PaymentGateway):
    """A test gateway with the same contract as a real one. Card outcomes
    are chosen on the sandbox checkout screen instead of by a bank."""

    name = "sandbox"
    supports_saved_methods = True
    supports_refunds = True

    def __init__(self, secret: str | None = None):
        self.secret = secret or get_settings().sandbox_webhook_secret or _process_sandbox_secret

    def create_customer(self, *, workspace_id: str, name: str, email: str) -> str:
        return f"sbx_cus_{secrets.token_hex(8)}"

    def create_checkout(self, *, tx, customer_ref, description, customer_email) -> CheckoutResult:
        ref = f"sbx_cs_{secrets.token_hex(10)}"
        return CheckoutResult(provider_ref=ref, checkout_url=f"sandbox://checkout/{ref}")

    def event(self, type_: str, data: dict, now: datetime | None = None) -> RawEvent:
        body = json.dumps({"id": f"sbx_evt_{secrets.token_hex(10)}", "type": type_, "data": data},
                          separators=(",", ":")).encode()
        timestamp = int((now or utcnow()).timestamp())
        return RawEvent(headers={"X-Sandbox-Signature": f"t={timestamp},v1={_sign(self.secret, timestamp, body)}"},
                        body=body)

    def checkout_outcome(self, tx: PaymentTransaction, outcome: str, now: datetime | None = None) -> RawEvent:
        """What the hosted checkout would report for the chosen test outcome."""
        base = {"transaction_id": tx.id, "provider_ref": tx.provider_ref, "amount_cents": tx.amount_cents,
                "currency": tx.currency}
        if outcome in ("succeed", "succeed_then_decline"):
            card = SANDBOX_CARD_OK if outcome == "succeed" else SANDBOX_CARD_DECLINES_LATER
            return self.event("payment.succeeded", {
                **base, "provider_payment_ref": f"sbx_pi_{secrets.token_hex(8)}",
                "payment_method_ref": card,
                "payment_method_label": "Test Visa ending 4242" if outcome == "succeed" else "Test card ending 0341",
            }, now)
        if outcome == "fail":
            return self.event("payment.failed", {**base, "failure_reason": "Card declined (sandbox test)."}, now)
        if outcome == "pending":
            return self.event("payment.pending", {**base, "provider_payment_ref": f"sbx_pi_{secrets.token_hex(8)}"}, now)
        raise ValueError(f"Unknown sandbox outcome: {outcome}")

    def charge_saved(self, *, tx, customer_ref, payment_method_ref, description) -> ChargeResult:
        ref = f"sbx_pi_{secrets.token_hex(8)}"
        base = {"transaction_id": tx.id, "provider_ref": ref, "provider_payment_ref": ref,
                "amount_cents": tx.amount_cents, "currency": tx.currency}
        if payment_method_ref == SANDBOX_CARD_OK:
            event = self.event("payment.succeeded", {**base, "payment_method_ref": payment_method_ref,
                                                     "payment_method_label": "Test Visa ending 4242"})
        else:
            event = self.event("payment.failed", {**base, "failure_reason": "Card declined (sandbox test)."})
        return ChargeResult(provider_ref=ref, immediate_event=event)

    def refund(self, *, tx, amount_cents) -> ChargeResult:
        event = self.event("payment.refunded", {
            "transaction_id": tx.id, "provider_payment_ref": tx.provider_payment_ref,
            "refunded_total_cents": tx.refunded_cents + amount_cents})
        return ChargeResult(provider_ref=f"sbx_re_{secrets.token_hex(8)}", immediate_event=event)

    def verify_and_parse(self, headers, body, now=None) -> GatewayEvent:
        verify_timestamped_signature(_header(headers, "X-Sandbox-Signature"), body, self.secret, now)
        try:
            payload = json.loads(body)
            data, type_ = payload["data"], payload["type"]
        except (ValueError, KeyError, TypeError) as exc:
            raise WebhookVerificationError("Malformed event body.") from exc
        outcome = {"payment.succeeded": "succeeded", "payment.failed": "failed",
                   "payment.pending": "pending", "payment.refunded": "refunded"}.get(type_, "ignored")
        return GatewayEvent(
            event_id=str(payload["id"]), type=type_, outcome=outcome,
            transaction_id=data.get("transaction_id"), provider_ref=data.get("provider_ref"),
            provider_payment_ref=data.get("provider_payment_ref"), amount_cents=data.get("amount_cents"),
            currency=data.get("currency"), payment_method_ref=data.get("payment_method_ref"),
            payment_method_label=data.get("payment_method_label") or "",
            failure_reason=data.get("failure_reason") or "",
            refunded_total_cents=data.get("refunded_total_cents"))


# ------------------------------------------------------------------ stripe


def _flatten(data: dict, prefix: str = "") -> list[tuple[str, str]]:
    """Stripe's form encoding: a[b][c]=v, lists as a[0]=v."""
    items: list[tuple[str, str]] = []
    for key, value in data.items():
        name = f"{prefix}[{key}]" if prefix else str(key)
        if isinstance(value, dict):
            items += _flatten(value, name)
        elif isinstance(value, list):
            for i, v in enumerate(value):
                items += _flatten(v, f"{name}[{i}]") if isinstance(v, dict) else [(f"{name}[{i}]", str(v))]
        elif value is not None:
            items.append((name, str(value).lower() if isinstance(value, bool) else str(value)))
    return items


class StripeGateway(PaymentGateway):
    """Stripe in test mode until live mode is approved.

    Malaysia: cards in MYR can be saved and charged again off-session;
    FPX is one-time only and cannot be used for recurring billing, so FPX
    customers receive a payment link at each renewal instead.
    """

    name = "stripe"
    supports_saved_methods = True
    supports_refunds = True

    def __init__(self, secret_key: str | None = None, webhook_secret: str | None = None,
                 client: httpx.Client | None = None):
        settings = get_settings()
        self.secret_key = secret_key if secret_key is not None else settings.stripe_secret_key
        self.webhook_secret = webhook_secret if webhook_secret is not None else settings.stripe_webhook_secret
        if self.secret_key.startswith(("sk_live_", "rk_live_")) and not settings.billing_live_mode:
            raise GatewayError("Live Stripe keys are refused while billing_live_mode is off.")
        self.methods = [m.strip() for m in settings.stripe_payment_methods.split(",") if m.strip()]
        self.return_url = settings.billing_return_url
        self._client = client or httpx.Client(base_url=settings.stripe_api_base, timeout=20.0)

    def _post(self, path: str, data: dict, idempotency_key: str | None = None) -> dict:
        if not self.secret_key:
            raise GatewayError("Stripe is not configured (STRIPE_SECRET_KEY is empty).")
        headers = {"Content-Type": "application/x-www-form-urlencoded"}
        if idempotency_key:
            headers["Idempotency-Key"] = idempotency_key
        try:
            response = self._client.post(path, content=urlencode(_flatten(data)),
                                         auth=(self.secret_key, ""), headers=headers)
        except httpx.HTTPError as exc:
            raise GatewayError(f"Could not reach Stripe: {exc}") from exc
        payload = response.json() if response.content else {}
        if response.status_code >= 400:
            error = payload.get("error", {})
            raise GatewayError(error.get("message") or f"Stripe error {response.status_code}")
        return payload

    def create_customer(self, *, workspace_id, name, email) -> str:
        return self._post("/v1/customers", {"name": name, "email": email,
                                            "metadata": {"workspace_id": workspace_id}},
                          idempotency_key=f"customer-{workspace_id}")["id"]

    def create_checkout(self, *, tx, customer_ref, description, customer_email) -> CheckoutResult:
        data = {
            "mode": "payment",
            "customer": customer_ref,
            "client_reference_id": tx.id,
            "payment_method_types": self.methods,
            "line_items": [{"quantity": 1, "price_data": {
                "currency": tx.currency.lower(), "unit_amount": tx.amount_cents,
                "product_data": {"name": description}}}],
            "metadata": {"transaction_id": tx.id},
            "payment_intent_data": {"metadata": {"transaction_id": tx.id}},
            "success_url": f"{self.return_url}?status=success&tx={tx.id}",
            "cancel_url": f"{self.return_url}?status=cancelled&tx={tx.id}",
        }
        if "card" in self.methods:  # save the card for renewals (FPX cannot be reused)
            data["payment_method_options"] = {"card": {"setup_future_usage": "off_session"}}
        session = self._post("/v1/checkout/sessions", data, idempotency_key=f"checkout-{tx.id}")
        return CheckoutResult(provider_ref=session["id"], checkout_url=session["url"])

    def charge_saved(self, *, tx, customer_ref, payment_method_ref, description) -> ChargeResult:
        try:
            intent = self._post("/v1/payment_intents", {
                "amount": tx.amount_cents, "currency": tx.currency.lower(), "customer": customer_ref,
                "payment_method": payment_method_ref, "off_session": True, "confirm": True,
                "description": description, "metadata": {"transaction_id": tx.id},
            }, idempotency_key=f"renewal-{tx.id}")
        except GatewayError:
            # A decline also arrives as payment_intent.payment_failed; the
            # transaction stays pending until that verified event lands.
            return ChargeResult(provider_ref=f"pending-{tx.id}")
        return ChargeResult(provider_ref=intent["id"])

    def refund(self, *, tx, amount_cents) -> ChargeResult:
        if not tx.provider_payment_ref:
            raise GatewayError("This payment has no Stripe PaymentIntent to refund.")
        refund = self._post("/v1/refunds", {"payment_intent": tx.provider_payment_ref, "amount": amount_cents,
                                            "metadata": {"transaction_id": tx.id}},
                            idempotency_key=f"refund-{tx.id}-{tx.refunded_cents + amount_cents}")
        return ChargeResult(provider_ref=refund["id"])

    def verify_and_parse(self, headers, body, now=None) -> GatewayEvent:
        verify_timestamped_signature(_header(headers, "Stripe-Signature"), body, self.webhook_secret, now)
        try:
            event = json.loads(body)
            obj, type_ = event["data"]["object"], event["type"]
        except (ValueError, KeyError, TypeError) as exc:
            raise WebhookVerificationError("Malformed event body.") from exc
        meta = obj.get("metadata") or {}
        base = dict(event_id=str(event["id"]), type=type_, transaction_id=meta.get("transaction_id"),
                    currency=(obj.get("currency") or "").upper() or None)
        if type_ in ("checkout.session.completed", "checkout.session.async_payment_succeeded"):
            paid = obj.get("payment_status") == "paid"
            return GatewayEvent(**base, outcome="succeeded" if paid else "pending",
                                provider_ref=obj.get("id"), provider_payment_ref=obj.get("payment_intent"),
                                amount_cents=obj.get("amount_total"))
        if type_ in ("checkout.session.async_payment_failed", "checkout.session.expired"):
            return GatewayEvent(**base, outcome="failed", provider_ref=obj.get("id"),
                                failure_reason="Checkout expired." if type_.endswith("expired")
                                else "The bank did not complete the payment.")
        if type_ == "payment_intent.succeeded":
            return GatewayEvent(**base, outcome="succeeded", provider_ref=obj.get("id"),
                                provider_payment_ref=obj.get("id"), amount_cents=obj.get("amount_received"),
                                payment_method_ref=obj.get("payment_method") if isinstance(
                                    obj.get("payment_method"), str) else None,
                                payment_method_label="Card")
        if type_ == "payment_intent.payment_failed":
            error = obj.get("last_payment_error") or {}
            return GatewayEvent(**base, outcome="failed", provider_ref=obj.get("id"),
                                provider_payment_ref=obj.get("id"),
                                failure_reason=error.get("message") or "The payment was declined.")
        if type_ == "charge.refunded":
            return GatewayEvent(**base, outcome="refunded", provider_payment_ref=obj.get("payment_intent"),
                                refunded_total_cents=obj.get("amount_refunded"))
        return GatewayEvent(**base, outcome="ignored")


# ------------------------------------------------------------------ registry

_overrides: dict[str, PaymentGateway] = {}


def active_provider() -> str:
    return get_settings().billing_provider


def get_gateway(name: str) -> PaymentGateway:
    if name in _overrides:
        return _overrides[name]
    if name == "sandbox":
        if not get_settings().billing_sandbox_enabled:
            raise GatewayError("The sandbox gateway is disabled.")
        return SandboxGateway()
    if name == "stripe":
        return StripeGateway()
    raise GatewayError(f"Unknown payment provider: {name}")


def use_gateway(gateway: PaymentGateway) -> None:
    """Swap a provider implementation (tests, or a future provider)."""
    _overrides[gateway.name] = gateway


def reset_gateways() -> None:
    _overrides.clear()


def unix_now() -> int:
    return int(time.time())

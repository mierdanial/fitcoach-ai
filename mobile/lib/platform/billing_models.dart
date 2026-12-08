// Models for plans, subscriptions, payments and invoices. Prices, limits and
// features always come from the server; nothing here hardcodes a plan.

String _str(Object? value) => value?.toString() ?? '';

int _int(Object? value) => value is num ? value.toInt() : int.tryParse(_str(value)) ?? 0;

int? _intOrNull(Object? value) =>
    value == null ? null : (value is num ? value.toInt() : int.tryParse(_str(value)));

DateTime? _dateOrNull(Object? value) =>
    value == null ? null : DateTime.tryParse(_str(value))?.toLocal();

Map<String, dynamic> _mapOf(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

List<Map<String, dynamic>> _listOf(Object? value) => [
      for (final item in value is List ? value : const []) _mapOf(item),
    ];

/// "RM49.00", or "RM49" when [compact] and there are no sen.
String formatMoney(int cents, {String currency = 'MYR', bool compact = false}) {
  final symbol = currency == 'MYR' ? 'RM' : '$currency ';
  final negative = cents < 0;
  final abs = cents.abs();
  final whole = abs ~/ 100;
  final sen = abs % 100;
  final grouped = whole.toString().replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  final amount = compact && sen == 0 ? grouped : '$grouped.${sen.toString().padLeft(2, '0')}';
  return '${negative ? '-' : ''}$symbol$amount';
}

String intervalLabel(String interval) => interval == 'year' ? 'year' : 'month';

String statusLabel(String status) => switch (status) {
      'trialing' => 'Free trial',
      'active' => 'Active',
      'past_due' => 'Past due',
      'suspended' => 'Suspended',
      'cancelled' => 'Cancelled',
      'expired' => 'Expired',
      'none' => 'No plan',
      _ => status,
    };

class PlanFeatureInfo {
  final String key;
  final String label;

  /// False for features the plan includes but the app does not offer yet.
  final bool available;

  const PlanFeatureInfo({required this.key, required this.label, required this.available});

  factory PlanFeatureInfo.fromJson(Map<String, dynamic> json) => PlanFeatureInfo(
        key: _str(json['key']),
        label: _str(json['label']),
        available: json['available'] != false,
      );
}

class BillingPlan {
  final String code;
  final String segment; // trainer | gym
  final String name;
  final String description;
  final String currency;
  final int monthlyPriceCents;
  final int annualPriceCents;
  final bool isActive;
  final int sortOrder;
  final List<PlanFeatureInfo> features;

  /// Limit key -> allowed count; null means unlimited.
  final Map<String, int?> limits;

  const BillingPlan({
    required this.code,
    required this.segment,
    required this.name,
    required this.description,
    required this.currency,
    required this.monthlyPriceCents,
    required this.annualPriceCents,
    required this.isActive,
    required this.sortOrder,
    required this.features,
    required this.limits,
  });

  factory BillingPlan.fromJson(Map<String, dynamic> json) => BillingPlan(
        code: _str(json['code']),
        segment: _str(json['segment']),
        name: _str(json['name']),
        description: _str(json['description']),
        currency: _str(json['currency']).isEmpty ? 'MYR' : _str(json['currency']),
        monthlyPriceCents: _int(json['monthly_price_cents']),
        annualPriceCents: _int(json['annual_price_cents']),
        isActive: json['is_active'] != false,
        sortOrder: _int(json['sort_order']),
        features: [for (final f in _listOf(json['features'])) PlanFeatureInfo.fromJson(f)],
        limits: {
          for (final e in _mapOf(json['limits']).entries) e.key: _intOrNull(e.value),
        },
      );

  int priceFor(String interval) => interval == 'year' ? annualPriceCents : monthlyPriceCents;

  bool hasFeature(String key) => features.any((f) => f.key == key);
}

class TrialEligibility {
  final bool eligible;
  final String? reason;

  const TrialEligibility(this.eligible, this.reason);
}

class PlanCatalog {
  final List<BillingPlan> plans;
  final bool trialEnabled;
  final int trialDays;
  final Map<String, TrialEligibility> eligibility; // by segment
  final int annualMonthsCharged;
  final Map<String, String> limitLabels;

  const PlanCatalog({
    required this.plans,
    required this.trialEnabled,
    required this.trialDays,
    required this.eligibility,
    required this.annualMonthsCharged,
    required this.limitLabels,
  });

  factory PlanCatalog.fromJson(Map<String, dynamic> json) {
    final trial = _mapOf(json['trial']);
    return PlanCatalog(
      plans: [for (final p in _listOf(json['plans'])) BillingPlan.fromJson(p)],
      trialEnabled: trial['enabled'] != false,
      trialDays: _int(trial['days']),
      eligibility: {
        for (final e in _mapOf(trial['eligibility']).entries)
          e.key: TrialEligibility(_mapOf(e.value)['eligible'] == true,
              _mapOf(e.value)['reason']?.toString()),
      },
      annualMonthsCharged: _int(json['annual_months_charged']),
      limitLabels: {for (final e in _mapOf(json['limits']).entries) e.key: _str(e.value)},
    );
  }
}

class OverLimit {
  final String limit;
  final String label;
  final int used;
  final int allowed;

  const OverLimit({required this.limit, required this.label, required this.used, required this.allowed});

  factory OverLimit.fromJson(Map<String, dynamic> json) => OverLimit(
        limit: _str(json['limit']),
        label: _str(json['label']),
        used: _int(json['used']),
        allowed: _int(json['allowed']),
      );
}

/// What the workspace may do right now, computed by the server.
class Entitlements {
  final String status; // subscription status or "none"
  final String access; // full | read_only | none
  final String? reason;
  final String? planCode;
  final String? planName;
  final Set<String> features;
  final Map<String, int?> limits;
  final Map<String, int> usage;
  final List<OverLimit> overLimits;
  final DateTime? trialEndsAt;
  final DateTime? accessUntil;
  final DateTime? graceEndsAt;

  const Entitlements({
    required this.status,
    required this.access,
    required this.reason,
    required this.planCode,
    required this.planName,
    required this.features,
    required this.limits,
    required this.usage,
    required this.overLimits,
    required this.trialEndsAt,
    required this.accessUntil,
    required this.graceEndsAt,
  });

  factory Entitlements.fromJson(Map<String, dynamic> json) {
    final plan = json['plan'] is Map ? _mapOf(json['plan']) : null;
    return Entitlements(
      status: _str(json['status']).isEmpty ? 'none' : _str(json['status']),
      access: _str(json['access']).isEmpty ? 'none' : _str(json['access']),
      reason: json['reason']?.toString(),
      planCode: plan?['code']?.toString(),
      planName: plan?['name']?.toString(),
      features: {for (final f in json['features'] as List? ?? const []) f.toString()},
      limits: {for (final e in _mapOf(json['limits']).entries) e.key: _intOrNull(e.value)},
      usage: {for (final e in _mapOf(json['usage']).entries) e.key: _int(e.value)},
      overLimits: [for (final o in _listOf(json['over_limits'])) OverLimit.fromJson(o)],
      trialEndsAt: _dateOrNull(json['trial_ends_at']),
      accessUntil: _dateOrNull(json['access_until']),
      graceEndsAt: _dateOrNull(json['grace_ends_at']),
    );
  }

  bool get fullAccess => access == 'full';
  bool get hasPlan => status != 'none';
}

class PaymentRecord {
  final String id;
  final String kind; // initial | renewal | upgrade | reactivation
  final String status; // pending | succeeded | failed | cancelled | refunded | partially_refunded
  final int amountCents;
  final int refundedCents;
  final String currency;
  final String provider;
  final String planCode;
  final String planName;
  final String interval;
  final String? checkoutUrl;
  final String? failureReason;
  final DateTime? periodStart;
  final DateTime? periodEnd;
  final DateTime? createdAt;
  final DateTime? completedAt;
  final String? workspaceId;
  final String? workspaceName;

  const PaymentRecord({
    required this.id,
    required this.kind,
    required this.status,
    required this.amountCents,
    required this.refundedCents,
    required this.currency,
    required this.provider,
    required this.planCode,
    required this.planName,
    required this.interval,
    required this.checkoutUrl,
    required this.failureReason,
    required this.periodStart,
    required this.periodEnd,
    required this.createdAt,
    required this.completedAt,
    this.workspaceId,
    this.workspaceName,
  });

  factory PaymentRecord.fromJson(Map<String, dynamic> json) => PaymentRecord(
        id: _str(json['id']),
        kind: _str(json['kind']),
        status: _str(json['status']),
        amountCents: _int(json['amount_cents']),
        refundedCents: _int(json['refunded_cents']),
        currency: _str(json['currency']).isEmpty ? 'MYR' : _str(json['currency']),
        provider: _str(json['provider']),
        planCode: _str(json['plan_code']),
        planName: _str(json['plan_name']),
        interval: _str(json['interval']),
        checkoutUrl: json['checkout_url']?.toString(),
        failureReason: json['failure_reason']?.toString(),
        periodStart: _dateOrNull(json['period_start']),
        periodEnd: _dateOrNull(json['period_end']),
        createdAt: _dateOrNull(json['created_at']),
        completedAt: _dateOrNull(json['completed_at']),
        workspaceId: json['workspace_id']?.toString(),
        workspaceName: json['workspace_name']?.toString(),
      );

  bool get isPending => status == 'pending';
  bool get isSucceeded => status == 'succeeded';
  bool get isFailed => status == 'failed' || status == 'cancelled';
  bool get isSandbox => provider == 'sandbox';

  String get kindLabel => switch (kind) {
        'initial' => 'Subscription',
        'renewal' => 'Renewal',
        'upgrade' => 'Upgrade',
        'reactivation' => 'Reactivation',
        _ => kind,
      };

  String get statusText => switch (status) {
        'pending' => 'Pending',
        'succeeded' => 'Paid',
        'failed' => 'Failed',
        'cancelled' => 'Cancelled',
        'refunded' => 'Refunded',
        'partially_refunded' => 'Partly refunded',
        _ => status,
      };
}

class InvoiceSummary {
  final String id;
  final String number;
  final String status;
  final String description;
  final int amountCents;
  final int refundedCents;
  final String currency;
  final DateTime? issuedAt;
  final DateTime? periodStart;
  final DateTime? periodEnd;

  // Detail only.
  final String seller;
  final String billedToName;
  final String billedToEmail;
  final String workspaceName;
  final String planName;

  const InvoiceSummary({
    required this.id,
    required this.number,
    required this.status,
    required this.description,
    required this.amountCents,
    required this.refundedCents,
    required this.currency,
    required this.issuedAt,
    required this.periodStart,
    required this.periodEnd,
    this.seller = '',
    this.billedToName = '',
    this.billedToEmail = '',
    this.workspaceName = '',
    this.planName = '',
  });

  factory InvoiceSummary.fromJson(Map<String, dynamic> json) => InvoiceSummary(
        id: _str(json['id']),
        number: _str(json['number']),
        status: _str(json['status']),
        description: _str(json['description']),
        amountCents: _int(json['amount_cents']),
        refundedCents: _int(json['refunded_cents']),
        currency: _str(json['currency']).isEmpty ? 'MYR' : _str(json['currency']),
        issuedAt: _dateOrNull(json['issued_at']),
        periodStart: _dateOrNull(json['period_start']),
        periodEnd: _dateOrNull(json['period_end']),
        seller: _str(json['seller']),
        billedToName: _str(json['billed_to_name']),
        billedToEmail: _str(json['billed_to_email']),
        workspaceName: _str(json['workspace_name']),
        planName: _str(json['plan_name']),
      );
}

class ScheduledChange {
  final String planCode;
  final String planName;
  final String interval;
  final DateTime? effectiveAt;

  const ScheduledChange({
    required this.planCode,
    required this.planName,
    required this.interval,
    required this.effectiveAt,
  });
}

class SubscriptionInfo {
  final String id;
  final String status;
  final BillingPlan plan;
  final String interval;
  final int amountCents;
  final String currency;
  final DateTime? trialStartedAt;
  final DateTime? trialEndsAt;
  final DateTime? currentPeriodStart;
  final DateTime? currentPeriodEnd;
  final DateTime? nextBillingAt;
  final int nextBillingAmountCents;
  final DateTime? cancelledAt;
  final DateTime? accessUntil;
  final DateTime? pastDueSince;
  final DateTime? graceEndsAt;
  final DateTime? nextRetryAt;
  final String? suspendedReason;
  final ScheduledChange? scheduledChange;

  const SubscriptionInfo({
    required this.id,
    required this.status,
    required this.plan,
    required this.interval,
    required this.amountCents,
    required this.currency,
    required this.trialStartedAt,
    required this.trialEndsAt,
    required this.currentPeriodStart,
    required this.currentPeriodEnd,
    required this.nextBillingAt,
    required this.nextBillingAmountCents,
    required this.cancelledAt,
    required this.accessUntil,
    required this.pastDueSince,
    required this.graceEndsAt,
    required this.nextRetryAt,
    required this.suspendedReason,
    required this.scheduledChange,
  });

  factory SubscriptionInfo.fromJson(Map<String, dynamic> json) {
    final change = json['scheduled_change'] is Map ? _mapOf(json['scheduled_change']) : null;
    return SubscriptionInfo(
      id: _str(json['id']),
      status: _str(json['status']),
      plan: BillingPlan.fromJson(_mapOf(json['plan'])),
      interval: _str(json['interval']),
      amountCents: _int(json['amount_cents']),
      currency: _str(json['currency']).isEmpty ? 'MYR' : _str(json['currency']),
      trialStartedAt: _dateOrNull(json['trial_started_at']),
      trialEndsAt: _dateOrNull(json['trial_ends_at']),
      currentPeriodStart: _dateOrNull(json['current_period_start']),
      currentPeriodEnd: _dateOrNull(json['current_period_end']),
      nextBillingAt: _dateOrNull(json['next_billing_at']),
      nextBillingAmountCents: _int(json['next_billing_amount_cents']),
      cancelledAt: _dateOrNull(json['cancelled_at']),
      accessUntil: _dateOrNull(json['access_until']),
      pastDueSince: _dateOrNull(json['past_due_since']),
      graceEndsAt: _dateOrNull(json['grace_ends_at']),
      nextRetryAt: _dateOrNull(json['next_retry_at']),
      suspendedReason: json['suspended_reason']?.toString(),
      scheduledChange: change == null
          ? null
          : ScheduledChange(
              planCode: _str(change['plan_code']),
              planName: _str(change['plan_name']),
              interval: _str(change['interval']),
              effectiveAt: _dateOrNull(change['effective_at']),
            ),
    );
  }

  bool get isTrial => status == 'trialing';
  bool get isCancelled => cancelledAt != null || status == 'cancelled';
}

/// Everything the billing screen shows for one workspace.
class BillingOverview {
  final String workspaceId;
  final String workspaceName;
  final String segment;
  final Entitlements entitlements;
  final bool trialEnabled;
  final int trialDays;
  final bool trialEligible;
  final String? trialReason;
  final String? paymentMethod;
  final String provider;
  final bool sandbox;
  final PaymentRecord? pendingPayment;
  final bool managersSeeBilling;
  final bool canManage;
  final SubscriptionInfo? subscription;

  const BillingOverview({
    required this.workspaceId,
    required this.workspaceName,
    required this.segment,
    required this.entitlements,
    required this.trialEnabled,
    required this.trialDays,
    required this.trialEligible,
    required this.trialReason,
    required this.paymentMethod,
    required this.provider,
    required this.sandbox,
    required this.pendingPayment,
    required this.managersSeeBilling,
    required this.canManage,
    required this.subscription,
  });

  factory BillingOverview.fromJson(Map<String, dynamic> json) {
    final trial = _mapOf(json['trial']);
    return BillingOverview(
      workspaceId: _str(json['workspace_id']),
      workspaceName: _str(json['workspace_name']),
      segment: _str(json['segment']),
      entitlements: Entitlements.fromJson(_mapOf(json['entitlements'])),
      trialEnabled: trial['enabled'] != false,
      trialDays: _int(trial['days']),
      trialEligible: trial['eligible'] == true,
      trialReason: trial['reason']?.toString(),
      paymentMethod: json['payment_method']?.toString(),
      provider: _str(json['provider']),
      sandbox: json['sandbox'] == true,
      pendingPayment:
          json['pending_payment'] is Map ? PaymentRecord.fromJson(_mapOf(json['pending_payment'])) : null,
      managersSeeBilling: json['managers_see_billing'] == true,
      canManage: json['can_manage'] == true,
      subscription:
          json['subscription'] is Map ? SubscriptionInfo.fromJson(_mapOf(json['subscription'])) : null,
    );
  }
}

class PlanChangeResult {
  final String effective; // now | period_end | after_payment
  final List<OverLimit> overLimits;
  final PaymentRecord? transaction;
  final BillingOverview billing;

  const PlanChangeResult({
    required this.effective,
    required this.overLimits,
    required this.transaction,
    required this.billing,
  });

  factory PlanChangeResult.fromJson(Map<String, dynamic> json) => PlanChangeResult(
        effective: _str(json['effective']),
        overLimits: [for (final o in _listOf(json['over_limits'])) OverLimit.fromJson(o)],
        transaction:
            json['transaction'] is Map ? PaymentRecord.fromJson(_mapOf(json['transaction'])) : null,
        billing: BillingOverview.fromJson(_mapOf(json['billing'])),
      );
}

class SubscriptionHistoryEntry {
  final String kind;
  final String? fromStatus;
  final String? toStatus;
  final Map<String, dynamic> details;
  final DateTime? at;

  const SubscriptionHistoryEntry({
    required this.kind,
    required this.fromStatus,
    required this.toStatus,
    required this.details,
    required this.at,
  });

  factory SubscriptionHistoryEntry.fromJson(Map<String, dynamic> json) => SubscriptionHistoryEntry(
        kind: _str(json['kind']),
        fromStatus: json['from_status']?.toString(),
        toStatus: json['to_status']?.toString(),
        details: _mapOf(json['details']),
        at: _dateOrNull(json['at']),
      );

  String get label => switch (kind) {
        'trial_started' => 'Free trial started',
        'created_for_checkout' => 'Subscription created',
        'checkout_started' => 'Checkout started',
        'payment_succeeded' => 'Payment received, plan active',
        'payment_failed' => 'Payment failed',
        'renewed' => 'Subscription renewed',
        'plan_changed' => 'Plan changed',
        'upgrade_started' => 'Upgrade started',
        'change_scheduled' => 'Plan change scheduled',
        'scheduled_change_cleared' => 'Scheduled change removed',
        'cancelled' => 'Cancelled',
        'resumed' => 'Cancellation withdrawn',
        'past_due' => 'Payment overdue',
        'suspended_for_non_payment' => 'Suspended for non-payment',
        'suspended_by_admin' => 'Suspended by CoachRing',
        'reinstated_by_admin' => 'Reinstated by CoachRing',
        'trial_ended' => 'Trial ended',
        'expired_after_suspension' => 'Expired after suspension',
        'expired_after_cancellation' => 'Expired after cancellation',
        'refunded' => 'Refund issued',
        _ => kind.replaceAll('_', ' '),
      };
}

// ------------------------------------------------------------------ admin

class AdminOverview {
  final int totalWorkspaces;
  final int workspacesWithoutSubscription;
  final int trainerSubscriptions;
  final int gymSubscriptions;
  final Map<String, int> byStatus;
  final int mrrCents;
  final int arrCents;
  final String currency;
  final List<Map<String, dynamic>> byPlan;
  final int paymentsSucceeded;
  final int paymentsFailed;
  final int paymentsPending;
  final int collectedCents;
  final int refundedCents;
  final int cancellations;
  final double? cancellationRate;
  final int totalUsers;
  final int newRegistrations30d;
  final List<AdminActivity> recentActivity;

  const AdminOverview({
    required this.totalWorkspaces,
    required this.workspacesWithoutSubscription,
    required this.trainerSubscriptions,
    required this.gymSubscriptions,
    required this.byStatus,
    required this.mrrCents,
    required this.arrCents,
    required this.currency,
    required this.byPlan,
    required this.paymentsSucceeded,
    required this.paymentsFailed,
    required this.paymentsPending,
    required this.collectedCents,
    required this.refundedCents,
    required this.cancellations,
    required this.cancellationRate,
    this.totalUsers = 0,
    this.newRegistrations30d = 0,
    this.recentActivity = const [],
  });

  factory AdminOverview.fromJson(Map<String, dynamic> json) {
    final payments = _mapOf(json['payments_30d']);
    final rate = json['cancellation_rate_30d'];
    return AdminOverview(
      totalWorkspaces: _int(json['total_workspaces']),
      workspacesWithoutSubscription: _int(json['workspaces_without_subscription']),
      trainerSubscriptions: _int(json['trainer_subscriptions']),
      gymSubscriptions: _int(json['gym_subscriptions']),
      byStatus: {for (final e in _mapOf(json['by_status']).entries) e.key: _int(e.value)},
      mrrCents: _int(json['mrr_cents']),
      arrCents: _int(json['arr_cents']),
      currency: _str(json['currency']).isEmpty ? 'MYR' : _str(json['currency']),
      byPlan: _listOf(json['by_plan']),
      paymentsSucceeded: _int(payments['succeeded']),
      paymentsFailed: _int(payments['failed']),
      paymentsPending: _int(payments['pending']),
      collectedCents: _int(payments['collected_cents']),
      refundedCents: _int(payments['refunded_cents']),
      cancellations: _int(json['cancellations_30d']),
      cancellationRate: rate is num ? rate.toDouble() : null,
      totalUsers: _int(json['total_users']),
      newRegistrations30d: _int(json['new_registrations_30d']),
      recentActivity: [
        for (final a in _listOf(json['recent_activity']))
          if (DateTime.tryParse(_str(a['at'])) case final at?)
            AdminActivity(_str(a['kind']), _str(a['text']), at.toLocal()),
      ],
    );
  }
}

/// A sign-up, new workspace or subscription change on the platform.
class AdminActivity {
  final String kind;
  final String text;
  final DateTime at;
  const AdminActivity(this.kind, this.text, this.at);
}

class AdminPlanCatalog {
  final List<BillingPlan> plans;
  final List<PlanFeatureInfo> features;
  final Map<String, String> limitLabels;

  const AdminPlanCatalog({required this.plans, required this.features, required this.limitLabels});

  factory AdminPlanCatalog.fromJson(Map<String, dynamic> json) => AdminPlanCatalog(
        plans: [for (final p in _listOf(json['plans'])) BillingPlan.fromJson(p)],
        features: [for (final f in _listOf(json['features'])) PlanFeatureInfo.fromJson(f)],
        limitLabels: {for (final e in _mapOf(json['limits']).entries) e.key: _str(e.value)},
      );
}

class AdminSubscription {
  final String id;
  final String workspaceId;
  final String workspaceName;
  final String segment;
  final String ownerName;
  final String ownerEmail;
  final String status;
  final String planCode;
  final String planName;
  final String interval;
  final int amountCents;
  final DateTime? trialEndsAt;
  final DateTime? currentPeriodEnd;
  final DateTime? graceEndsAt;
  final String? suspendedReason;
  final Map<String, int> usage;

  const AdminSubscription({
    required this.id,
    required this.workspaceId,
    required this.workspaceName,
    required this.segment,
    required this.ownerName,
    required this.ownerEmail,
    required this.status,
    required this.planCode,
    required this.planName,
    required this.interval,
    required this.amountCents,
    required this.trialEndsAt,
    required this.currentPeriodEnd,
    required this.graceEndsAt,
    required this.suspendedReason,
    required this.usage,
  });

  factory AdminSubscription.fromJson(Map<String, dynamic> json) => AdminSubscription(
        id: _str(json['id']),
        workspaceId: _str(json['workspace_id']),
        workspaceName: _str(json['workspace_name']),
        segment: _str(json['segment']),
        ownerName: _str(json['owner_name']),
        ownerEmail: _str(json['owner_email']),
        status: _str(json['status']),
        planCode: _str(json['plan_code']),
        planName: _str(json['plan_name']),
        interval: _str(json['interval']),
        amountCents: _int(json['amount_cents']),
        trialEndsAt: _dateOrNull(json['trial_ends_at']),
        currentPeriodEnd: _dateOrNull(json['current_period_end']),
        graceEndsAt: _dateOrNull(json['grace_ends_at']),
        suspendedReason: json['suspended_reason']?.toString(),
        usage: {for (final e in _mapOf(json['usage']).entries) e.key: _int(e.value)},
      );
}

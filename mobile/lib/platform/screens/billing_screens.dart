import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';
import '../billing_models.dart';
import '../platform_api.dart';
import '../platform_controller.dart';
import '../scheduling_models.dart' show shortDate;
import 'platform_ui.dart';

// ------------------------------------------------------------- providers

/// What the workspace may do now. Staff only; clients never call this.
final entitlementsProvider = FutureProvider.autoDispose.family<Entitlements, String>(
  (ref, workspaceId) => ref.read(platformApiProvider).entitlements(workspaceId),
  retry: (_, __) => null, // show the error; screens offer Try again
);

final billingProvider = FutureProvider.autoDispose.family<BillingOverview, String>(
  (ref, workspaceId) => ref.read(platformApiProvider).billing(workspaceId),
  retry: (_, __) => null, // show the error; screens offer Try again
);

/// Reload everything that depends on the workspace's subscription.
void refreshBilling(WidgetRef ref, String workspaceId) {
  ref.invalidate(entitlementsProvider(workspaceId));
  ref.invalidate(billingProvider(workspaceId));
}

String _date(DateTime? value) => value == null ? '—' : shortDate(value);

String _dateYear(DateTime? value) =>
    value == null ? '—' : '${shortDate(value)} ${value.year}';

int _daysLeft(DateTime? until) {
  if (until == null) return 0;
  final diff = until.difference(DateTime.now());
  return diff.isNegative ? 0 : (diff.inMinutes / 1440).ceil();
}

String _days(int n) => n == 1 ? '1 day' : '$n days';

String _limitText(int? value) => value == null ? 'Unlimited' : '$value';

Color _statusColor(String status) => switch (status) {
      'active' => FitCoachColors.success,
      'trialing' => FitCoachColors.accent,
      'past_due' => FitCoachColors.warning,
      'cancelled' => FitCoachColors.warning,
      'suspended' || 'expired' => FitCoachColors.danger,
      _ => FitCoachColors.textMuted,
    };

Color _paymentColor(String status) => switch (status) {
      'succeeded' => FitCoachColors.success,
      'pending' => FitCoachColors.warning,
      'refunded' || 'partially_refunded' => FitCoachColors.accent,
      _ => FitCoachColors.danger,
    };

// ---------------------------------------------------- plan-issue dialog

/// Workspace on screen, worked out the same way as [RoleGate].
String? _currentWorkspaceId(BuildContext context) {
  try {
    final container = ProviderScope.containerOf(context, listen: false);
    final me = container.read(platformProvider).value;
    if (me == null) return null;
    final selected = container.read(selectedWorkspaceProvider);
    return selected != null && me.rolesIn(selected).isNotEmpty ? selected : me.homeWorkspaceId;
  } catch (_) {
    return null;
  }
}

/// Shown when the server refuses an action because of the plan: a limit,
/// a feature or an inactive subscription. Owners get a way to fix it.
Future<void> showPlanIssueDialog(BuildContext context, PlatformApiException error) async {
  final workspaceId = error.upgrade ? _currentWorkspaceId(context) : null;
  final (icon, title) = switch (error.code) {
    'plan_limit_reached' => (Icons.group_add_outlined, 'Plan limit reached'),
    'feature_not_in_plan' => (Icons.lock_outline, 'Not included in your plan'),
    'subscription_required' => (Icons.workspace_premium_outlined, 'Choose a plan'),
    _ => (Icons.pause_circle_outline, 'Subscription not active'),
  };
  final open = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      icon: Icon(icon, color: FitCoachColors.warning),
      title: Text(title),
      content: Text(error.message),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(workspaceId == null ? 'OK' : 'Not now')),
        if (workspaceId != null)
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(error.code == 'plan_limit_reached' || error.code == 'feature_not_in_plan'
                ? 'View plans'
                : 'Open billing'),
          ),
      ],
    ),
  );
  if (open == true && workspaceId != null && context.mounted) {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => BillingScreen(workspaceId: workspaceId),
    ));
  }
}

// ------------------------------------------------------ status notices

class BillingNotice {
  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final String? action; // label for the owner's call to action

  const BillingNotice(this.icon, this.color, this.title, this.body, {this.action});
}

/// The one message that matters most about a workspace's subscription, or
/// null when everything is fine. [isOwner] chooses the wording.
BillingNotice? billingNotice(Entitlements ent, {required bool isOwner}) {
  final contact = isOwner ? '' : ' Please contact the workspace owner.';
  if (ent.status == 'none') {
    return BillingNotice(Icons.workspace_premium_outlined, FitCoachColors.accent, 'Choose a plan',
        isOwner
            ? 'Start a free trial or subscribe to begin adding clients.'
            : 'This workspace has no plan yet, so changes are paused.$contact',
        action: 'View plans');
  }
  if (!ent.fullAccess) {
    final why = switch (ent.reason) {
      'trial_ended' => 'Your free trial has ended.',
      'grace_ended' || 'suspended' => 'The subscription is suspended because a payment was not made.',
      'cancelled' => 'The subscription was cancelled and has ended.',
      _ => 'The subscription has expired.',
    };
    return BillingNotice(Icons.pause_circle_outline, FitCoachColors.danger, 'Workspace is read-only',
        '$why Your data is kept and can still be viewed, but changes are paused.$contact',
        action: isOwner ? 'Reactivate' : null);
  }
  if (ent.status == 'past_due') {
    final left = _daysLeft(ent.graceEndsAt);
    return BillingNotice(Icons.credit_card_off_outlined, FitCoachColors.warning, 'Payment failed',
        isOwner
            ? 'We could not renew your subscription. Update your payment within ${_days(left)} '
                'to avoid suspension.'
            : 'There is a billing problem with this workspace.$contact',
        action: isOwner ? 'Pay now' : null);
  }
  if (ent.status == 'trialing') {
    final left = _daysLeft(ent.trialEndsAt);
    if (left <= 3 && isOwner) {
      return BillingNotice(Icons.timer_outlined, FitCoachColors.warning,
          left <= 1 ? 'Trial ends ${left == 0 ? 'today' : 'tomorrow'}' : 'Trial ends in ${_days(left)}',
          'Subscribe to keep adding clients and recording sessions without interruption.',
          action: 'Subscribe');
    }
    return null;
  }
  if (ent.status == 'cancelled' && isOwner) {
    return BillingNotice(Icons.event_busy_outlined, FitCoachColors.warning, 'Subscription cancelled',
        'Full access continues until ${_dateYear(ent.accessUntil)}. Nothing is deleted.',
        action: 'Resume');
  }
  return null;
}

class BillingNoticeCard extends StatelessWidget {
  final BillingNotice notice;
  final VoidCallback? onAction;

  const BillingNoticeCard({super.key, required this.notice, this.onAction});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: BoxDecoration(
          color: notice.color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: notice.color.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            Icon(notice.icon, color: notice.color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(notice.title,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(color: notice.color)),
                  const SizedBox(height: 2),
                  Text(notice.body, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            if (onAction != null && notice.action != null)
              TextButton(onPressed: onAction, child: Text(notice.action!)),
          ],
        ),
      );
}

/// Compact banner for the business shell. Silent while loading or if the
/// entitlements cannot be read, so billing problems never block the app.
class WorkspaceBillingBanner extends ConsumerWidget {
  final String workspaceId;
  final bool isOwner;

  const WorkspaceBillingBanner({super.key, required this.workspaceId, required this.isOwner});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ent = ref.watch(entitlementsProvider(workspaceId)).value;
    if (ent == null) return const SizedBox.shrink();
    final notice = billingNotice(ent, isOwner: isOwner);
    if (notice == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: BillingNoticeCard(
        notice: notice,
        onAction: isOwner
            ? () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => BillingScreen(workspaceId: workspaceId),
                ))
            : null,
      ),
    );
  }
}

// ------------------------------------------------------- plan picker

/// Choose a plan: compare plans, start a trial, subscribe or switch.
class PlanPickerScreen extends ConsumerStatefulWidget {
  final String workspaceId;

  /// First visit after creating the workspace: no back button, a welcome
  /// heading, and the shared drawer so the user can still switch or sign out.
  final Widget? drawer;

  const PlanPickerScreen({super.key, required this.workspaceId, this.drawer});

  @override
  ConsumerState<PlanPickerScreen> createState() => _PlanPickerScreenState();
}

class _PlanPickerScreenState extends ConsumerState<PlanPickerScreen> {
  PlanCatalog? _catalog;
  BillingOverview? _billing;
  Object? _error;
  String _interval = 'month';
  String? _busyPlan;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final api = ref.read(platformApiProvider);
      final billing = await api.billing(widget.workspaceId);
      final catalog = await api.plans(segment: billing.segment);
      if (!mounted) return;
      setState(() {
        _billing = billing;
        _catalog = catalog;
        _interval = billing.subscription?.interval ?? _interval;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  SubscriptionInfo? get _sub => _billing?.subscription;

  bool get _trialOpen =>
      _sub == null && _billing!.trialEnabled && _billing!.trialEligible && _catalog!.trialEnabled;

  /// Plans can be switched in place while a trial or paid period is running.
  bool get _canSwitch {
    final sub = _sub;
    if (sub == null || !_billing!.entitlements.fullAccess) return false;
    return sub.status == 'trialing' || sub.status == 'active';
  }

  Future<void> _startTrial(BillingPlan plan) async {
    setState(() => _busyPlan = plan.code);
    final ok = await runGuarded(context, () async {
      await ref.read(platformApiProvider).startTrial(widget.workspaceId, plan.code, _interval);
    });
    if (!mounted) return;
    setState(() => _busyPlan = null);
    if (ok) {
      refreshBilling(ref, widget.workspaceId);
      showMessage(context,
          'Your ${_catalog!.trialDays}-day free trial of ${plan.name} has started. No payment needed until it ends.');
      if (Navigator.of(context).canPop()) Navigator.of(context).pop(true);
    }
  }

  Future<void> _subscribe(BillingPlan plan) async {
    setState(() => _busyPlan = plan.code);
    PaymentRecord? payment;
    await runGuarded(context, () async {
      payment = await ref.read(platformApiProvider).checkout(widget.workspaceId, plan.code, _interval);
    });
    if (!mounted) return;
    setState(() => _busyPlan = null);
    if (payment == null) return;
    final paid = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => CheckoutScreen(workspaceId: widget.workspaceId, payment: payment!),
    ));
    if (!mounted) return;
    refreshBilling(ref, widget.workspaceId);
    if (paid == true && Navigator.of(context).canPop()) {
      Navigator.of(context).pop(true);
    } else {
      _load();
    }
  }

  Future<void> _switch(BillingPlan plan) async {
    final sub = _sub!;
    final newPrice = plan.priceFor(_interval);
    final upgrade = _interval == sub.interval && newPrice > sub.amountCents;
    final String explain;
    if (sub.isTrial) {
      explain = 'Your trial continues on ${plan.name}. You will not be charged until you subscribe.';
    } else if (upgrade) {
      explain = 'You pay the difference for the rest of this billing period now, then '
          '${formatMoney(newPrice)} per ${intervalLabel(_interval)} from ${_date(sub.currentPeriodEnd)}.';
    } else {
      explain = 'The change takes effect on ${_date(sub.currentPeriodEnd)}, when your current period ends. '
          'Until then you keep ${sub.plan.name}.';
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Switch to ${plan.name}?'),
        content: Text(explain),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Back')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Switch plan')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busyPlan = plan.code);
    PlanChangeResult? result;
    await runGuarded(context, () async {
      result = await ref.read(platformApiProvider).changePlan(widget.workspaceId, plan.code, _interval);
    });
    if (!mounted) return;
    setState(() => _busyPlan = null);
    final change = result;
    if (change == null) return;
    refreshBilling(ref, widget.workspaceId);
    if (change.transaction != null) {
      await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => CheckoutScreen(workspaceId: widget.workspaceId, payment: change.transaction!),
      ));
      if (!mounted) return;
      refreshBilling(ref, widget.workspaceId);
    } else {
      showMessage(
          context,
          change.effective == 'period_end'
              ? '${plan.name} starts on ${_date(change.billing.subscription?.currentPeriodEnd)}.'
              : 'You are now on ${plan.name}.');
    }
    if (change.overLimits.isNotEmpty && mounted) {
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          icon: const Icon(Icons.info_outline, color: FitCoachColors.warning),
          title: const Text('Over the new plan\'s limits'),
          content: Text([
            for (final o in change.overLimits) '${o.label}: ${o.used} in use, ${o.allowed} allowed.',
            '',
            'Nothing is deleted. Existing clients and trainers stay, but you cannot add more until '
                'you are under the limit or choose a larger plan.',
          ].join('\n')),
          actions: [FilledButton(onPressed: () => Navigator.pop(dialog), child: const Text('OK'))],
        ),
      );
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final catalog = _catalog;
    final billing = _billing;
    final first = widget.drawer != null;
    return PlatformPage(
      title: first ? 'Choose your plan' : 'Plans',
      drawer: widget.drawer,
      showBack: !first,
      children: [
        if (_error != null)
          PlatformMessage(
            icon: Icons.cloud_off_outlined,
            title: 'Plans could not be loaded',
            body: '$_error',
            actionLabel: 'Try again',
            onAction: _load,
          )
        else if (catalog == null || billing == null)
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          FcHeading(
            first ? 'Welcome to FitCoach AI' : 'Plans for ${billing.workspaceName}',
            subtitle: billing.segment == 'gym'
                ? 'Gym plans include the trainers and clients shown. Clients never pay.'
                : 'Plans for independent trainers. Clients never pay.',
          ),
          if (!billing.canManage)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: BillingNoticeCard(
                notice: BillingNotice(Icons.lock_outline, FitCoachColors.textMuted, 'View only',
                    'Only the workspace owner can change the plan.'),
              ),
            ),
          if (_trialOpen)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: BillingNoticeCard(
                notice: BillingNotice(Icons.celebration_outlined, FitCoachColors.success,
                    '${catalog.trialDays}-day free trial',
                    'Try any plan free for ${catalog.trialDays} days. No card needed to start.'),
              ),
            )
          else if (_sub == null && billing.trialReason != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: BillingNoticeCard(
                notice: BillingNotice(Icons.info_outline, FitCoachColors.textMuted, 'Free trial not available',
                    billing.trialReason!),
              ),
            ),
          if (_sub?.status == 'past_due')
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: BillingNoticeCard(
                notice: BillingNotice(Icons.credit_card_off_outlined, FitCoachColors.warning,
                    'Settle the overdue payment first',
                    'Pay the outstanding renewal from Billing, then you can change plan.'),
              ),
            ),
          Center(
            child: SegmentedButton<String>(
              segments: [
                const ButtonSegment(value: 'month', label: Text('Monthly')),
                ButtonSegment(
                    value: 'year',
                    label: Text(catalog.annualMonthsCharged < 12
                        ? 'Annual · ${12 - catalog.annualMonthsCharged} months free'
                        : 'Annual')),
              ],
              selected: {_interval},
              onSelectionChanged: (value) => setState(() => _interval = value.first),
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth >= 660 ? catalog.plans.length.clamp(1, 3) : 1;
            const gap = 12.0;
            final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final plan in catalog.plans)
                  SizedBox(width: width, child: _planCard(plan, catalog, billing)),
              ],
            );
          }),
          const SizedBox(height: 24),
          FcHeading('Compare plans', subtitle: 'Prices in ${catalog.plans.firstOrNull?.currency ?? 'MYR'}.'),
          _ComparisonTable(plans: catalog.plans, catalog: catalog, interval: _interval),
          const SizedBox(height: 12),
          Text(
            'Prices include no hidden fees. Monthly plans renew every month and annual plans every year '
            'until cancelled. Cancelling keeps access until the end of the paid period; your data is never '
            'deleted when a plan ends.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }

  Widget _planCard(BillingPlan plan, PlanCatalog catalog, BillingOverview billing) {
    final theme = Theme.of(context).textTheme;
    final sub = _sub;
    final isCurrent = sub != null && sub.plan.code == plan.code;
    final sameInterval = sub != null && sub.interval == _interval;
    final busy = _busyPlan == plan.code;
    final price = plan.priceFor(_interval);
    final monthlyEquivalent = _interval == 'year' ? (price / 12).round() : null;

    final actions = <Widget>[];
    if (billing.canManage) {
      if (sub == null) {
        if (_trialOpen) {
          actions.add(FcPrimaryButton(
            label: 'Start free trial',
            loading: busy,
            onPressed: _busyPlan == null ? () => _startTrial(plan) : null,
          ));
          actions.add(TextButton(
            onPressed: _busyPlan == null ? () => _subscribe(plan) : null,
            child: const Text('Pay now instead'),
          ));
        } else {
          actions.add(FcPrimaryButton(
            label: 'Subscribe',
            loading: busy,
            onPressed: _busyPlan == null ? () => _subscribe(plan) : null,
          ));
        }
      } else if (_canSwitch) {
        if (isCurrent && sameInterval && sub.scheduledChange == null) {
          actions.add(const OutlinedButton(onPressed: null, child: Text('Current plan')));
        } else if (isCurrent && sameInterval) {
          actions.add(OutlinedButton(
            onPressed: _busyPlan == null ? () => _switch(plan) : null,
            child: const Text('Keep this plan'),
          ));
        } else {
          actions.add(FcPrimaryButton(
            label: isCurrent ? 'Switch to ${_interval == 'year' ? 'annual' : 'monthly'}' : 'Switch to ${plan.name}',
            loading: busy,
            onPressed: _busyPlan == null ? () => _switch(plan) : null,
          ));
        }
        if (sub.isTrial) {
          actions.add(TextButton(
            onPressed: _busyPlan == null ? () => _subscribe(plan) : null,
            child: const Text('Subscribe now'),
          ));
        }
      } else if (sub.status == 'past_due' || (sub.status == 'cancelled' && billing.entitlements.fullAccess)) {
        actions.add(OutlinedButton(
          onPressed: null,
          child: Text(isCurrent ? 'Current plan' : 'Unavailable right now'),
        ));
      } else {
        actions.add(FcPrimaryButton(
          label: isCurrent ? 'Reactivate' : 'Subscribe',
          loading: busy,
          onPressed: _busyPlan == null ? () => _subscribe(plan) : null,
        ));
      }
    }

    return FcCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(plan.name, style: theme.titleMedium)),
              if (isCurrent) StatusPill(statusLabel(sub.status), color: _statusColor(sub.status)),
            ],
          ),
          const SizedBox(height: 8),
          Text.rich(TextSpan(children: [
            TextSpan(
                text: formatMoney(price, currency: plan.currency, compact: true),
                style: theme.headlineSmall?.copyWith(color: FitCoachColors.textPrimary)),
            TextSpan(text: ' / ${intervalLabel(_interval)}', style: theme.bodySmall),
          ])),
          if (monthlyEquivalent != null)
            Text('${formatMoney(monthlyEquivalent, currency: plan.currency)} a month, billed yearly',
                style: theme.bodySmall),
          if (plan.description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(plan.description, style: theme.bodyMedium),
          ],
          const SizedBox(height: 12),
          for (final entry in plan.limits.entries)
            if (entry.key != 'max_branches' || (entry.value ?? 2) > 1)
              _line(Icons.people_outline,
                  '${_limitText(entry.value)} ${(catalog.limitLabels[entry.key] ?? entry.key).toLowerCase()}'),
          for (final feature in plan.features)
            _line(feature.available ? Icons.check_circle_outline : Icons.schedule,
                feature.available ? feature.label : '${feature.label} (coming soon)',
                muted: !feature.available),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 14),
            for (final a in actions) SizedBox(width: double.infinity, child: a),
          ],
        ],
      ),
    );
  }

  Widget _line(IconData icon, String text, {bool muted = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: muted ? FitCoachColors.textMuted : FitCoachColors.success),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: muted ? FitCoachColors.textMuted : FitCoachColors.textSecondary)),
            ),
          ],
        ),
      );
}

class _ComparisonTable extends StatelessWidget {
  final List<BillingPlan> plans;
  final PlanCatalog catalog;
  final String interval;

  const _ComparisonTable({required this.plans, required this.catalog, required this.interval});

  @override
  Widget build(BuildContext context) {
    final featureLabels = <String, String>{};
    for (final plan in plans) {
      for (final f in plan.features) {
        featureLabels[f.key] = f.available ? f.label : '${f.label} (soon)';
      }
    }
    final limitKeys = {for (final plan in plans) ...plan.limits.keys}.toList();
    final small = Theme.of(context).textTheme.bodySmall;
    Widget yes(bool value) => Icon(value ? Icons.check : Icons.remove,
        size: 18, color: value ? FitCoachColors.success : FitCoachColors.textMuted);

    return FcCard(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowHeight: 40,
          dataRowMinHeight: 36,
          dataRowMaxHeight: 44,
          columnSpacing: 18,
          columns: [
            const DataColumn(label: Text('')),
            for (final plan in plans) DataColumn(label: Text(plan.name)),
          ],
          rows: [
            DataRow(cells: [
              DataCell(Text('Price / ${intervalLabel(interval)}', style: small)),
              for (final plan in plans)
                DataCell(Text(formatMoney(plan.priceFor(interval), currency: plan.currency, compact: true))),
            ]),
            for (final key in limitKeys)
              DataRow(cells: [
                DataCell(Text(catalog.limitLabels[key] ?? key, style: small)),
                for (final plan in plans) DataCell(Text(_limitText(plan.limits[key]))),
              ]),
            for (final entry in featureLabels.entries)
              DataRow(cells: [
                DataCell(Text(entry.value, style: small)),
                for (final plan in plans) DataCell(yes(plan.hasFeature(entry.key))),
              ]),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------- checkout

/// Pay for a plan. The plan only changes when the payment provider's
/// verified event reaches the server; this screen just shows that status.
class CheckoutScreen extends ConsumerStatefulWidget {
  final String workspaceId;
  final PaymentRecord payment;

  /// How often to re-check a hosted checkout. Tests pass a short value.
  final Duration pollEvery;

  const CheckoutScreen({
    super.key,
    required this.workspaceId,
    required this.payment,
    this.pollEvery = const Duration(seconds: 4),
  });

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  late PaymentRecord _payment = widget.payment;
  bool _busy = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    if (!_payment.isSandbox && _payment.isPending) {
      _poll = Timer.periodic(widget.pollEvery, (_) => _check(quiet: true));
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  void _update(PaymentRecord payment) {
    setState(() => _payment = payment);
    if (!payment.isPending) {
      _poll?.cancel();
      refreshBilling(ref, widget.workspaceId);
    }
  }

  Future<void> _check({bool quiet = false}) async {
    if (_busy) return;
    try {
      final payment = await ref.read(platformApiProvider).payment(widget.workspaceId, _payment.id);
      if (mounted) _update(payment);
    } catch (error) {
      if (!quiet && mounted) showMessage(context, error);
    }
  }

  Future<void> _sandbox(String outcome) async {
    setState(() => _busy = true);
    PaymentRecord? result;
    await runGuarded(context, () async {
      result = await ref
          .read(platformApiProvider)
          .completeSandboxPayment(widget.workspaceId, _payment.id, outcome);
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (result != null) _update(result!);
  }

  @override
  Widget build(BuildContext context) {
    final p = _payment;
    final theme = Theme.of(context).textTheme;
    return PlatformPage(
        title: 'Checkout',
        showBack: true,
        actions: [
          if (p.isSucceeded)
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Done')),
        ],
        children: [
          FcCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.kind == 'upgrade' ? 'Upgrade to ${p.planName}' : p.planName, style: theme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  p.kind == 'upgrade'
                      ? 'Difference for the rest of this billing period'
                      : '${p.interval == 'year' ? 'Annual' : 'Monthly'} subscription',
                  style: theme.bodySmall,
                ),
                const SizedBox(height: 12),
                Text(formatMoney(p.amountCents, currency: p.currency), style: theme.headlineSmall),
                if (p.periodStart != null && p.periodEnd != null)
                  Text('Covers ${_dateYear(p.periodStart)} – ${_dateYear(p.periodEnd)}', style: theme.bodySmall),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _status(p),
          const SizedBox(height: 14),
          if (p.isPending) ...[
            if (p.isSandbox) _sandboxPanel() else _hostedPanel(p),
          ] else if (p.isSucceeded)
            FcPrimaryButton(
              label: 'Done',
              icon: Icons.check,
              onPressed: () => Navigator.pop(context, true),
            )
          else
            FcPrimaryButton(
              label: 'Back to plans',
              icon: Icons.arrow_back,
              onPressed: () => Navigator.pop(context, false),
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Icon(Icons.lock_outline, size: 16, color: FitCoachColors.textMuted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Card details are entered on the payment provider\'s secure page and are never stored by FitCoach.',
                  style: theme.bodySmall,
                ),
              ),
            ],
          ),
        ],
    );
  }

  Widget _status(PaymentRecord p) {
    if (p.isSucceeded) {
      return const BillingNoticeCard(
        notice: BillingNotice(Icons.check_circle_outline, FitCoachColors.success, 'Payment successful',
            'Thank you. Your payment is confirmed and your plan is active. An invoice is in Billing.'),
      );
    }
    if (p.isFailed) {
      return BillingNoticeCard(
        notice: BillingNotice(Icons.error_outline, FitCoachColors.danger,
            p.status == 'cancelled' ? 'Checkout closed' : 'Payment failed',
            '${p.failureReason ?? 'The payment did not go through.'} You have not been charged. '
                'You can try again with another payment method.'),
      );
    }
    return const BillingNoticeCard(
      notice: BillingNotice(Icons.hourglass_top, FitCoachColors.warning, 'Payment pending',
          'Waiting for the payment provider to confirm. Your plan updates automatically once it does; '
              'this can take a few minutes for online banking.'),
    );
  }

  Widget _sandboxPanel() => FcCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              const StatusPill('TEST MODE', color: FitCoachColors.warning),
              const SizedBox(width: 8),
              Expanded(
                child: Text('No real money moves.', style: Theme.of(context).textTheme.bodySmall),
              ),
            ]),
            const SizedBox(height: 8),
            Text(
              'Choose how the test payment ends. The server signs it as a provider event and '
              'processes it exactly like a real one.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            FcPrimaryButton(
              label: 'Pay with test card',
              icon: Icons.credit_card,
              loading: _busy,
              onPressed: _busy ? null : () => _sandbox('succeed'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _busy ? null : () => _sandbox('succeed_then_decline'),
              child: const Text('Pay with card that declines renewals'),
            ),
            OutlinedButton(
              onPressed: _busy ? null : () => _sandbox('pending'),
              child: const Text('Simulate pending bank payment'),
            ),
            OutlinedButton(
              onPressed: _busy ? null : () => _sandbox('fail'),
              child: const Text('Simulate declined payment'),
            ),
          ],
        ),
      );

  Widget _hostedPanel(PaymentRecord p) => FcCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Open the secure payment page to pay. Return here afterwards; this page checks the payment '
                'automatically.',
                style: Theme.of(context).textTheme.bodySmall),
            if (p.checkoutUrl != null) ...[
              const SizedBox(height: 10),
              SelectableText(p.checkoutUrl!, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 10),
              FcPrimaryButton(
                label: 'Copy payment link',
                icon: Icons.copy,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: p.checkoutUrl!));
                  if (mounted) showMessage(context, 'Payment link copied. Open it in your browser to pay.');
                },
              ),
            ],
            const SizedBox(height: 8),
            OutlinedButton(onPressed: () => _check(), child: const Text('Check payment status')),
          ],
        ),
      );
}

// ------------------------------------------------------- billing home

/// Subscription, usage, payments and invoices for one workspace.
class BillingScreen extends ConsumerStatefulWidget {
  final String workspaceId;

  const BillingScreen({super.key, required this.workspaceId});

  @override
  ConsumerState<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends ConsumerState<BillingScreen> {
  List<PaymentRecord>? _payments;
  List<InvoiceSummary>? _invoices;
  List<SubscriptionHistoryEntry>? _history;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadLists();
  }

  Future<void> _loadLists() async {
    final api = ref.read(platformApiProvider);
    try {
      final results = await Future.wait([
        api.payments(widget.workspaceId),
        api.invoices(widget.workspaceId),
        api.billingHistory(widget.workspaceId),
      ]);
      if (!mounted) return;
      setState(() {
        _payments = results[0] as List<PaymentRecord>;
        _invoices = results[1] as List<InvoiceSummary>;
        _history = results[2] as List<SubscriptionHistoryEntry>;
      });
    } catch (_) {
      // The main card shows the access error; lists simply stay empty.
      if (mounted) setState(() => _payments = _invoices = null);
    }
  }

  void _reload() {
    refreshBilling(ref, widget.workspaceId);
    _loadLists();
  }

  Future<void> _openPlans() async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => PlanPickerScreen(workspaceId: widget.workspaceId),
    ));
    if (mounted) _reload();
  }

  Future<void> _payNow(BillingOverview b) async {
    final sub = b.subscription;
    if (sub == null) return _openPlans();
    setState(() => _busy = true);
    PaymentRecord? payment;
    await runGuarded(context, () async {
      payment = await ref.read(platformApiProvider).checkout(widget.workspaceId, sub.plan.code, sub.interval);
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (payment != null) await _openCheckout(payment!);
  }

  Future<void> _openCheckout(PaymentRecord payment) async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => CheckoutScreen(workspaceId: widget.workspaceId, payment: payment),
    ));
    if (mounted) _reload();
  }

  Future<void> _cancel(BillingOverview b) async {
    final sub = b.subscription!;
    final until = sub.isTrial ? sub.trialEndsAt : sub.currentPeriodEnd;
    final immediate = sub.status == 'past_due' || sub.status == 'suspended';
    final reason = await promptText(
      context,
      title: 'Cancel subscription?',
      label: 'Reason (optional)',
      hint: 'Tell us why you are leaving',
      confirm: 'Cancel subscription',
      maxLength: 300,
    );
    if (reason == null || !mounted) return;
    setState(() => _busy = true);
    final ok = await runGuarded(context, () async {
      await ref.read(platformApiProvider).cancelSubscription(widget.workspaceId, reason: reason);
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      showMessage(
          context,
          immediate
              ? 'Subscription cancelled. Your data is kept and stays viewable.'
              : 'Subscription cancelled. You keep full access until ${_dateYear(until)}.');
      _reload();
    }
  }

  Future<void> _resume() async {
    setState(() => _busy = true);
    final ok = await runGuarded(context, () async {
      await ref.read(platformApiProvider).resumeSubscription(widget.workspaceId);
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      showMessage(context, 'Welcome back. Your subscription will continue as before.');
      _reload();
    }
  }

  Future<void> _setManagerAccess(bool value) async {
    await runGuarded(context, () async {
      await ref.read(platformApiProvider).setManagersSeeBilling(widget.workspaceId, value);
    });
    if (mounted) refreshBilling(ref, widget.workspaceId);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(billingProvider(widget.workspaceId));
    return PlatformPage(
      title: 'Billing',
      showBack: true,
      actions: [
        IconButton(tooltip: 'Refresh', onPressed: _reload, icon: const Icon(Icons.refresh)),
      ],
      children: [
        async.when(
          skipLoadingOnRefresh: true,
          loading: () => const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => PlatformMessage(
            icon: error is PlatformApiException && error.status == 403
                ? Icons.lock_outline
                : Icons.cloud_off_outlined,
            title: error is PlatformApiException && error.status == 403
                ? 'Billing is private'
                : 'Billing could not be loaded',
            body: error is PlatformApiException && error.status == 403
                ? 'Only the workspace owner can see billing, unless they have shared it with managers.'
                : '$error',
            actionLabel: 'Try again',
            onAction: _reload,
          ),
          data: (b) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _content(b),
          ),
        ),
      ],
    );
  }

  List<Widget> _content(BillingOverview b) {
    final theme = Theme.of(context).textTheme;
    final sub = b.subscription;
    final ent = b.entitlements;
    final notice = billingNotice(ent, isOwner: b.canManage);
    final canResume = sub != null && sub.status == 'cancelled' && ent.fullAccess;
    // Overdue, or ended and read-only: paying for the current plan brings it back.
    final needsPayment =
        sub != null && (sub.status == 'past_due' || !ent.fullAccess) && b.pendingPayment == null;

    return [
      if (b.sandbox)
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: BillingNoticeCard(
            notice: BillingNotice(Icons.science_outlined, FitCoachColors.warning, 'Test mode',
                'Payments use the sandbox. No real money is charged.'),
          ),
        ),
      if (notice != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: BillingNoticeCard(
            notice: notice,
            onAction: b.canManage
                ? () => needsPayment ? _payNow(b) : (canResume ? _resume() : _openPlans())
                : null,
          ),
        ),
      if (b.pendingPayment != null && b.canManage)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: BillingNoticeCard(
            notice: BillingNotice(Icons.hourglass_top, FitCoachColors.warning, 'Payment pending',
                '${formatMoney(b.pendingPayment!.amountCents)} for ${b.pendingPayment!.planName} is waiting '
                    'for confirmation.',
                action: 'Continue'),
            onAction: () => _openCheckout(b.pendingPayment!),
          ),
        ),
      // ------------------------------------------------------ plan
      FcCard(
        padding: const EdgeInsets.all(18),
        child: sub == null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('No plan yet', style: theme.titleMedium),
                  const SizedBox(height: 6),
                  Text(
                    b.trialEligible && b.trialEnabled
                        ? 'Start your ${b.trialDays}-day free trial or subscribe to get going.'
                        : 'Choose a plan to start adding clients.',
                    style: theme.bodyMedium,
                  ),
                  if (b.canManage) ...[
                    const SizedBox(height: 14),
                    FcPrimaryButton(label: 'View plans', onPressed: _openPlans),
                  ],
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(sub.plan.name, style: theme.titleLarge)),
                      StatusPill(statusLabel(sub.status), color: _statusColor(sub.status)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text('${formatMoney(sub.amountCents, currency: sub.currency)} per ${intervalLabel(sub.interval)}',
                      style: theme.bodyMedium),
                  const SizedBox(height: 12),
                  if (sub.isTrial)
                    _fact('Trial ends', '${_dateYear(sub.trialEndsAt)} (${_days(_daysLeft(sub.trialEndsAt))} left)'),
                  if (sub.nextBillingAt != null && !sub.isCancelled)
                    _fact(sub.isTrial ? 'First payment' : 'Next payment',
                        '${formatMoney(sub.nextBillingAmountCents, currency: sub.currency)} on ${_dateYear(sub.nextBillingAt)}'),
                  if (sub.isCancelled && ent.fullAccess) _fact('Access until', _dateYear(sub.accessUntil)),
                  if (!sub.isTrial && sub.currentPeriodEnd != null && !sub.isCancelled)
                    _fact('Current period', '${_date(sub.currentPeriodStart)} – ${_dateYear(sub.currentPeriodEnd)}'),
                  if (sub.status == 'past_due') ...[
                    _fact('Grace period ends', _dateYear(sub.graceEndsAt)),
                    if (sub.nextRetryAt != null) _fact('Next automatic retry', _dateYear(sub.nextRetryAt)),
                  ],
                  if (sub.status == 'suspended' && sub.suspendedReason != null)
                    _fact('Reason', sub.suspendedReason!),
                  _fact('Payment method', b.paymentMethod ?? 'None saved'),
                  if (sub.scheduledChange != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: BillingNoticeCard(
                        notice: BillingNotice(Icons.event_repeat, FitCoachColors.accent, 'Plan change scheduled',
                            'Moves to ${sub.scheduledChange!.planName} '
                                '(${sub.scheduledChange!.interval == 'year' ? 'annual' : 'monthly'}) on '
                                '${_dateYear(sub.scheduledChange!.effectiveAt)}.'),
                      ),
                    ),
                  if (b.canManage) ...[
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (needsPayment)
                          FilledButton.icon(
                            onPressed: _busy ? null : () => _payNow(b),
                            icon: const Icon(Icons.payment),
                            label: Text(sub.status == 'past_due' ? 'Pay now' : 'Reactivate'),
                          ),
                        if (sub.isTrial)
                          FilledButton.icon(
                            onPressed: _busy ? null : _openPlans,
                            icon: const Icon(Icons.payment),
                            label: const Text('Subscribe now'),
                          ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _openPlans,
                          icon: const Icon(Icons.swap_vert),
                          label: const Text('Change plan'),
                        ),
                        if (canResume)
                          FilledButton.icon(
                            onPressed: _busy ? null : _resume,
                            icon: const Icon(Icons.replay),
                            label: const Text('Resume subscription'),
                          ),
                        if (!sub.isCancelled && sub.status != 'expired')
                          TextButton(
                            onPressed: _busy ? null : () => _cancel(b),
                            child: const Text('Cancel subscription'),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
      ),
      const SizedBox(height: 20),
      // ----------------------------------------------------- usage
      const FcHeading('Usage', subtitle: 'Against your plan\'s limits.'),
      FcCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            _usage('Clients', ent.usage['clients'] ?? 0, ent.limits['max_clients'],
                pending: ent.usage['pending_clients'] ?? 0),
            if (b.segment == 'gym')
              _usage('Trainers', ent.usage['trainers'] ?? 0, ent.limits['max_trainers'],
                  pending: ent.usage['pending_trainers'] ?? 0),
            if (ent.overLimits.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: BillingNoticeCard(
                  notice: BillingNotice(
                    Icons.info_outline,
                    FitCoachColors.warning,
                    'Over your plan\'s limits',
                    '${ent.overLimits.map((o) => '${o.label}: ${o.used} of ${o.allowed}').join(' · ')}. '
                        'Nothing is deleted, but you cannot add more until you are under the limit or upgrade.',
                  ),
                ),
              ),
          ],
        ),
      ),
      if (b.segment == 'gym' && b.canManage) ...[
        const SizedBox(height: 12),
        FcCard(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: SwitchListTile(
            title: const Text('Managers can see billing'),
            subtitle: const Text('Lets gym managers view the plan, payments and invoices. Only you can change them.'),
            value: b.managersSeeBilling,
            onChanged: _setManagerAccess,
          ),
        ),
      ],
      const SizedBox(height: 20),
      // -------------------------------------------------- payments
      const FcHeading('Payments'),
      _listCard(
        _payments,
        empty: 'No payments yet.',
        builder: (p) => ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          title: Text('${p.kindLabel} · ${p.planName}'),
          subtitle: Text([
            _dateYear(p.createdAt),
            if (p.failureReason != null && p.isFailed) p.failureReason!,
            if (p.refundedCents > 0) 'Refunded ${formatMoney(p.refundedCents, currency: p.currency)}',
          ].join(' · ')),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(formatMoney(p.amountCents, currency: p.currency)),
              const SizedBox(height: 2),
              StatusPill(p.statusText, color: _paymentColor(p.status)),
            ],
          ),
          onTap: p.isPending && b.canManage ? () => _openCheckout(p) : null,
        ),
      ),
      const SizedBox(height: 20),
      // -------------------------------------------------- invoices
      const FcHeading('Invoices'),
      _listCard(
        _invoices,
        empty: 'Invoices appear here after each successful payment.',
        builder: (inv) => ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          leading: const Icon(Icons.receipt_long_outlined),
          title: Text(inv.number),
          subtitle: Text('${_dateYear(inv.issuedAt)} · ${inv.description}',
              maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: Text(formatMoney(inv.amountCents, currency: inv.currency)),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => InvoiceScreen(workspaceId: widget.workspaceId, invoiceId: inv.id),
          )),
        ),
      ),
      const SizedBox(height: 20),
      if ((_history ?? const []).isNotEmpty)
        FcCard(
          padding: EdgeInsets.zero,
          child: ExpansionTile(
            title: const Text('Subscription history'),
            children: [
              for (final e in _history!)
                ListTile(
                  dense: true,
                  title: Text(e.label),
                  subtitle: Text(_dateYear(e.at)),
                  trailing: e.toStatus != null && e.toStatus != e.fromStatus
                      ? StatusPill(statusLabel(e.toStatus!), color: _statusColor(e.toStatus!))
                      : null,
                ),
            ],
          ),
        ),
    ];
  }

  Widget _fact(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 150,
              child: Text(label, style: Theme.of(context).textTheme.bodySmall),
            ),
            Expanded(child: Text(value, style: Theme.of(context).textTheme.bodyMedium)),
          ],
        ),
      );

  Widget _usage(String label, int used, int? limit, {int pending = 0}) {
    final over = limit != null && used > limit;
    final ratio = limit == null || limit == 0 ? 0.0 : (used / limit).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label)),
              Text(
                limit == null ? '$used · unlimited' : '$used of $limit',
                style: TextStyle(color: over ? FitCoachColors.warning : FitCoachColors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: limit == null ? 0 : ratio,
              minHeight: 8,
              color: over || ratio >= 0.9 ? FitCoachColors.warning : FitCoachColors.primary,
              backgroundColor: FitCoachColors.border,
            ),
          ),
          if (pending > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('$pending invitation${pending == 1 ? '' : 's'} pending (counted when sending invites)',
                  style: Theme.of(context).textTheme.bodySmall),
            ),
        ],
      ),
    );
  }

  Widget _listCard<T>(List<T>? items, {required String empty, required Widget Function(T) builder}) {
    if (items == null) {
      return const FcCard(
        padding: EdgeInsets.all(18),
        child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }
    if (items.isEmpty) {
      return FcCard(
        padding: const EdgeInsets.all(18),
        child: Text(empty, style: Theme.of(context).textTheme.bodySmall),
      );
    }
    return FcCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(children: [for (final item in items) builder(item)]),
    );
  }
}

// ----------------------------------------------------------- invoice

class InvoiceScreen extends ConsumerStatefulWidget {
  final String workspaceId;
  final String invoiceId;

  const InvoiceScreen({super.key, required this.workspaceId, required this.invoiceId});

  @override
  ConsumerState<InvoiceScreen> createState() => _InvoiceScreenState();
}

class _InvoiceScreenState extends ConsumerState<InvoiceScreen> {
  late Future<InvoiceSummary> _future =
      ref.read(platformApiProvider).invoice(widget.workspaceId, widget.invoiceId);

  String _asText(InvoiceSummary inv) => [
        'Invoice ${inv.number}',
        'Issued ${_dateYear(inv.issuedAt)}',
        'From: ${inv.seller}',
        'Billed to: ${inv.billedToName} <${inv.billedToEmail}>, ${inv.workspaceName}',
        '${inv.description}: ${formatMoney(inv.amountCents, currency: inv.currency)}',
        if (inv.periodStart != null) 'Period: ${_dateYear(inv.periodStart)} – ${_dateYear(inv.periodEnd)}',
        'Total paid: ${formatMoney(inv.amountCents, currency: inv.currency)}',
        if (inv.refundedCents > 0) 'Refunded: ${formatMoney(inv.refundedCents, currency: inv.currency)}',
      ].join('\n');

  @override
  Widget build(BuildContext context) => FutureBuilder<InvoiceSummary>(
        future: _future,
        builder: (context, snapshot) {
          final inv = snapshot.data;
          final theme = Theme.of(context).textTheme;
          return PlatformPage(
            title: inv?.number ?? 'Invoice',
            showBack: true,
            actions: [
              if (inv != null)
                IconButton(
                  tooltip: 'Copy invoice',
                  icon: const Icon(Icons.copy),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: _asText(inv)));
                    if (context.mounted) showMessage(context, 'Invoice copied.');
                  },
                ),
            ],
            children: [
              if (snapshot.hasError)
                PlatformMessage(
                  icon: Icons.receipt_long_outlined,
                  title: 'Invoice could not be loaded',
                  body: '${snapshot.error}',
                  actionLabel: 'Try again',
                  onAction: () => setState(() => _future =
                      ref.read(platformApiProvider).invoice(widget.workspaceId, widget.invoiceId)),
                )
              else if (inv == null)
                const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
              else
                FcCard(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(child: Text('Invoice', style: theme.headlineSmall)),
                        StatusPill(
                            inv.refundedCents >= inv.amountCents && inv.amountCents > 0
                                ? 'Refunded'
                                : inv.refundedCents > 0
                                    ? 'Partly refunded'
                                    : 'Paid',
                            color: inv.refundedCents > 0 ? FitCoachColors.accent : FitCoachColors.success),
                      ]),
                      const SizedBox(height: 4),
                      Text('${inv.number} · issued ${_dateYear(inv.issuedAt)}', style: theme.bodySmall),
                      const Divider(height: 28),
                      Text('From', style: theme.labelSmall),
                      Text(inv.seller, style: theme.bodyMedium),
                      const SizedBox(height: 10),
                      Text('Billed to', style: theme.labelSmall),
                      Text(inv.billedToName, style: theme.bodyMedium),
                      Text(inv.billedToEmail, style: theme.bodySmall),
                      Text(inv.workspaceName, style: theme.bodySmall),
                      const Divider(height: 28),
                      Row(children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(inv.description, style: theme.bodyMedium),
                              if (inv.periodStart != null)
                                Text('${_dateYear(inv.periodStart)} – ${_dateYear(inv.periodEnd)}',
                                    style: theme.bodySmall),
                            ],
                          ),
                        ),
                        Text(formatMoney(inv.amountCents, currency: inv.currency)),
                      ]),
                      const Divider(height: 28),
                      Row(children: [
                        Expanded(child: Text('Total paid', style: theme.titleSmall)),
                        Text(formatMoney(inv.amountCents, currency: inv.currency), style: theme.titleSmall),
                      ]),
                      if (inv.refundedCents > 0)
                        Row(children: [
                          const Expanded(child: Text('Refunded')),
                          Text('-${formatMoney(inv.refundedCents, currency: inv.currency)}'),
                        ]),
                    ],
                  ),
                ),
            ],
          );
        },
      );
}

// ---------------------------------------------------- platform admin

/// FitCoach staff only. The server hides every admin endpoint (404) from
/// anyone else, so this screen cannot be used to discover the area.
class AdminBillingScreen extends ConsumerWidget {
  const AdminBillingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => DefaultTabController(
        length: 5,
        child: FcBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              title: const Text('Platform billing'),
              bottom: const TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  Tab(text: 'Overview'),
                  Tab(text: 'Plans'),
                  Tab(text: 'Subscriptions'),
                  Tab(text: 'Payments'),
                  Tab(text: 'Settings'),
                ],
              ),
            ),
            body: const SafeArea(
              child: TabBarView(
                children: [
                  _AdminOverviewTab(),
                  _AdminPlansTab(),
                  _AdminSubscriptionsTab(),
                  _AdminPaymentsTab(),
                  _AdminSettingsTab(),
                ],
              ),
            ),
          ),
        ),
      );
}

/// Scrollable, width-limited body shared by the admin tabs.
class _AdminList extends StatelessWidget {
  final List<Widget> children;
  final Future<void> Function()? onRefresh;

  const _AdminList({required this.children, this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final list = ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ),
      ],
    );
    return onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}

/// Loads data for an admin tab and shows loading and error states.
abstract class _AdminTabState<W extends ConsumerStatefulWidget, T> extends ConsumerState<W>
    with AutomaticKeepAliveClientMixin {
  T? data;
  Object? error;

  Future<T> fetch(PlatformApi api);
  List<Widget> buildData(BuildContext context, T data);

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final value = await fetch(ref.read(platformApiProvider));
      if (mounted) {
        setState(() {
          data = value;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final value = data;
    return _AdminList(
      onRefresh: load,
      children: [
        if (error != null)
          PlatformMessage(
              icon: Icons.cloud_off_outlined,
              title: 'Could not load',
              body: '$error',
              actionLabel: 'Try again',
              onAction: load)
        else if (value == null)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
        else
          ...buildData(context, value),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;

  const _Stat(this.label, this.value, {this.color});

  @override
  Widget build(BuildContext context) => FcCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(color: color ?? FitCoachColors.textPrimary)),
            const SizedBox(height: 2),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      );
}

Widget _statGrid(List<Widget> tiles) => LayoutBuilder(builder: (context, c) {
      final columns = c.maxWidth >= 700 ? 4 : (c.maxWidth >= 420 ? 3 : 2);
      const gap = 10.0;
      final width = (c.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final t in tiles) SizedBox(width: width, child: t)],
      );
    });

class _AdminOverviewTab extends ConsumerStatefulWidget {
  const _AdminOverviewTab();

  @override
  ConsumerState<_AdminOverviewTab> createState() => _AdminOverviewTabState();
}

class _AdminOverviewTabState extends _AdminTabState<_AdminOverviewTab, AdminOverview> {
  bool _running = false;

  @override
  Future<AdminOverview> fetch(PlatformApi api) => api.adminBillingOverview();

  Future<void> _runCycle() async {
    setState(() => _running = true);
    Map<String, int>? counts;
    await runGuarded(context, () async {
      counts = await ref.read(platformApiProvider).adminRunBillingCycle();
    });
    if (!mounted) return;
    setState(() => _running = false);
    if (counts != null) {
      final changed = counts!.entries.where((e) => e.value > 0).map((e) => '${e.key.replaceAll('_', ' ')}: ${e.value}');
      showMessage(context, changed.isEmpty ? 'Billing cycle ran. Nothing was due.' : 'Billing cycle ran. ${changed.join(', ')}.');
      load();
    }
  }

  @override
  List<Widget> buildData(BuildContext context, AdminOverview o) {
    final rate = o.cancellationRate;
    return [
      _statGrid([
        _Stat('Monthly recurring revenue', formatMoney(o.mrrCents, currency: o.currency, compact: true)),
        _Stat('Annual run rate', formatMoney(o.arrCents, currency: o.currency, compact: true)),
        _Stat('Trainer subscriptions', '${o.trainerSubscriptions}'),
        _Stat('Gym subscriptions', '${o.gymSubscriptions}'),
        _Stat('Active', '${o.byStatus['active'] ?? 0}', color: FitCoachColors.success),
        _Stat('On trial', '${o.byStatus['trialing'] ?? 0}', color: FitCoachColors.accent),
        _Stat('Past due', '${o.byStatus['past_due'] ?? 0}', color: FitCoachColors.warning),
        _Stat('Suspended', '${o.byStatus['suspended'] ?? 0}', color: FitCoachColors.danger),
        _Stat('Cancelled', '${o.byStatus['cancelled'] ?? 0}'),
        _Stat('Expired', '${o.byStatus['expired'] ?? 0}'),
        _Stat('Workspaces without a plan', '${o.workspacesWithoutSubscription}'),
        _Stat('Cancellation rate (30 days)', rate == null ? '—' : '${(rate * 100).toStringAsFixed(1)}%'),
      ]),
      const SizedBox(height: 20),
      const FcHeading('Payments, last 30 days'),
      _statGrid([
        _Stat('Collected', formatMoney(o.collectedCents, currency: o.currency)),
        _Stat('Successful', '${o.paymentsSucceeded}', color: FitCoachColors.success),
        _Stat('Failed', '${o.paymentsFailed}', color: FitCoachColors.danger),
        _Stat('Pending', '${o.paymentsPending}', color: FitCoachColors.warning),
        _Stat('Refunded', formatMoney(o.refundedCents, currency: o.currency)),
      ]),
      const SizedBox(height: 20),
      const FcHeading('By plan'),
      FcCard(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [
          for (final p in o.byPlan)
            ListTile(
              title: Text('${p['name']}'),
              subtitle: Text('${p['segment']} · ${p['paying']} paying'),
              trailing: Text('${p['count']}', style: Theme.of(context).textTheme.titleMedium),
            ),
          if (o.byPlan.isEmpty) const ListTile(title: Text('No subscriptions yet.')),
        ]),
      ),
      const SizedBox(height: 20),
      FcPrimaryButton(
        label: 'Run billing cycle now',
        icon: Icons.sync,
        loading: _running,
        onPressed: _runCycle,
      ),
      const SizedBox(height: 6),
      Text('Renewals, retries, reminders and expiries also run automatically on the server.',
          style: Theme.of(context).textTheme.bodySmall),
    ];
  }
}

class _AdminPlansTab extends ConsumerStatefulWidget {
  const _AdminPlansTab();

  @override
  ConsumerState<_AdminPlansTab> createState() => _AdminPlansTabState();
}

class _AdminPlansTabState extends _AdminTabState<_AdminPlansTab, AdminPlanCatalog> {
  @override
  Future<AdminPlanCatalog> fetch(PlatformApi api) => api.adminPlans();

  Future<void> _edit(AdminPlanCatalog catalog, BillingPlan plan) async {
    final changes = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _PlanEditorDialog(plan: plan, catalog: catalog),
    );
    if (changes == null || changes.isEmpty || !mounted) return;
    final ok = await runGuarded(context, () async {
      await ref.read(platformApiProvider).adminUpdatePlan(plan.code, changes);
    });
    if (ok && mounted) {
      showMessage(context, '${plan.name} updated. New prices apply from each subscriber\'s next renewal.');
      load();
    }
  }

  @override
  List<Widget> buildData(BuildContext context, AdminPlanCatalog catalog) => [
        Text('Edit prices, limits, features and availability. Existing subscribers keep their current '
            'period; changes apply from the next renewal.',
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        for (final plan in catalog.plans)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: FcCard(
              onTap: () => _edit(catalog, plan),
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Flexible(child: Text(plan.name, style: Theme.of(context).textTheme.titleMedium)),
                          const SizedBox(width: 8),
                          StatusPill(plan.segment == 'gym' ? 'Gym' : 'Trainer'),
                          if (!plan.isActive) ...[
                            const SizedBox(width: 6),
                            const StatusPill('Hidden', color: FitCoachColors.textMuted),
                          ],
                        ]),
                        const SizedBox(height: 4),
                        Text(
                          '${formatMoney(plan.monthlyPriceCents, currency: plan.currency)} / month · '
                          '${formatMoney(plan.annualPriceCents, currency: plan.currency)} / year',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        Text(
                          [
                            for (final e in plan.limits.entries)
                              '${catalog.limitLabels[e.key] ?? e.key}: ${_limitText(e.value)}',
                            '${plan.features.length} features',
                          ].join(' · '),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.edit_outlined),
                ],
              ),
            ),
          ),
      ];
}

class _PlanEditorDialog extends StatefulWidget {
  final BillingPlan plan;
  final AdminPlanCatalog catalog;

  const _PlanEditorDialog({required this.plan, required this.catalog});

  @override
  State<_PlanEditorDialog> createState() => _PlanEditorDialogState();
}

class _PlanEditorDialogState extends State<_PlanEditorDialog> {
  late final _name = TextEditingController(text: widget.plan.name);
  late final _description = TextEditingController(text: widget.plan.description);
  late final _monthly = TextEditingController(text: _rm(widget.plan.monthlyPriceCents));
  late final _annual = TextEditingController(text: _rm(widget.plan.annualPriceCents));
  late final Map<String, TextEditingController> _limits = {
    for (final key in widget.catalog.limitLabels.keys)
      key: TextEditingController(text: widget.plan.limits[key]?.toString() ?? ''),
  };
  late final Set<String> _features = {for (final f in widget.plan.features) f.key};
  late bool _active = widget.plan.isActive;
  String? _problem;

  static String _rm(int cents) => (cents / 100).toStringAsFixed(2);

  static int? _cents(String text) {
    final value = double.tryParse(text.trim());
    return value == null || value < 0 ? null : (value * 100).round();
  }

  @override
  void dispose() {
    for (final c in [_name, _description, _monthly, _annual, ..._limits.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final monthly = _cents(_monthly.text);
    final annual = _cents(_annual.text);
    if (_name.text.trim().length < 2) return setState(() => _problem = 'Enter a plan name.');
    if (monthly == null || annual == null) return setState(() => _problem = 'Enter prices in RM, e.g. 49.00.');
    final limits = <String, int?>{};
    for (final e in _limits.entries) {
      final text = e.value.text.trim();
      if (text.isEmpty) {
        limits[e.key] = null;
      } else {
        final n = int.tryParse(text);
        if (n == null || n < 0) {
          return setState(() => _problem = '${widget.catalog.limitLabels[e.key]} must be a whole number, or blank for unlimited.');
        }
        limits[e.key] = n;
      }
    }
    final p = widget.plan;
    final changes = <String, Object?>{
      if (_name.text.trim() != p.name) 'name': _name.text.trim(),
      if (_description.text.trim() != p.description) 'description': _description.text.trim(),
      if (monthly != p.monthlyPriceCents) 'monthly_price_cents': monthly,
      if (annual != p.annualPriceCents) 'annual_price_cents': annual,
      if (_active != p.isActive) 'is_active': _active,
      if (!_sameLimits(limits, p.limits)) 'limits': limits,
      if (!_sameFeatures(_features, p)) 'features': _features.toList()..sort(),
    };
    Navigator.pop(context, changes);
  }

  static bool _sameLimits(Map<String, int?> a, Map<String, int?> b) =>
      a.keys.every((k) => a[k] == b[k]) && b.keys.every((k) => a.containsKey(k));

  static bool _sameFeatures(Set<String> keys, BillingPlan plan) =>
      keys.length == plan.features.length && plan.features.every((f) => keys.contains(f.key));

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Edit ${widget.plan.name}'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name')),
                const SizedBox(height: 8),
                TextField(
                  controller: _description,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Description'),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _monthly,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Monthly price (RM)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _annual,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Annual price (RM)'),
                    ),
                  ),
                ]),
                const SizedBox(height: 12),
                Text('Limits (blank = unlimited)', style: Theme.of(context).textTheme.labelLarge),
                for (final e in _limits.entries)
                  TextField(
                    controller: e.value,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: widget.catalog.limitLabels[e.key] ?? e.key),
                  ),
                const SizedBox(height: 12),
                Text('Features', style: Theme.of(context).textTheme.labelLarge),
                for (final f in widget.catalog.features)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: _features.contains(f.key),
                    title: Text(f.available ? f.label : '${f.label} (not built yet)'),
                    onChanged: (v) => setState(() => v == true ? _features.add(f.key) : _features.remove(f.key)),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Offered to new customers'),
                  value: _active,
                  onChanged: (v) => setState(() => _active = v),
                ),
                if (_problem != null)
                  Text(_problem!, style: const TextStyle(color: FitCoachColors.danger)),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ],
      );
}

class _AdminSubscriptionsTab extends ConsumerStatefulWidget {
  const _AdminSubscriptionsTab();

  @override
  ConsumerState<_AdminSubscriptionsTab> createState() => _AdminSubscriptionsTabState();
}

class _AdminSubscriptionsTabState extends _AdminTabState<_AdminSubscriptionsTab, List<AdminSubscription>> {
  String? _status;

  @override
  Future<List<AdminSubscription>> fetch(PlatformApi api) => api.adminSubscriptions(status: _status);

  Future<void> _act(AdminSubscription s) async {
    final suspended = s.status == 'suspended';
    if (suspended) {
      final ok = await runGuarded(context, () async {
        await ref.read(platformApiProvider).adminReinstate(s.id);
      });
      if (ok && mounted) showMessage(context, '${s.workspaceName} reinstated.');
    } else {
      final reason = await promptText(context,
          title: 'Suspend ${s.workspaceName}?',
          label: 'Reason (shown to the owner)',
          confirm: 'Suspend',
          maxLength: 300);
      if (reason == null || reason.length < 3 || !mounted) {
        if (reason != null && mounted) showMessage(context, 'Give a reason of at least 3 characters.');
        return;
      }
      final ok = await runGuarded(context, () async {
        await ref.read(platformApiProvider).adminSuspend(s.id, reason);
      });
      if (ok && mounted) showMessage(context, '${s.workspaceName} suspended. Their data is kept.');
    }
    load();
  }

  @override
  List<Widget> buildData(BuildContext context, List<AdminSubscription> subs) => [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final s in [null, 'trialing', 'active', 'past_due', 'suspended', 'cancelled', 'expired'])
              ChoiceChip(
                label: Text(s == null ? 'All' : statusLabel(s)),
                selected: _status == s,
                onSelected: (_) {
                  setState(() => _status = s);
                  load();
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (subs.isEmpty) const Text('No subscriptions match.'),
        for (final s in subs)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FcCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(child: Text(s.workspaceName, style: Theme.of(context).textTheme.titleSmall)),
                    StatusPill(statusLabel(s.status), color: _statusColor(s.status)),
                  ]),
                  Text('${s.ownerName} · ${s.ownerEmail}', style: Theme.of(context).textTheme.bodySmall),
                  Text(
                    '${s.planName} · ${formatMoney(s.amountCents)} / ${intervalLabel(s.interval)} · '
                    '${s.usage['clients'] ?? 0} clients, ${s.usage['trainers'] ?? 0} trainers',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (s.suspendedReason != null)
                    Text('Suspended: ${s.suspendedReason}', style: Theme.of(context).textTheme.bodySmall),
                  if (s.status != 'expired')
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => _act(s),
                        child: Text(s.status == 'suspended' ? 'Reinstate' : 'Suspend'),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ];
}

class _AdminPaymentsTab extends ConsumerStatefulWidget {
  const _AdminPaymentsTab();

  @override
  ConsumerState<_AdminPaymentsTab> createState() => _AdminPaymentsTabState();
}

class _AdminPaymentsTabState extends _AdminTabState<_AdminPaymentsTab, List<PaymentRecord>> {
  @override
  Future<List<PaymentRecord>> fetch(PlatformApi api) => api.adminTransactions();

  Future<void> _refund(PaymentRecord p) async {
    final remaining = p.amountCents - p.refundedCents;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Refund payment?'),
        content: Text('Refund ${formatMoney(remaining, currency: p.currency)} to ${p.workspaceName ?? 'the customer'}. '
            'The refund is sent through the payment provider and cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Back')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Refund')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ok = await runGuarded(context, () async {
      await ref.read(platformApiProvider).adminRefund(p.id);
    });
    if (ok && mounted) {
      showMessage(context, 'Refund requested. It is recorded when the provider confirms it.');
      load();
    }
  }

  @override
  List<Widget> buildData(BuildContext context, List<PaymentRecord> rows) => [
        if (rows.isEmpty) const Text('No payments yet.'),
        for (final p in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FcCard(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${p.workspaceName ?? ''} · ${p.kindLabel}', style: Theme.of(context).textTheme.titleSmall),
                        Text(
                          [
                            p.planName,
                            _dateYear(p.createdAt),
                            p.provider,
                            if (p.failureReason != null && p.isFailed) p.failureReason!,
                            if (p.refundedCents > 0) 'refunded ${formatMoney(p.refundedCents, currency: p.currency)}',
                          ].join(' · '),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(formatMoney(p.amountCents, currency: p.currency)),
                      const SizedBox(height: 2),
                      StatusPill(p.statusText, color: _paymentColor(p.status)),
                      if (p.status == 'succeeded' || p.status == 'partially_refunded')
                        TextButton(onPressed: () => _refund(p), child: const Text('Refund')),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ];
}

class _AdminSettingsTab extends ConsumerStatefulWidget {
  const _AdminSettingsTab();

  @override
  ConsumerState<_AdminSettingsTab> createState() => _AdminSettingsTabState();
}

class _AdminSettingsTabState extends _AdminTabState<_AdminSettingsTab, Map<String, dynamic>> {
  final _fields = <String, TextEditingController>{};
  bool? _trialEnabled;
  bool _saving = false;

  @override
  Future<Map<String, dynamic>> fetch(PlatformApi api) async {
    final settings = await api.adminBillingSettings();
    Map<String, dynamic> m(String key) => Map<String, dynamic>.from(settings[key] as Map? ?? const {});
    String list(Object? v) => (v as List? ?? const []).join(', ');
    final values = {
      'trial.days': '${m('trial')['days'] ?? ''}',
      'grace.days': '${m('grace')['days'] ?? ''}',
      'retry.days_after_failure': list(m('retry')['days_after_failure']),
      'reminders.trial_days_before': list(m('reminders')['trial_days_before']),
      'reminders.renewal_days_before': list(m('reminders')['renewal_days_before']),
      'retention.days_before_expiry': '${m('retention')['days_before_expiry'] ?? ''}',
      'annual.months_charged': '${m('annual')['months_charged'] ?? ''}',
    };
    for (final e in values.entries) {
      (_fields[e.key] ??= TextEditingController()).text = e.value;
    }
    _trialEnabled = m('trial')['enabled'] != false;
    return settings;
  }

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Object _num(String key) => int.tryParse(_fields[key]!.text.trim()) ?? _fields[key]!.text.trim();

  List<Object> _nums(String key) => [
        for (final part in _fields[key]!.text.split(RegExp(r'[,\s]+')))
          if (part.isNotEmpty) int.tryParse(part) ?? part,
      ];

  Future<void> _save() async {
    setState(() => _saving = true);
    final ok = await runGuarded(context, () async {
      await ref.read(platformApiProvider).adminUpdateBillingSettings({
        'trial': {'enabled': _trialEnabled, 'days': _num('trial.days')},
        'grace': {'days': _num('grace.days')},
        'retry': {'days_after_failure': _nums('retry.days_after_failure')},
        'reminders': {
          'trial_days_before': _nums('reminders.trial_days_before'),
          'renewal_days_before': _nums('reminders.renewal_days_before'),
        },
        'retention': {'days_before_expiry': _num('retention.days_before_expiry')},
        'annual': {'months_charged': _num('annual.months_charged')},
      });
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      showMessage(context, 'Billing settings saved.');
      load();
    }
  }

  Widget _field(String key, String label, {String? helper}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: _fields[key],
          decoration: InputDecoration(labelText: label, helperText: helper),
        ),
      );

  @override
  List<Widget> buildData(BuildContext context, Map<String, dynamic> settings) => [
        FcCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const FcHeading('Free trial'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Offer a free trial to new workspaces'),
                value: _trialEnabled ?? true,
                onChanged: (v) => setState(() => _trialEnabled = v),
              ),
              _field('trial.days', 'Trial length (days)'),
              _field('reminders.trial_days_before', 'Trial reminders (days before end)', helper: 'e.g. 3, 1'),
              const FcHeading('Payments and renewals'),
              _field('reminders.renewal_days_before', 'Renewal reminders (days before)', helper: 'e.g. 3'),
              _field('retry.days_after_failure', 'Retry failed renewals (days after failure)', helper: 'e.g. 1, 3, 5'),
              _field('grace.days', 'Grace period before suspension (days)'),
              _field('retention.days_before_expiry', 'Days suspended before marked expired',
                  helper: 'Data is kept after expiry; this only changes the status.'),
              _field('annual.months_charged', 'Annual plans charge this many months', helper: '10 = two months free'),
              const SizedBox(height: 6),
              FcPrimaryButton(label: 'Save settings', icon: Icons.save_outlined, loading: _saving, onPressed: _save),
            ],
          ),
        ),
      ];
}

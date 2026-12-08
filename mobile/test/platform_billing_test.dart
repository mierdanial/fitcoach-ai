// Phase 5: plans, trials, checkout, billing dashboard, plan errors and the
// platform admin screens. Prices and limits come from the fake server, so
// the tests also prove nothing is hardcoded in the app.

import 'package:fitcoach_ai/platform/billing_models.dart';
import 'package:fitcoach_ai/platform/platform_api.dart';
import 'package:fitcoach_ai/platform/platform_controller.dart';
import 'package:fitcoach_ai/platform/screens/billing_screens.dart';
import 'package:fitcoach_ai/platform/screens/platform_ui.dart';
import 'package:fitcoach_ai/platform/screens/role_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

import 'support/fixtures.dart';
import 'support/platform_fake.dart';

String _iso(Duration fromNow) => DateTime.now().add(fromNow).toUtc().toIso8601String();

Map<String, dynamic> planJson(String code, String name, int monthly,
        {String segment = 'gym', int clients = 100, int? trainers = 3, List<String>? features}) =>
    {
      'code': code,
      'segment': segment,
      'name': name,
      'description': '$name description',
      'currency': 'MYR',
      'monthly_price_cents': monthly,
      'annual_price_cents': monthly * 10,
      'is_active': true,
      'sort_order': 0,
      'features': [
        for (final f in features ?? ['appointments', 'training_sessions'])
          {'key': f, 'label': f == 'multi_branch' ? 'Multiple branches' : 'Feature $f', 'available': f != 'multi_branch'},
      ],
      'limits': {'max_clients': clients, 'max_trainers': trainers, 'max_branches': 1},
    };

final _starter = planJson('gym_starter', 'Gym Starter', 21900);
final _growth = planJson('gym_growth', 'Gym Growth', 37900,
    clients: 300, trainers: 10, features: ['appointments', 'training_sessions', 'attendance_tracking', 'multi_branch']);

Map<String, dynamic> catalogJson({bool eligible = true, String? reason}) => {
      'plans': [_starter, _growth],
      'trial': {
        'enabled': true,
        'days': 21,
        'eligibility': {
          'gym': {'eligible': eligible, 'reason': reason},
          'trainer': {'eligible': true, 'reason': null},
        },
      },
      'annual_months_charged': 10,
      'limits': {'max_clients': 'Clients', 'max_trainers': 'Trainers', 'max_branches': 'Branches'},
    };

Map<String, dynamic> txJson(String status,
        {String id = 'tx1', String kind = 'initial', int amount = 21900, String provider = 'sandbox', String? failure}) =>
    {
      'id': id,
      'kind': kind,
      'status': status,
      'amount_cents': amount,
      'refunded_cents': 0,
      'currency': 'MYR',
      'provider': provider,
      'plan_code': 'gym_starter',
      'plan_name': 'Gym Starter',
      'interval': 'month',
      'checkout_url': status == 'pending' ? (provider == 'sandbox' ? 'sandbox://checkout/x' : 'https://pay.example/x') : null,
      'failure_reason': failure,
      'period_start': null,
      'period_end': null,
      'created_at': '2026-12-01T09:00:00Z',
      'completed_at': null,
    };

Map<String, dynamic> billingJson({
  Map<String, dynamic>? subscription,
  Map<String, dynamic>? entitlements,
  bool canManage = true,
  bool eligible = true,
  Map<String, dynamic>? pending,
  String? paymentMethod,
}) =>
    {
      'workspace_id': 'w1',
      'workspace_name': 'Iron House',
      'segment': 'gym',
      'entitlements': entitlements ?? entitlementsJson(status: 'none', access: 'none', reason: 'no_subscription'),
      'trial': {'enabled': true, 'days': 21, 'eligible': eligible && subscription == null, 'reason': null},
      'payment_method': paymentMethod,
      'provider': 'sandbox',
      'sandbox': true,
      'pending_payment': pending,
      'managers_see_billing': false,
      'can_manage': canManage,
      'subscription': subscription,
    };

Map<String, dynamic> subJson({
  String status = 'active',
  Map<String, dynamic>? plan,
  String? trialEnds,
  String? periodEnd,
  String? cancelledAt,
  String? graceEnds,
  Map<String, dynamic>? scheduled,
}) =>
    {
      'id': 's1',
      'status': status,
      'plan': plan ?? _starter,
      'interval': 'month',
      'amount_cents': (plan ?? _starter)['monthly_price_cents'],
      'currency': 'MYR',
      'trial_started_at': null,
      'trial_ends_at': trialEnds,
      'current_period_start': '2026-12-01T00:00:00Z',
      'current_period_end': periodEnd ?? '2027-01-01T00:00:00Z',
      'next_billing_at': status == 'active' && cancelledAt == null ? (periodEnd ?? '2027-01-01T00:00:00Z') : trialEnds,
      'next_billing_amount_cents': (plan ?? _starter)['monthly_price_cents'],
      'cancelled_at': cancelledAt,
      'access_until': periodEnd ?? '2027-01-01T00:00:00Z',
      'past_due_since': null,
      'grace_ends_at': graceEnds,
      'next_retry_at': null,
      'suspended_reason': null,
      'scheduled_change': scheduled,
    };

FakePlatformServer ownerServer({String role = 'owner'}) => FakePlatformServer()
  ..me = meJson(
    accountType: role == 'owner' ? 'gym_owner' : 'gym_staff',
    home: role == 'trainer' ? 'gym_trainer' : 'gym_admin',
    homeWorkspaceId: 'w1',
    memberships: [membershipJson(role)],
  );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initialiseTestFirebase);

  test('money formats as ringgit from cents', () {
    expect(formatMoney(4900), 'RM49.00');
    expect(formatMoney(4900, compact: true), 'RM49');
    expect(formatMoney(123456789), 'RM1,234,567.89');
    expect(formatMoney(-250), '-RM2.50');
  });

  test('plan issue errors carry the upgrade flag from the server', () {
    final error = PlatformApiException(409, 'plan_limit_reached', 'Limit', upgrade: true);
    expect(error.isPlanIssue, isTrue);
    expect(PlatformApiException(409, 'conflict', 'x').isPlanIssue, isFalse);
  });

  group('registration and trial', () {
    testWidgets('a new gym owner chooses a plan first and starts a free trial', (tester) async {
      final server = ownerServer();
      var subscribed = false;
      server.routes['GET /workspaces/w1/entitlements'] = (_) => subscribed
          ? entitlementsJson(status: 'trialing', reason: 'trialing', trialEndsAt: _iso(const Duration(days: 21)))
          : entitlementsJson(status: 'none', access: 'none', reason: 'no_subscription');
      server.routes['GET /workspaces/w1/billing'] = (_) => billingJson();
      server.routes['GET /billing/plans'] = (_) => catalogJson();
      Map<String, dynamic>? trialBody;
      server.routes['POST /workspaces/w1/billing/trial'] = (body) {
        trialBody = body;
        subscribed = true;
        return billingJson(subscription: subJson(status: 'trialing', trialEnds: _iso(const Duration(days: 21))));
      };

      await pumpPlatform(tester, server, const RoleGate(), size: const Size(420, 2600));

      expect(find.text('Welcome to CoachRing'), findsOneWidget);
      expect(find.text('21-day free trial'), findsOneWidget);
      // Prices and limits are the server's, not built into the app.
      expect(find.text('RM219'), findsWidgets);
      expect(find.text('RM379'), findsWidgets);
      expect(find.textContaining('Up to 100 clients'), findsOneWidget);
      expect(find.text('Multiple branches (coming soon)'), findsOneWidget);
      expect(find.text('Compare plans'), findsOneWidget);

      await tester.tap(find.text('Start free trial').first);
      await tester.pumpAndSettle();

      expect(trialBody, {'plan_code': 'gym_starter', 'interval': 'month'});
      // The shell replaces the plan picker once the workspace has a plan.
      expect(find.text('Welcome to CoachRing'), findsNothing);
      expect(find.text('Dashboard'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('annual billing shows the annual price and monthly equivalent', (tester) async {
      final server = ownerServer();
      server.routes['GET /workspaces/w1/billing'] = (_) => billingJson();
      server.routes['GET /billing/plans'] = (_) => catalogJson();
      await pumpPlatform(tester, server, const PlanPickerScreen(workspaceId: 'w1'), size: const Size(420, 2600));

      await tester.tap(find.text('Annual · 2 months free'));
      await tester.pumpAndSettle();
      expect(find.text('RM2,190'), findsWidgets);
      expect(find.text('RM182.50 a month, billed yearly'), findsOneWidget);
    });

    testWidgets('a used trial is explained and only payment is offered', (tester) async {
      final server = ownerServer();
      server.routes['GET /workspaces/w1/billing'] =
          (_) => {...billingJson(eligible: false), 'trial': {'enabled': true, 'days': 21, 'eligible': false, 'reason': 'You have already used a free trial.'}};
      server.routes['GET /billing/plans'] = (_) => catalogJson(eligible: false);
      await pumpPlatform(tester, server, const PlanPickerScreen(workspaceId: 'w1'), size: const Size(420, 2600));

      expect(find.text('Free trial not available'), findsOneWidget);
      expect(find.text('You have already used a free trial.'), findsOneWidget);
      expect(find.text('Start free trial'), findsNothing);
      expect(find.text('Subscribe'), findsNWidgets(2));
    });

    testWidgets('plans lay out side by side on wide screens without overflow', (tester) async {
      final server = ownerServer();
      server.routes['GET /workspaces/w1/billing'] = (_) => billingJson();
      server.routes['GET /billing/plans'] = (_) => catalogJson();
      await pumpPlatform(tester, server, const PlanPickerScreen(workspaceId: 'w1'), size: const Size(1200, 1800));
      final a = tester.getTopLeft(find.text('Gym Starter').first);
      final b = tester.getTopLeft(find.text('Gym Growth').first);
      expect(a.dy, b.dy); // same row
      expect(tester.takeException(), isNull);
    });
  });

  group('checkout', () {
    Future<FakePlatformServer> openCheckout(WidgetTester tester, String outcomeStatus, {String? failure}) async {
      final server = ownerServer();
      server.routes['GET /workspaces/w1/billing'] = (_) => billingJson(eligible: false);
      server.routes['GET /billing/plans'] = (_) => catalogJson(eligible: false);
      server.routes['POST /workspaces/w1/billing/checkout'] = (_) => txJson('pending');
      server.routes['POST /workspaces/w1/billing/sandbox/tx1/complete'] =
          (_) => txJson(outcomeStatus, failure: failure);
      await pumpPlatform(tester, server, const PlanPickerScreen(workspaceId: 'w1'), size: const Size(420, 2600));
      await tester.tap(find.text('Subscribe').first);
      await tester.pumpAndSettle();
      expect(find.text('Payment pending'), findsOneWidget);
      expect(find.text('TEST MODE'), findsOneWidget);
      expect(find.text('RM219.00'), findsOneWidget);
      return server;
    }

    testWidgets('a successful sandbox payment confirms the plan', (tester) async {
      final server = await openCheckout(tester, 'succeeded');
      await tester.tap(find.text('Pay with test card'));
      await tester.pumpAndSettle();
      expect(server.requests, contains('POST /workspaces/w1/billing/sandbox/tx1/complete'));
      expect(find.text('Payment successful'), findsOneWidget);
      expect(find.textContaining('your plan is active'), findsOneWidget);
    });

    testWidgets('a declined payment says so and nothing is charged', (tester) async {
      await openCheckout(tester, 'failed', failure: 'Your card was declined (test).');
      await tester.tap(find.text('Simulate declined payment'));
      await tester.pumpAndSettle();
      expect(find.text('Payment failed'), findsOneWidget);
      expect(find.textContaining('Your card was declined (test).'), findsOneWidget);
      expect(find.textContaining('You have not been charged'), findsOneWidget);
      expect(find.text('Back to plans'), findsOneWidget);
    });

    testWidgets('a pending bank payment waits for confirmation', (tester) async {
      await openCheckout(tester, 'pending');
      await tester.tap(find.text('Simulate pending bank payment'));
      await tester.pumpAndSettle();
      expect(find.text('Payment pending'), findsOneWidget);
      expect(find.textContaining('updates automatically'), findsOneWidget);
    });

    testWidgets('a hosted checkout is polled until the provider confirms', (tester) async {
      final server = ownerServer();
      var checks = 0;
      server.routes['GET /workspaces/w1/billing/transactions/tx1'] = (_) {
        checks++;
        return txJson(checks >= 2 ? 'succeeded' : 'pending', provider: 'stripe');
      };
      await pumpPlatform(
        tester,
        server,
        CheckoutScreen(
          workspaceId: 'w1',
          payment: PaymentRecord.fromJson(txJson('pending', provider: 'stripe')),
          pollEvery: const Duration(milliseconds: 100),
        ),
      );
      expect(find.text('Copy payment link'), findsOneWidget);
      expect(find.text('Pay with test card'), findsNothing);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(find.text('Payment successful'), findsOneWidget);
      final settled = checks;
      await tester.pump(const Duration(milliseconds: 500));
      expect(checks, settled); // polling stops once the payment is final
    });
  });

  group('billing dashboard', () {
    testWidgets('owner sees plan, next payment, usage, payments and invoices', (tester) async {
      final server = ownerServer();
      server.routes['GET /workspaces/w1/billing'] = (_) => billingJson(
            subscription: subJson(),
            paymentMethod: 'Visa •••• 4242',
            entitlements: entitlementsJson(
              limits: {'max_clients': 100, 'max_trainers': 3, 'max_branches': 1},
              usage: {'clients': 92, 'trainers': 2, 'pending_clients': 3, 'pending_trainers': 0, 'branches': 1},
            ),
          );
      server.routes['GET /workspaces/w1/billing/payments'] = (_) => [txJson('succeeded')];
      server.routes['GET /workspaces/w1/billing/invoices'] = (_) => [
            {
              'id': 'inv1', 'number': 'FC-202612-ABCD1234', 'status': 'paid', 'description': 'Gym Starter (monthly)',
              'amount_cents': 21900, 'refunded_cents': 0, 'currency': 'MYR', 'issued_at': '2026-12-01T09:00:00Z',
              'period_start': '2026-12-01T00:00:00Z', 'period_end': '2027-01-01T00:00:00Z',
            },
          ];
      server.routes['GET /workspaces/w1/billing/history'] = (_) => [
            {'kind': 'payment_succeeded', 'from_status': 'trialing', 'to_status': 'active', 'details': {}, 'at': '2026-12-01T09:00:00Z'},
          ];
      server.routes['GET /workspaces/w1/billing/invoices/inv1'] = (_) => {
            'id': 'inv1', 'number': 'FC-202612-ABCD1234', 'status': 'paid', 'description': 'Gym Starter (monthly)',
            'amount_cents': 21900, 'refunded_cents': 0, 'currency': 'MYR', 'issued_at': '2026-12-01T09:00:00Z',
            'period_start': '2026-12-01T00:00:00Z', 'period_end': '2027-01-01T00:00:00Z',
            'seller': 'CoachRing', 'billed_to_name': 'Olivia Owner', 'billed_to_email': 'olivia@example.com',
            'workspace_name': 'Iron House', 'plan_name': 'Gym Starter',
          };

      await pumpPlatform(tester, server, const BillingScreen(workspaceId: 'w1'), size: const Size(420, 2600));

      expect(find.text('Gym Starter'), findsOneWidget);
      expect(find.text('Active'), findsWidgets);
      expect(find.text('RM219.00 per month'), findsOneWidget);
      expect(find.textContaining('RM219.00 on'), findsOneWidget); // next payment
      expect(find.text('Visa •••• 4242'), findsOneWidget);
      expect(find.text('92 of 100'), findsOneWidget);
      expect(find.text('2 of 3'), findsOneWidget);
      expect(find.textContaining('3 invitations pending'), findsOneWidget);
      expect(find.text('Test mode'), findsOneWidget);
      expect(find.text('Managers can see billing'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('FC-202612-ABCD1234'), 200);
      await tester.tap(find.text('FC-202612-ABCD1234'));
      await tester.pumpAndSettle();
      expect(find.text('Olivia Owner'), findsOneWidget);
      expect(find.text('Total paid'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cancelling keeps access until the end of the paid period', (tester) async {
      final server = ownerServer();
      var cancelled = false;
      server.routes['GET /workspaces/w1/billing'] = (_) => billingJson(
          subscription: subJson(status: cancelled ? 'cancelled' : 'active', cancelledAt: cancelled ? _iso(Duration.zero) : null),
          entitlements: entitlementsJson(status: cancelled ? 'cancelled' : 'active', accessUntil: '2027-01-01T00:00:00Z'));
      server.routes['GET /workspaces/w1/billing/payments'] = (_) => [];
      server.routes['GET /workspaces/w1/billing/invoices'] = (_) => [];
      server.routes['GET /workspaces/w1/billing/history'] = (_) => [];
      Map<String, dynamic>? sent;
      server.routes['POST /workspaces/w1/billing/cancel'] = (body) {
        sent = body;
        cancelled = true;
        return billingJson(subscription: subJson(status: 'cancelled', cancelledAt: _iso(Duration.zero)));
      };
      server.routes['POST /workspaces/w1/billing/resume'] = (_) {
        cancelled = false;
        return billingJson(subscription: subJson());
      };

      await pumpPlatform(tester, server, const BillingScreen(workspaceId: 'w1'), size: const Size(420, 2000));
      await tester.tap(find.text('Cancel subscription'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Closing for renovation');
      await tester.tap(find.widgetWithText(FilledButton, 'Cancel subscription'));
      await tester.pumpAndSettle();

      expect(sent, {'reason': 'Closing for renovation'});
      expect(find.textContaining('You keep full access until'), findsOneWidget);
      expect(find.text('Subscription cancelled'), findsOneWidget); // notice card
      expect(find.text('Resume subscription'), findsOneWidget);

      await tester.tap(find.text('Resume subscription'));
      await tester.pumpAndSettle();
      expect(server.requests, contains('POST /workspaces/w1/billing/resume'));
      expect(find.text('Resume subscription'), findsNothing);
    });

    testWidgets('a past-due owner is told to pay and can pay from billing', (tester) async {
      final server = ownerServer();
      server.routes['GET /workspaces/w1/billing'] = (_) => billingJson(
          subscription: subJson(status: 'past_due', graceEnds: _iso(const Duration(days: 5, hours: 1))),
          entitlements: entitlementsJson(status: 'past_due', reason: 'past_due', graceEndsAt: _iso(const Duration(days: 5, hours: 1))));
      server.routes['GET /workspaces/w1/billing/payments'] = (_) => [txJson('failed', kind: 'renewal', failure: 'Card declined')];
      server.routes['GET /workspaces/w1/billing/invoices'] = (_) => [];
      server.routes['GET /workspaces/w1/billing/history'] = (_) => [];
      server.routes['POST /workspaces/w1/billing/checkout'] = (_) => txJson('pending', kind: 'reactivation');

      await pumpPlatform(tester, server, const BillingScreen(workspaceId: 'w1'), size: const Size(420, 2000));
      expect(find.text('Payment failed'), findsOneWidget);
      expect(find.textContaining('within 6 days'), findsOneWidget);
      expect(find.text('Grace period ends'), findsOneWidget);
      expect(find.textContaining('Card declined'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Pay now'));
      await tester.pumpAndSettle();
      expect(find.text('Checkout'), findsOneWidget);
    });

    testWidgets('a manager without access is told billing is private', (tester) async {
      final server = ownerServer(role: 'manager');
      server.routes['GET /workspaces/w1/billing'] = (_) => http.Response(
          jsonEncode({'detail': {'code': 'forbidden', 'message': 'Only the workspace owner can see billing.'}}), 403);
      server.routes['GET /workspaces/w1/billing/payments'] = (_) => http.Response('{}', 403);
      server.routes['GET /workspaces/w1/billing/invoices'] = (_) => http.Response('{}', 403);
      server.routes['GET /workspaces/w1/billing/history'] = (_) => http.Response('{}', 403);
      await pumpPlatform(tester, server, const BillingScreen(workspaceId: 'w1'));
      expect(find.text('Billing is private'), findsOneWidget);
    });

    testWidgets('a downgrade over the new limits explains nothing is deleted', (tester) async {
      final server = ownerServer();
      final growthSub = subJson(plan: _growth);
      server.routes['GET /workspaces/w1/billing'] = (_) => billingJson(subscription: growthSub,
          entitlements: entitlementsJson(planCode: 'gym_growth', planName: 'Gym Growth'));
      server.routes['GET /billing/plans'] = (_) => catalogJson();
      Map<String, dynamic>? sent;
      server.routes['POST /workspaces/w1/billing/change-plan'] = (body) {
        sent = body;
        return {
          'effective': 'period_end',
          'over_limits': [
            {'limit': 'max_clients', 'label': 'Clients', 'used': 140, 'allowed': 100},
          ],
          'transaction': null,
          'billing': billingJson(subscription: {
            ...growthSub,
            'scheduled_change': {'plan_code': 'gym_starter', 'plan_name': 'Gym Starter', 'interval': 'month', 'effective_at': '2027-01-01T00:00:00Z'},
          }),
        };
      };
      await pumpPlatform(tester, server, const PlanPickerScreen(workspaceId: 'w1'), size: const Size(420, 2600));
      expect(find.text('Current plan'), findsOneWidget);
      await tester.tap(find.text('Switch to Gym Starter'));
      await tester.pumpAndSettle();
      expect(find.textContaining('when your current period ends'), findsOneWidget);
      await tester.tap(find.text('Switch plan'));
      await tester.pumpAndSettle();

      expect(sent, {'plan_code': 'gym_starter', 'interval': 'month'});
      expect(find.text('Over the new plan\'s limits'), findsOneWidget);
      expect(find.textContaining('Clients: 140 in use, 100 allowed.'), findsOneWidget);
      expect(find.textContaining('Nothing is deleted'), findsOneWidget);
    });
  });

  testWidgets('plan picker, checkout and billing fit a small phone', (tester) async {
    final server = ownerServer();
    server.routes['GET /workspaces/w1/billing'] = (_) => billingJson(
        subscription: subJson(status: 'past_due', graceEnds: _iso(const Duration(days: 3))),
        entitlements: entitlementsJson(status: 'past_due', reason: 'past_due', graceEndsAt: _iso(const Duration(days: 3)),
            overLimits: [{'limit': 'max_clients', 'label': 'Clients', 'used': 140, 'allowed': 100}]),
        pending: txJson('pending'),
        paymentMethod: 'Visa •••• 4242');
    server.routes['GET /billing/plans'] = (_) => catalogJson();
    server.routes['GET /workspaces/w1/billing/payments'] = (_) => [txJson('failed', failure: 'Card declined')];
    server.routes['GET /workspaces/w1/billing/invoices'] = (_) => [];
    server.routes['GET /workspaces/w1/billing/history'] = (_) => [];
    for (final screen in <Widget>[
      const BillingScreen(workspaceId: 'w1'),
      const PlanPickerScreen(workspaceId: 'w1'),
      CheckoutScreen(workspaceId: 'w1', payment: PaymentRecord.fromJson(txJson('pending'))),
    ]) {
      await pumpPlatform(tester, server, screen, size: const Size(320, 640));
      expect(tester.takeException(), isNull, reason: '${screen.runtimeType} overflowed');
    }
  });

  group('status banners and plan errors', () {
    testWidgets('owner sees a trial-ending banner in the workspace', (tester) async {
      final server = ownerServer();
      server.routes['GET /workspaces/w1/entitlements'] = (_) =>
          entitlementsJson(status: 'trialing', reason: 'trialing', trialEndsAt: _iso(const Duration(days: 2)));
      await pumpPlatform(tester, server, const RoleGate(), size: const Size(420, 1400));
      expect(find.text('Trial ends in 2 days'), findsOneWidget);
      expect(find.text('Subscribe'), findsOneWidget);
    });

    testWidgets('trainers in a read-only workspace are told to contact the owner', (tester) async {
      final server = ownerServer(role: 'trainer');
      server.routes['GET /workspaces/w1/entitlements'] =
          (_) => entitlementsJson(status: 'expired', access: 'read_only', reason: 'trial_ended');
      await pumpPlatform(tester, server, const RoleGate(), size: const Size(420, 1400));
      expect(find.text('Workspace is read-only'), findsOneWidget);
      expect(find.textContaining('Please contact the workspace owner.'), findsOneWidget);
      expect(find.text('Reactivate'), findsNothing); // only owners get the action
      expect(find.byKey(const ValueKey('nav-Billing')), findsNothing);
    });

    testWidgets('a limit error offers owners the plans', (tester) async {
      final server = ownerServer();
      server.routes['GET /workspaces/w1/billing'] = (_) => billingJson(subscription: subJson());
      server.routes['GET /workspaces/w1/billing/payments'] = (_) => [];
      server.routes['GET /workspaces/w1/billing/invoices'] = (_) => [];
      server.routes['GET /workspaces/w1/billing/history'] = (_) => [];
      final container = await pumpPlatform(
        tester,
        server,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => runGuarded(context, () async {
              throw PlatformApiException(409, 'plan_limit_reached',
                  'Your plan allows 100 clients. Upgrade your plan to add more.', upgrade: true);
            }),
            child: const Text('Invite'),
          ),
        ),
        size: const Size(420, 2000),
      );
      // In the app the role gate keeps the account loaded; the guard uses it
      // to know which workspace is on screen.
      container.listen(platformProvider, (_, __) {});
      await tester.pumpAndSettle();

      await tester.tap(find.text('Invite'));
      await tester.pumpAndSettle();
      expect(find.text('Plan limit reached'), findsOneWidget);
      expect(find.text('Your plan allows 100 clients. Upgrade your plan to add more.'), findsOneWidget);
      await tester.tap(find.text('View plans'));
      await tester.pumpAndSettle();
      expect(find.text('Billing'), findsOneWidget);
      expect(find.text('Gym Starter'), findsOneWidget);
    });

    testWidgets('a client hitting a gym limit is not offered an upgrade', (tester) async {
      final server = FakePlatformServer();
      await pumpPlatform(
        tester,
        server,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => runGuarded(context, () async {
              throw PlatformApiException(409, 'plan_limit_reached',
                  'Iron House has reached the number of clients its plan allows. Please contact them.');
            }),
            child: const Text('Accept'),
          ),
        ),
      );
      await tester.tap(find.text('Accept'));
      await tester.pumpAndSettle();
      expect(find.text('Plan limit reached'), findsOneWidget);
      expect(find.text('View plans'), findsNothing);
      expect(find.text('OK'), findsOneWidget);
    });
  });

  group('platform admin', () {
    testWidgets('only platform admins see the admin entry', (tester) async {
      final server = ownerServer();
      await pumpPlatform(tester, server, const RoleGate(), size: const Size(420, 1400));
      await tester.tap(find.byKey(const ValueKey('nav-more')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('nav-Billing')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav-Platform admin')), findsNothing);
    });

    testWidgets('admin sees revenue and edits a plan price', (tester) async {
      final server = ownerServer();
      server.me = {
        ...server.me,
        'user': {...server.me['user'] as Map<String, dynamic>, 'is_platform_admin': true},
      };
      server.routes['GET /admin/billing/overview'] = (_) => {
            'total_workspaces': 9, 'workspaces_without_subscription': 1, 'trainer_subscriptions': 5,
            'gym_subscriptions': 3,
            'by_status': {'trialing': 2, 'active': 4, 'past_due': 1, 'suspended': 0, 'cancelled': 1, 'expired': 0},
            'mrr_cents': 125600, 'arr_cents': 1507200, 'currency': 'MYR',
            'by_plan': [
              {'code': 'gym_starter', 'name': 'Gym Starter', 'segment': 'gym', 'count': 3, 'paying': 2},
            ],
            'payments_30d': {'succeeded': 6, 'failed': 2, 'pending': 1, 'collected_cents': 98000, 'refunded_cents': 0},
            'cancellations_30d': 1, 'cancellation_rate_30d': 0.167,
            'total_users': 120, 'new_registrations_30d': 14,
            'recent_activity': [
              {'kind': 'user_registered', 'text': 'Mia Tan signed up', 'at': DateTime.now().toUtc().toIso8601String()},
            ],
          };
      server.routes['GET /admin/plans'] = (_) => {
            'plans': [_starter],
            'features': [
              {'key': 'appointments', 'label': 'Appointments', 'available': true},
              {'key': 'training_sessions', 'label': 'Training sessions', 'available': true},
            ],
            'limits': {'max_clients': 'Clients', 'max_trainers': 'Trainers', 'max_branches': 'Branches'},
          };
      server.routes['GET /admin/subscriptions'] = (_) => [];
      server.routes['GET /admin/transactions'] = (_) => [];
      server.routes['GET /admin/billing/settings'] = (_) => {
            'trial': {'enabled': true, 'days': 14}, 'grace': {'days': 7}, 'retry': {'days_after_failure': [1, 3, 5]},
            'reminders': {'trial_days_before': [3, 1], 'renewal_days_before': [3]},
            'retention': {'days_before_expiry': 30}, 'annual': {'months_charged': 10},
          };
      Map<String, dynamic>? patch;
      server.routes['PATCH /admin/plans/gym_starter'] = (body) {
        patch = body;
        return {..._starter, 'monthly_price_cents': 22900};
      };

      await pumpPlatform(tester, server, const RoleGate(), size: const Size(900, 1600));
      await openNav(tester, 'Platform admin');

      expect(find.text('RM1,256'), findsOneWidget); // MRR
      expect(find.text('RM15,072'), findsOneWidget); // ARR
      expect(find.text('16.7%'), findsOneWidget);
      expect(find.text('120'), findsOneWidget); // users
      expect(find.text('+14 in 30 days'), findsOneWidget);
      expect(find.text('Mia Tan signed up'), findsOneWidget);

      await tester.tap(find.text('Plans'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gym Starter'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Monthly price (RM)'), '229.00');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(patch, {'monthly_price_cents': 22900});

      await tester.tap(find.widgetWithText(Tab, 'Settings'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Trial length (days)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

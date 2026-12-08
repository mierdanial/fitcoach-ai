import 'package:fitcoach_ai/platform/screens/business_shell.dart';
import 'package:fitcoach_ai/platform/screens/role_gate.dart';
import 'package:fitcoach_ai/platform/screens/role_tutorials.dart';
import 'package:fitcoach_ai/platform/platform_models.dart';
import 'package:fitcoach_ai/state/fitcoach_controller.dart';
import 'package:fitcoach_ai/ui/tutorial.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'platform_billing_test.dart' as billing;
import 'support/fixtures.dart';
import 'support/platform_fake.dart';

Future<void> _tapKey(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(initialiseTestFirebase);

  group('role tutorial', () {
    testWidgets('gym owner sees the welcome, the tour and the finish once', (tester) async {
      final store = MemoryTutorialStore();
      await pumpPlatform(tester, billing.ownerServer(), const RoleGate(), tutorials: store);

      // Welcome carousel: four cards, then Get started.
      expect(find.text('Run your gym in one place'), findsOneWidget);
      expect(find.text('See clients, trainers, bookings and billing for Iron House.'), findsOneWidget);
      for (final title in ['Build your team', 'Match clients with trainers', 'Stay on top of the day']) {
        await _tapKey(tester, 'tutorial-next');
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text('Get started'), findsOneWidget);
      await _tapKey(tester, 'tutorial-next');

      // Coach marks over the real shell. No attention items, so the first
      // step points at the Dashboard tab instead.
      expect(find.byType(BusinessShell), findsOneWidget);
      expect(find.text('1 of 4'), findsOneWidget);
      expect(find.text('Start here each day'), findsOneWidget);
      await _tapKey(tester, 'tutorial-next-step');
      expect(find.text('2 of 4'), findsOneWidget);
      expect(find.text('Invite clients and choose their trainer.'), findsOneWidget);
      await _tapKey(tester, 'tutorial-next-step');
      expect(find.text('Team, Billing and Settings live here.'), findsOneWidget);
      await _tapKey(tester, 'tutorial-next-step');
      expect(find.text('4 of 4'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      await _tapKey(tester, 'tutorial-next-step');

      expect(find.text("You're all set"), findsOneWidget);
      expect(find.text('Replay tutorial anytime from your account menu'), findsOneWidget);
      await _tapKey(tester, 'tutorial-start');
      expect(find.text("You're all set"), findsNothing);
      expect(store.keys, contains('tour:u1:gymOwner'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('skip ends it and it does not come back', (tester) async {
      final store = MemoryTutorialStore();
      await pumpPlatform(tester, billing.ownerServer(), const RoleGate(), tutorials: store);
      await _tapKey(tester, 'tutorial-skip');
      expect(find.text('Run your gym in one place'), findsNothing);
      expect(find.text('1 of 4'), findsNothing);
      expect(store.keys, contains('tour:u1:gymOwner'));
    });

    testWidgets('a seen tutorial does not come back', (tester) async {
      await pumpPlatform(tester, billing.ownerServer(), const RoleGate(),
          tutorials: MemoryTutorialStore(seen: {'tour:u1:gymOwner'}));
      expect(find.text('Run your gym in one place'), findsNothing);
      expect(find.byType(BusinessShell), findsOneWidget);
    });

    testWidgets('skip tour stops the coach marks', (tester) async {
      await pumpPlatform(tester, billing.ownerServer(), const RoleGate(), tutorials: MemoryTutorialStore());
      for (var i = 0; i < 4; i++) {
        await _tapKey(tester, 'tutorial-next');
      }
      expect(find.text('1 of 4'), findsOneWidget);
      await _tapKey(tester, 'tutorial-skip-tour');
      expect(find.text('1 of 4'), findsNothing);
      expect(find.text("You're all set"), findsNothing);
    });

    testWidgets('replay from the account menu', (tester) async {
      await pumpPlatform(tester, billing.ownerServer(), const RoleGate());
      expect(find.text('Run your gym in one place'), findsNothing);
      await tester.tap(find.byTooltip('Account menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Replay tutorial'));
      await tester.pumpAndSettle();
      expect(find.text('Run your gym in one place'), findsOneWidget);
    });

    testWidgets('gym manager gets the manager tutorial', (tester) async {
      await pumpPlatform(tester, billing.ownerServer(role: 'manager'), const RoleGate(),
          tutorials: MemoryTutorialStore());
      expect(find.text('Help run Iron House'), findsOneWidget);
      expect(find.text('Run your gym in one place'), findsNothing);
    });

    testWidgets('client tutorial points at the plan and the tabs', (tester) async {
      final server = FakePlatformServer()..me = meJson(accountType: 'client', home: 'client');
      await pumpPlatform(tester, server, const RoleGate(),
          tutorials: MemoryTutorialStore(),
          overrides: [fitCoachProvider.overrideWith(() => TestCoachController(populatedState()))]);
      expect(find.text('A plan made for you'), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        await _tapKey(tester, 'tutorial-next');
      }
      expect(find.text("Today's workout is here."), findsOneWidget);
      await _tapKey(tester, 'tutorial-next-step');
      expect(find.text('Chat with your coach anytime.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('business roles map to the right tutorial', () {
      expect(businessTutorialRole(HomeKind.gymAdmin, {'owner'}), TutorialRole.gymOwner);
      expect(businessTutorialRole(HomeKind.gymAdmin, {'manager'}), TutorialRole.gymManager);
      expect(businessTutorialRole(HomeKind.gymTrainer, {'trainer'}), TutorialRole.gymTrainer);
      expect(businessTutorialRole(HomeKind.soloTrainer, {'owner'}), TutorialRole.soloTrainer);
    });
  });

  group('staff waiting welcome', () {
    testWidgets('shows once, then the invitations', (tester) async {
      final store = MemoryTutorialStore();
      final server = FakePlatformServer()..me = meJson(accountType: 'gym_staff', home: 'awaiting_invite');
      await pumpPlatform(tester, server, const RoleGate(), tutorials: store);
      expect(find.text('Waiting for your gym'), findsOneWidget);
      await _tapKey(tester, 'staff-welcome-ok');
      expect(find.text('Waiting for your gym'), findsNothing);
      expect(find.text('Join your gym'), findsOneWidget);
      expect(store.keys, contains('welcome:u1:awaiting_invite'));
    });

    testWidgets('goes straight to the invitations once seen', (tester) async {
      final server = FakePlatformServer()..me = meJson(accountType: 'gym_staff', home: 'awaiting_invite');
      await pumpPlatform(tester, server, const RoleGate(),
          tutorials: MemoryTutorialStore(seen: {'welcome:u1:awaiting_invite'}));
      expect(find.text('Waiting for your gym'), findsNothing);
      expect(find.text('Join your gym'), findsOneWidget);
    });
  });
}

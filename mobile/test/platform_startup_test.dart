// Every home screen must lift the real startup cover (regression for the
// endless "Getting your coach ready…" splash seen on device).

import 'package:fitcoach_ai/core/startup/app_startup.dart';
import 'package:fitcoach_ai/core/theme/app_theme.dart';
import 'package:fitcoach_ai/platform/platform_controller.dart';
import 'package:fitcoach_ai/platform/screens/role_gate.dart';
import 'package:fitcoach_ai/state/fitcoach_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';
import 'support/platform_fake.dart';
import 'package:fitcoach_ai/ui/tutorial.dart';

Future<void> pumpBehindCover(WidgetTester tester, FakePlatformServer server) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      platformApiProvider.overrideWithValue(server.api()),
      fitCoachProvider.overrideWith(() => TestCoachController(populatedState())),
      tutorialStoreProvider.overrideWithValue(MemoryTutorialStore(seenAll: true)),
    ],
    child: MaterialApp(
      theme: FitCoachTheme.light,
      home: AppStartup(initialize: () async {}, child: const RoleGate()),
    ),
  ));
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initialiseTestFirebase);

  final cases = <String, (Map<String, dynamic>, String)>{
    'new user': (meJson(), 'How will you use CoachRing?'),
    'trainer without workspace':
        (meJson(accountType: 'personal_trainer', home: 'create_workspace'), 'Set up your coaching business'),
    'staff awaiting invite': (meJson(accountType: 'gym_staff', home: 'awaiting_invite'), 'Join your gym'),
    'gym admin': (
      meJson(accountType: 'gym_owner', home: 'gym_admin', homeWorkspaceId: 'w1',
          memberships: [membershipJson('owner')]),
      'Dashboard'
    ),
    'solo trainer': (
      meJson(accountType: 'personal_trainer', home: 'solo_trainer', homeWorkspaceId: 'w1',
          memberships: [
            membershipJson('owner', type: 'solo'),
            membershipJson('trainer', type: 'solo', code: 'ABCD2345'),
          ]),
      'My clients'
    ),
    'gym trainer': (
      meJson(accountType: 'gym_staff', home: 'gym_trainer', homeWorkspaceId: 'w1',
          memberships: [membershipJson('trainer', code: 'ABCD2345')]),
      'Trainer at Iron House'
    ),
    'client': (meJson(accountType: 'client', home: 'client'), 'Weekly progress'),
  };

  for (final entry in cases.entries) {
    testWidgets('startup cover lifts for ${entry.key}', (tester) async {
      final server = FakePlatformServer()..me = entry.value.$1;
      await pumpBehindCover(tester, server);
      expect(find.text('Getting your coach ready…'), findsNothing);
      expect(find.text(entry.value.$2), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('startup cover lifts to the error screen when offline', (tester) async {
    final server = FakePlatformServer()..failuresBeforeSuccess = 1;
    await pumpBehindCover(tester, server);
    expect(find.text('Getting your coach ready…'), findsNothing);
    expect(find.text('We couldn\'t load your account'), findsOneWidget);
  });
}

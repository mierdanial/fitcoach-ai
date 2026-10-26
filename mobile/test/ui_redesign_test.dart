import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fitcoach_ai/core/network/api_client.dart';
import 'package:fitcoach_ai/screens/app_shell.dart';
import 'package:fitcoach_ai/screens/home_screen.dart';
import 'package:fitcoach_ai/screens/plan_screen.dart';
import 'package:fitcoach_ai/screens/dashboard_screen.dart';
import 'package:fitcoach_ai/screens/profile_screen.dart';
import 'package:fitcoach_ai/screens/workout_screen.dart';
import 'package:fitcoach_ai/screens/coach_screen.dart';
import 'package:fitcoach_ai/screens/auth/login_screen.dart';
import 'package:fitcoach_ai/state/fitcoach_controller.dart';
import 'package:fitcoach_ai/state/navigation_controller.dart';

import 'support/fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initialiseTestFirebase);
  testWidgets('slow-sync notice supports a real loading transition on retry',
      (tester) async {
    final container = await pumpScreen(tester, const AppShell(),
        state: populatedState().copyWith(cloudSyncIncomplete: true),
        size: const Size(320, 640),
        textScale: 1.3,
        shell: true);
    expect(find.textContaining('Showing saved data'), findsOneWidget);
    expect(find.text('Retry sync').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    final controller =
        container.read(fitCoachProvider.notifier) as TestCoachController;
    final retry = Completer<void>();
    controller.syncRetryGate = retry.future;
    await tester.tap(find.text('Retry sync'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Loading your training…'), findsOneWidget);
    expect(tester.takeException(), isNull);
    retry.complete();
    await tester.pumpAndSettle();
    expect(controller.syncRetries, 1);
    expect(find.text('Retry sync'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('failed regeneration keeps the saved plan and supports retry', (
    tester,
  ) async {
    final container = await pumpScreen(tester, const PlanScreen());
    final controller =
        container.read(fitCoachProvider.notifier) as TestCoachController;
    controller.generationFailure = ApiException('Cannot reach the AI server.');
    await tester.scrollUntilVisible(
      find.text('Regenerate plan'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Regenerate plan'));
    await tester.pumpAndSettle();
    expect(find.text('Could not create your plan'), findsOneWidget);
    expect(find.text('Cannot reach the AI server.'), findsOneWidget);
    expect(container.read(fitCoachProvider).requireValue.plan, same(plan));
    controller.generationFailure = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Could not create your plan'), findsNothing);
    expect(controller.generated, 2);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'home CTA and bottom navigation share the same navigation state',
    (tester) async {
      final container = await pumpScreen(tester, const AppShell(), shell: true);
      await tester.ensureVisible(find.text('View workout'));
      await tester.tap(find.text('View workout'));
      await tester.pumpAndSettle();
      expect(container.read(navigationProvider), 2);
      expect(find.text('Upper Body Strength'), findsOneWidget);
      await tester.tap(find.text('Progress').last);
      await tester.pumpAndSettle();
      expect(container.read(navigationProvider), 4);
      expect(find.text('Your progress'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('new users reach profile instead of an inaccessible plan', (
    tester,
  ) async {
    final container = await pumpScreen(
      tester,
      const AppShell(),
      state: const FitCoachState(),
      shell: true,
    );
    await tester.tap(find.text('Workouts').last);
    await tester.pumpAndSettle();
    expect(container.read(navigationProvider), 1);
    expect(find.text('Made for you.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('plan day switching keeps exercise cues and logging action', (
    tester,
  ) async {
    final container = await pumpScreen(tester, const PlanScreen());
    await tester.tap(find.text('Day 2'));
    await tester.pumpAndSettle();
    expect(find.text('Lower Body Strength'), findsOneWidget);
    await tester.ensureVisible(find.text('Squat'));
    await tester.tap(find.text('Squat'));
    await tester.pumpAndSettle();
    expect(find.text('Move through a comfortable range.'), findsOneWidget);
    await tester.ensureVisible(find.text('Open workout log'));
    await tester.tap(find.text('Open workout log'));
    expect(container.read(navigationProvider), 3);
  });
  testWidgets(
    'strength form still sends the recorded exercise to the controller',
    (tester) async {
      final container = await pumpScreen(tester, const WorkoutScreen());
      await tester.tap(find.text('Bench Press').first);
      await tester.ensureVisible(find.text('Log Strength Session'));
      await tester.tap(find.text('Log Strength Session'));
      await tester.pumpAndSettle();
      final controller =
          container.read(fitCoachProvider.notifier) as TestCoachController;
      expect(controller.added.single.exercise, 'Bench Press');
      expect(controller.added.single.sets, 3);
      await tester.ensureVisible(find.text('History'));
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Running'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('coach sends messages and opens source evidence', (tester) async {
    final container = await pumpScreen(tester, const CoachScreen());
    await tester.enterText(find.byType(TextField), 'Help me with recovery');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(
      (container.read(fitCoachProvider.notifier) as TestCoachController).sent,
      ['Help me with recovery'],
    );
    await tester.tap(find.text('1 sources · latest answer'));
    await tester.pumpAndSettle();
    expect(find.text('A source excerpt for testing.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('welcome keeps sign-in validation reachable', (tester) async {
    await pumpScreen(tester, const LoginScreen(), shell: true);
    await tester.ensureVisible(find.text('Already have an account? Sign in'));
    await tester.tap(find.text('Already have an account? Sign in'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your email.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
  });
  for (final entry in <String, Widget>{
    'home': const HomeScreen(),
    'plan': const PlanScreen(),
    'progress': const DashboardScreen(),
    'profile': const ProfileScreen(),
    'workouts': const WorkoutScreen(),
    'coach': const CoachScreen(),
  }.entries) {
    testWidgets('${entry.key} fits a small screen with larger text', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        entry.value,
        size: const Size(320, 640),
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'empty progress can switch periods without invalid chart values',
    (tester) async {
      await pumpScreen(
        tester,
        const DashboardScreen(),
        state: const FitCoachState(),
      );
      await tester.tap(find.text('Year'));
      await tester.pumpAndSettle();
      expect(find.text('This year so far'), findsOneWidget);
      expect(
        find.text(
          'Start with one activity. Save an exercise after your workout and your progress will appear here.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}

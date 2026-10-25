import 'package:fitcoach_ai/models/workout_entry.dart';
import 'package:fitcoach_ai/screens/dashboard_screen.dart';
import 'package:fitcoach_ai/state/fitcoach_controller.dart';
import 'package:fitcoach_ai/state/navigation_controller.dart';
import 'package:fitcoach_ai/widgets/activity_bars.dart';
import 'package:fitcoach_ai/widgets/progress_help_sheet.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

WorkoutEntry lift(String exercise, {double weight = 20, DateTime? date}) =>
    WorkoutEntry(
      date: date ?? DateTime.now(),
      exercise: exercise,
      category: 'Strength',
      sets: 3,
      reps: 10,
      weight: weight,
      volume: 30 * weight,
    );

void main() {
  setUpAll(initialiseTestFirebase);

  testWidgets(
      'two exercises on one date show one day and two activities, with no invented minutes',
      (tester) async {
    final container = await pumpScreen(
      tester,
      const DashboardScreen(),
      state: FitCoachState(
          profile: profile,
          plan: plan,
          workouts: [lift('Bench Press'), lift('Squat')]),
    );
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('progress-training-days')),
            matching: find.text('1')),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('progress-activities')),
            matching: find.text('2')),
        findsOneWidget);
    expect(find.text('Not tracked'), findsOneWidget);
    expect(find.text('Only durations you entered.'), findsOneWidget);
    await tester.ensureVisible(find.text('Log a workout'));
    await tester.tap(find.text('Log a workout'));
    expect(container.read(navigationProvider), 3);
  });

  testWidgets(
      'help explains the actual logging flow and can be closed with large text',
      (tester) async {
    await pumpScreen(
      tester,
      const DashboardScreen(),
      size: const Size(320, 640),
      textScale: 1.5,
      state: const FitCoachState(),
    );
    await tester.tap(find.text('How this works'));
    await tester.pumpAndSettle();
    expect(find.byType(ProgressHelpSheet), findsOneWidget);
    expect(find.text('1. Pick a workout'), findsOneWidget);
    expect(
        find.textContaining('2 activities and 1 training day'), findsOneWidget);
    await tester.ensureVisible(find.text('Got it'));
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.byType(ProgressHelpSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final setup in [
    (state: const FitCoachState(), label: 'Set up my profile', destination: 1),
    (
      state: const FitCoachState(profile: profile),
      label: 'Create a training plan',
      destination: 2
    ),
    (
      state: FitCoachState(profile: profile, plan: plan),
      label: 'Log an exercise from my plan',
      destination: 2
    ),
  ]) {
    testWidgets('progress guides the user to ${setup.label}', (tester) async {
      final container =
          await pumpScreen(tester, const DashboardScreen(), state: setup.state);
      await tester.scrollUntilVisible(find.text(setup.label), 250);
      await tester.pumpAndSettle();
      expect(find.text(setup.label).hitTestable(), findsOneWidget);
      await tester.tap(find.text(setup.label));
      expect(container.read(navigationProvider), setup.destination);
    });
  }

  testWidgets(
      'the coach review unlocks after three saved activities and retains its action',
      (tester) async {
    final container = await pumpScreen(
      tester,
      const DashboardScreen(),
      state: FitCoachState(
          profile: profile,
          plan: plan,
          workouts: [lift('Bench Press'), lift('Squat')]),
    );
    await tester.scrollUntilVisible(find.text('Your next step'), 300);
    expect(find.text('Log 1 more activity to unlock a coach review.'),
        findsOneWidget);
    expect(find.text('Review my progress'), findsNothing);
    final controller =
        container.read(fitCoachProvider.notifier) as TestCoachController;
    await controller.addWorkout(lift('Row'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Review my progress'));
    await tester.tap(find.text('Review my progress'));
    await tester.pumpAndSettle();
    expect(controller.adaptive, 1);
  });

  testWidgets('date filters retain explicitly labelled all-time weight records',
      (tester) async {
    final now = DateTime.now();
    await pumpScreen(tester, const DashboardScreen(),
        state: FitCoachState(workouts: [
          lift('Bench Press', weight: 80, date: DateTime(now.year - 1, 6, 1)),
        ]));
    await tester.tap(find.text('Year'));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('progress-activities')),
            matching: find.text('0')),
        findsOneWidget);
    await tester.scrollUntilVisible(find.text('Your heaviest weights'), 250);
    expect(find.text('Best saved weight for each exercise · all time'),
        findsOneWidget);
    expect(find.text('80.0 kg'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'lifting details explain totals and exclude unweighted activities from the chart',
      (tester) async {
    await pumpScreen(tester, const DashboardScreen(),
        state: FitCoachState(workouts: [
          lift('Bench Press', weight: 40),
          WorkoutEntry(
              date: DateTime.now(),
              exercise: 'Running',
              category: 'Cardio',
              duration: 30),
          lift('Row'),
        ]));
    await tester.scrollUntilVisible(find.text('Lifting details'), 350);
    expect(find.byType(LineChart), findsNothing);
    await tester.tap(find.text('Lifting details'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Total weight lifted'));
    expect(find.text('1,800 kg'), findsOneWidget);
    expect(find.text('Example: 3 sets × 10 reps × 20 kg = 600 kg total.'),
        findsOneWidget);
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    expect(chart.data.lineBarsData.single.spots.map((spot) => spot.y),
        [1200, 600]);
    expect(chart.data.titlesData.leftTitles.sideTitles.showTitles, isTrue);
    expect(chart.data.titlesData.bottomTitles.sideTitles.showTitles, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'year labels stay readable on small screens and both chart rows use the same scale',
      (tester) async {
    await pumpScreen(
      tester,
      const DashboardScreen(),
      state: FitCoachState(workouts: [lift('Bench Press'), lift('Row')]),
      size: const Size(320, 640),
      textScale: 1.3,
    );
    await tester.tap(find.text('Year'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('When you trained'), 250);
    final charts =
        tester.widgetList<ActivityBars>(find.byType(ActivityBars)).toList();
    expect(charts, hasLength(2));
    expect(charts.first.labels, ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun']);
    expect(charts.last.labels, ['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']);
    expect(charts.first.scaleMax, charts.last.scaleMax);
    expect(charts.first.showValues, isTrue);
    expect(tester.takeException(), isNull);
  });
}

import 'dart:async';

import 'package:fitcoach_ai/core/utils/planned_workout.dart';
import 'package:fitcoach_ai/models/training_plan.dart';
import 'package:fitcoach_ai/models/workout_entry.dart';
import 'package:fitcoach_ai/screens/plan_screen.dart';
import 'package:fitcoach_ai/state/fitcoach_controller.dart';
import 'package:fitcoach_ai/widgets/plan_exercise_log_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

Finder field(String name) => find.byKey(ValueKey('plan-log-$name'));
String fieldValue(WidgetTester tester, String name) =>
    tester.widget<TextFormField>(field(name)).controller!.text;

Future<void> openNext(WidgetTester tester) async {
  tester
      .state<ScrollableState>(find.byType(Scrollable).first)
      .position
      .jumpTo(0);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Log next exercise'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Log next exercise'));
  await tester.pumpAndSettle();
}

Future<void> save(WidgetTester tester) async {
  final button = find.byKey(const ValueKey('save-plan-exercise'));
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initialiseTestFirebase);

  testWidgets(
      'confirms sets and weight, saves exact exercise and advances to the next',
      (tester) async {
    final container = await pumpScreen(tester, const PlanScreen());
    final controller =
        container.read(fitCoachProvider.notifier) as TestCoachController;
    await openNext(tester);
    expect(
        find.descendant(
            of: find.byType(PlanExerciseLogSheet),
            matching: find.text('Bench Press')),
        findsOneWidget);
    expect(fieldValue(tester, 'sets'), '4');
    expect(fieldValue(tester, 'reps'), '10');
    expect(fieldValue(tester, 'weight'), isEmpty);
    await tester.enterText(field('sets'), '3');
    await tester.enterText(field('reps'), '8');
    await tester.enterText(field('weight'), '42.5');
    await save(tester);
    final entry = controller.added.single;
    expect(entry.exercise, 'Bench Press');
    expect(entry.sets, 3);
    expect(entry.reps, 8);
    expect(entry.weight, 42.5);
    expect(entry.volume, 1020);
    expect(entry.category, 'Strength');
    expect(entry.planExerciseKey, isNotEmpty);
    expect(find.text('1 of 2 exercises logged today'), findsOneWidget);
    expect(find.byKey(const ValueKey('log-plan-exercise-0-0')), findsNothing);
    await openNext(tester);
    expect(
        find.descendant(
            of: find.byType(PlanExerciseLogSheet),
            matching: find.text('Bent Over Row')),
        findsOneWidget);
    await tester.tap(find.byTooltip('Cancel exercise log'));
    await tester.pumpAndSettle();
    expect(controller.added.length, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('per-exercise action can log the second exercise first',
      (tester) async {
    final container = await pumpScreen(tester, const PlanScreen());
    final target = find.byKey(const ValueKey('log-plan-exercise-0-1'));
    await tester.scrollUntilVisible(target, 250,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(target); // built in the cache area is not on screen
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
    await tester.enterText(field('weight'), '0');
    await save(tester);
    final controller =
        container.read(fitCoachProvider.notifier) as TestCoachController;
    expect(controller.added.single.exercise, 'Bent Over Row');
    expect(controller.added.single.volume, 0);
    await openNext(tester);
    expect(
        find.descendant(
            of: find.byType(PlanExerciseLogSheet),
            matching: find.text('Bench Press')),
        findsOneWidget);
    await tester.tap(find.byTooltip('Cancel exercise log'));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'saved completion restores and deleting the log re-enables its action',
      (tester) async {
    final reference = PlannedWorkout(
        day: plan.weeklyWorkoutPlan.first, dayIndex: 0, exerciseIndex: 0);
    final entry = WorkoutEntry.fromJson(WorkoutEntry(
            id: 99,
            date: DateTime.now(),
            exercise: 'Bench Press',
            category: 'Strength',
            planExerciseKey: reference.key)
        .toStorageJson());
    final container = await pumpScreen(tester, const PlanScreen(),
        state: FitCoachState(profile: profile, plan: plan, workouts: [entry]));
    expect(find.text('1 of 2 exercises logged today'), findsOneWidget);
    final controller =
        container.read(fitCoachProvider.notifier) as TestCoachController;
    await controller.deleteWorkout(99);
    await tester.pumpAndSettle();
    expect(find.text('0 of 2 exercises logged today'), findsOneWidget);
    await openNext(tester);
    expect(
        find.descendant(
            of: find.byType(PlanExerciseLogSheet),
            matching: find.text('Bench Press')),
        findsOneWidget);
    await tester.tap(find.byTooltip('Cancel exercise log'));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'invalid values are not saved and a failed save keeps the inputs for retry',
      (tester) async {
    final container = await pumpScreen(tester, const PlanScreen());
    final controller =
        container.read(fitCoachProvider.notifier) as TestCoachController;
    await openNext(tester);
    await save(tester);
    expect(find.text('Enter a weight of 0 kg or more.'), findsOneWidget);
    expect(controller.workoutSaveAttempts, 0);
    await tester.enterText(field('weight'), '-20');
    await tester.enterText(field('sets'), '0');
    await save(tester);
    expect(controller.workoutSaveAttempts, 0);
    await tester.enterText(field('sets'), '3');
    await tester.enterText(field('weight'), '40');
    controller.workoutFailure = Exception('Simulated storage failure');
    await save(tester);
    expect(find.textContaining('Your entries are still here'), findsOneWidget);
    expect(fieldValue(tester, 'weight'), '40');
    expect(controller.added, isEmpty);
    controller.workoutFailure = null;
    await save(tester);
    expect(controller.added.length, 1);
    expect(find.byType(PlanExerciseLogSheet), findsNothing);
  });

  testWidgets('pending save blocks repeated taps and dismissal',
      (tester) async {
    final container = await pumpScreen(tester, const PlanScreen());
    final controller =
        container.read(fitCoachProvider.notifier) as TestCoachController;
    final pending = Completer<void>();
    controller.workoutSaveGate = pending.future;
    await openNext(tester);
    await tester.enterText(field('weight'), '40');
    final button = find.byKey(const ValueKey('save-plan-exercise'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    await tester.tap(button);
    await tester.pump();
    expect(controller.workoutSaveAttempts, 1);
    expect(
        tester
            .widget<IconButton>(find.byWidgetPredicate(
              (widget) =>
                  widget is IconButton &&
                  widget.tooltip == 'Cancel exercise log',
            ))
            .onPressed,
        isNull);
    pending.complete();
    await tester.pumpAndSettle();
    expect(controller.added.length, 1);
    expect(find.byType(PlanExerciseLogSheet), findsNothing);
  });

  testWidgets(
      'timed prescriptions ask for duration instead of guessing repetitions',
      (tester) async {
    final timed = TrainingPlan.fromJson(plan.toJson());
    timed.weeklyWorkoutPlan.first.exercises[0] = WorkoutExercise(
        exercise: 'Easy cycling',
        sets: '1',
        reps: '20 min',
        rest: '',
        coachingCue: '');
    final container = await pumpScreen(tester, const PlanScreen(),
        state: FitCoachState(profile: profile, plan: timed));
    await openNext(tester);
    expect(field('reps'), findsNothing);
    expect(fieldValue(tester, 'minutes'), '20');
    await tester.tap(field('category'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cardio').last);
    await tester.pumpAndSettle();
    await save(tester);
    final controller =
        container.read(fitCoachProvider.notifier) as TestCoachController;
    expect(controller.added.single.duration, 20);
    expect(controller.added.single.category, 'Cardio');
    expect(controller.added.single.reps, 0);
    expect(controller.added.single.volume, 0);
  });

  testWidgets(
      'logging sheet scrolls with a keyboard on a small screen and large text',
      (tester) async {
    final container = await pumpScreen(tester, const PlanScreen(),
        size: const Size(320, 640), textScale: 1.3);
    await tester.scrollUntilVisible(find.text('Log next exercise'), 200,
        scrollable: find.byType(Scrollable).first);
    await openNext(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(field('weight'));
    await tester.enterText(field('weight'), '30');
    await save(tester);
    expect(
        (container.read(fitCoachProvider.notifier) as TestCoachController)
            .added
            .single
            .weight,
        30);
    expect(tester.takeException(), isNull);
  });
}

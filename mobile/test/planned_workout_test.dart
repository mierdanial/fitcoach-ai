import 'package:fitcoach_ai/core/utils/planned_workout.dart';
import 'package:fitcoach_ai/models/training_plan.dart';
import 'package:fitcoach_ai/models/workout_entry.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

PlannedWorkout prescription({String sets = '3', String reps = '10'}) =>
    PlannedWorkout(
      day: WorkoutDay(day: 'Day 1', focus: 'Strength', exercises: [
        WorkoutExercise(
            exercise: 'Barbell Bench Press',
            sets: sets,
            reps: reps,
            rest: '60 seconds',
            coachingCue: ''),
      ]),
      dayIndex: 0,
      exerciseIndex: 0,
    );

void main() {
  test(
      'exact prescribed counts are prefilled; ranges and descriptions are not guessed',
      () {
    expect(prescription().suggestedSets, 3);
    expect(prescription(reps: '12 reps', sets: '4 sets').suggestedReps, 12);
    expect(prescription(sets: '3-4').suggestedSets, isNull);
    for (final reps in [
      '8–12',
      '8-12',
      '10 per side',
      'AMRAP',
      '30 seconds',
      '0'
    ]) {
      expect(prescription(reps: reps).suggestedReps, isNull, reason: reps);
    }
  });

  test('timed targets never become rep counts or rounded durations', () {
    expect(prescription(reps: '30 seconds').isTimed, isTrue);
    expect(prescription(reps: '30 seconds').suggestedMinutes, isNull);
    expect(prescription(reps: '30 seconds', sets: '4').suggestedMinutes, 2);
    expect(prescription(reps: '20 min', sets: '1').suggestedMinutes, 20);
    expect(prescription(reps: '20-30 min', sets: '1').suggestedMinutes, isNull);
  });

  test('completion survives plan serialization and belongs to one day and slot',
      () {
    final first = PlannedWorkout(
        day: plan.weeklyWorkoutPlan.first, dayIndex: 0, exerciseIndex: 0);
    final restoredPlan = TrainingPlan.fromJson(plan.toJson());
    expect(
        PlannedWorkout(
                day: restoredPlan.weeklyWorkoutPlan.first,
                dayIndex: 0,
                exerciseIndex: 0)
            .key,
        first.key);
    expect(PlannedWorkout(day: first.day, dayIndex: 1, exerciseIndex: 0).key,
        isNot(first.key));
    final repeated = WorkoutDay(
        day: 'Day 1',
        focus: 'Strength',
        exercises: [first.exercise, first.exercise]);
    expect(
        PlannedWorkout(day: repeated, dayIndex: 0, exerciseIndex: 0).key,
        isNot(
            PlannedWorkout(day: repeated, dayIndex: 0, exerciseIndex: 1).key));
  });

  test(
      'only matching plan logs on the selected calendar date count as completed',
      () {
    final item = prescription();
    final today = DateTime(2026, 10, 25);
    final logged = WorkoutEntry(
        date: today,
        exercise: item.exercise.exercise,
        category: 'Strength',
        planExerciseKey: item.key);
    expect(item.isLoggedOn([logged], today), isTrue);
    expect(item.isLoggedOn([logged], DateTime(2026, 10, 26)), isFalse);
    expect(item.isLoggedOn([], today), isFalse);
    expect(
        item.isLoggedOn([
          WorkoutEntry(
              date: today, exercise: logged.exercise, category: 'Strength')
        ], today),
        isFalse);
  });

  test(
      'storage preserves the plan reference without adding fields to the API payload',
      () {
    final entry = WorkoutEntry(
        date: DateTime(2026, 10, 25),
        exercise: 'Bench Press',
        category: 'Strength',
        sets: 3,
        reps: 10,
        weight: 40,
        volume: 1200,
        planExerciseKey: prescription().key);
    final restored = WorkoutEntry.fromJson(entry.toStorageJson());
    expect(restored.planExerciseKey, entry.planExerciseKey);
    expect(restored.toJson(), entry.toJson());
    expect(entry.toJson().containsKey('plan_exercise_key'), isFalse);
    expect(WorkoutEntry.fromJson(entry.toJson()).planExerciseKey, isEmpty);
  });
}

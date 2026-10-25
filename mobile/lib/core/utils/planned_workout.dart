import 'dart:convert';

import '../../models/training_plan.dart';
import '../../models/workout_entry.dart';

/// Identifies a particular exercise prescription, including its day and slot.
/// Repeated exercises on different days do not share a completion check mark.
class PlannedWorkout {
  const PlannedWorkout({
    required this.day,
    required this.dayIndex,
    required this.exerciseIndex,
  });

  final WorkoutDay day;
  final int dayIndex;
  final int exerciseIndex;

  WorkoutExercise get exercise => day.exercises[exerciseIndex];

  String get key => jsonEncode([
        'plan-exercise-v1',
        dayIndex,
        day.day,
        day.focus,
        exerciseIndex,
        exercise.exercise,
        exercise.sets,
        exercise.reps,
      ]);

  int? get suggestedSets => _exactCount(exercise.sets, 'sets?');
  int? get suggestedReps => _exactCount(exercise.reps, 'reps?');

  static int? _exactCount(String value, String unit) {
    final match = RegExp('^([0-9]+)(?:\\s+$unit)?\$', caseSensitive: false)
        .firstMatch(value.trim());
    final count = match == null ? null : int.tryParse(match[1]!);
    return count != null && count > 0 ? count : null;
  }

  bool get isTimed => RegExp(
        r'\b(?:s|sec(?:ond)?s?|min(?:ute)?s?|hours?|holds?)\b',
        caseSensitive: false,
      ).hasMatch(exercise.reps);

  /// Only prefill unambiguous whole-minute totals. A "30 sec" hold must not
  /// become 30 reps, and ranges must not be invented as completed values.
  int? get suggestedMinutes {
    final match = RegExp(
      r'^(\d+)\s*(min(?:ute)?s?|sec(?:ond)?s?|s)$',
      caseSensitive: false,
    ).firstMatch(exercise.reps.trim());
    final sets = suggestedSets;
    if (match == null || sets == null) return null;
    final amount = int.tryParse(match[1]!);
    if (amount == null || amount <= 0) return null;
    final seconds =
        amount * sets * (match[2]!.toLowerCase().startsWith('m') ? 60 : 1);
    return seconds % 60 == 0 ? seconds ~/ 60 : null;
  }

  bool isLoggedOn(List<WorkoutEntry> workouts, DateTime date) => workouts.any(
        (workout) =>
            workout.planExerciseKey == key &&
            workout.date.year == date.year &&
            workout.date.month == date.month &&
            workout.date.day == date.day,
      );

  String get notes => '${day.day} · ${day.focus}\n'
      'Planned: ${exercise.sets} sets × ${exercise.reps}';
}

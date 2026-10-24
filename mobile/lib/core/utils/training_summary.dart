import '../../models/workout_entry.dart';

enum TrainingPeriod { week, month, year }

/// Presentation-only aggregation. Several exercises on one date count as one
/// training day; raw workout entries remain unchanged in storage and the API.
class TrainingSummary {
  final DateTime start;
  final DateTime end;
  final List<WorkoutEntry> entries;
  final List<int> buckets;
  final List<String> labels;
  TrainingSummary._(
    this.start,
    this.end,
    this.entries,
    this.buckets,
    this.labels,
  );

  factory TrainingSummary.from(
    List<WorkoutEntry> workouts, {
    TrainingPeriod period = TrainingPeriod.week,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final today = DateTime(clock.year, clock.month, clock.day);
    final start = switch (period) {
      TrainingPeriod.week => DateTime(
          today.year,
          today.month,
          today.day - today.weekday + 1,
        ),
      TrainingPeriod.month => DateTime(today.year, today.month),
      TrainingPeriod.year => DateTime(today.year),
    };
    final end = DateTime(today.year, today.month, today.day + 1);
    final entries = workouts
        .where((w) => !w.date.isBefore(start) && w.date.isBefore(end))
        .toList();
    final labels = switch (period) {
      TrainingPeriod.week => ['M', 'T', 'W', 'T', 'F', 'S', 'S'],
      TrainingPeriod.month => ['1–7', '8–14', '15–21', '22–28', '29+'],
      TrainingPeriod.year => [
          'J',
          'F',
          'M',
          'A',
          'M',
          'J',
          'J',
          'A',
          'S',
          'O',
          'N',
          'D',
        ],
    };
    final buckets = List<int>.filled(labels.length, 0);
    for (final entry in entries) {
      final index = switch (period) {
        TrainingPeriod.week => entry.date.weekday - 1,
        TrainingPeriod.month => (entry.date.day - 1) ~/ 7,
        TrainingPeriod.year => entry.date.month - 1,
      };
      buckets[index]++;
    }
    return TrainingSummary._(start, end, entries, buckets, labels);
  }

  int get trainingDays => entries
      .map((w) => DateTime(w.date.year, w.date.month, w.date.day))
      .toSet()
      .length;
  int get minutes => entries.fold(0, (sum, w) => sum + w.duration);
  double get volume => entries.fold(0, (sum, w) => sum + w.volume);
  Map<String, int> get categories {
    final result = <String, int>{};
    for (final w in entries) {
      result[w.category] = (result[w.category] ?? 0) + 1;
    }
    return result;
  }
}

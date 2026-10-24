import 'package:flutter_test/flutter_test.dart';
import 'package:fitcoach_ai/core/utils/training_summary.dart';
import 'package:fitcoach_ai/models/workout_entry.dart';

WorkoutEntry entry(DateTime date, {int minutes = 0, double volume = 0}) =>
    WorkoutEntry(
        date: date,
        exercise: 'Bench Press',
        category: 'Strength',
        duration: minutes,
        volume: volume);
void main() {
  test('weekly progress counts unique training days and excludes other dates',
      () {
    final summary = TrainingSummary.from([
      entry(DateTime(2026, 10, 19), volume: 300),
      entry(DateTime(2026, 10, 19, 18), volume: 200),
      entry(DateTime(2026, 10, 21), minutes: 20),
      entry(DateTime(2026, 10, 18)),
      entry(DateTime(2026, 10, 26)),
    ], now: DateTime(2026, 10, 24));
    expect(summary.trainingDays, 2);
    expect(summary.entries.length, 3);
    expect(summary.volume, 500);
    expect(summary.minutes, 20);
    expect(summary.buckets, [2, 0, 1, 0, 0, 0, 0]);
  });
  test('month handles day 31 and year handles month boundaries', () {
    final entries = [
      entry(DateTime(2026, 1, 31)),
      entry(DateTime(2026, 2, 1)),
      entry(DateTime(2025, 12, 31))
    ];
    final month = TrainingSummary.from(entries,
        period: TrainingPeriod.month, now: DateTime(2026, 1, 31));
    expect(month.buckets, [0, 0, 0, 0, 1]);
    final year = TrainingSummary.from(entries,
        period: TrainingPeriod.year, now: DateTime(2026, 2, 1));
    expect(year.entries.length, 2);
    expect(year.buckets.take(2), [1, 1]);
  });
  test('empty data produces safe zero values', () {
    final summary = TrainingSummary.from([], now: DateTime(2026, 1, 1));
    expect(summary.trainingDays, 0);
    expect(summary.volume, 0);
    expect(summary.minutes, 0);
    expect(summary.categories, isEmpty);
  });
}

import '../../models/workout_entry.dart';

class DashboardStats {
  final int sessions;
  final double volume;
  final double averageVolume;
  final int streak;
  final int weeklySessions;
  final String? topExercise;

  final Map<String, int> categories;
  final Map<String, double> personalRecords;

  const DashboardStats({
    required this.sessions,
    required this.volume,
    required this.averageVolume,
    required this.streak,
    required this.weeklySessions,
    required this.topExercise,
    required this.categories,
    required this.personalRecords,
  });
}

class OverloadStatus {
  final String exercise;
  final String status;
  final double difference;

  const OverloadStatus({
    required this.exercise,
    required this.status,
    required this.difference,
  });
}

DashboardStats calculateDashboardStats(
  List<WorkoutEntry> workouts,
) {
  if (workouts.isEmpty) {
    return const DashboardStats(
      sessions: 0,
      volume: 0,
      averageVolume: 0,
      streak: 0,
      weeklySessions: 0,
      topExercise: null,
      categories: {},
      personalRecords: {},
    );
  }

  double totalVolume = 0;

  final categories = <String, int>{};
  final exerciseVolume = <String, double>{};
  final personalRecords = <String, double>{};

  for (final workout in workouts) {
    totalVolume += workout.volume;

    categories[workout.category] =
        (categories[workout.category] ?? 0) + 1;

    exerciseVolume[workout.exercise] =
        (exerciseVolume[workout.exercise] ?? 0) +
            workout.volume;

    if (workout.weight > 0) {
      final currentPr =
          personalRecords[workout.exercise] ?? 0;

      if (workout.weight > currentPr) {
        personalRecords[workout.exercise] =
            workout.weight;
      }
    }
  }

  String? topExercise;

  if (exerciseVolume.isNotEmpty) {
    topExercise = exerciseVolume.entries
        .reduce(
          (a, b) => a.value >= b.value ? a : b,
        )
        .key;
  }

  final today = DateTime.now();

  final normalizedToday = DateTime(
    today.year,
    today.month,
    today.day,
  );

  final uniqueDates = workouts
      .map(
        (w) => DateTime(
          w.date.year,
          w.date.month,
          w.date.day,
        ),
      )
      .toSet();

  int streak = 0;

  while (uniqueDates.contains(
    normalizedToday.subtract(
      Duration(days: streak),
    ),
  )) {
    streak++;
  }

  final weekStart = normalizedToday.subtract(
    Duration(days: normalizedToday.weekday - 1),
  );

  final weekly = workouts.where((workout) {
    final date = DateTime(
      workout.date.year,
      workout.date.month,
      workout.date.day,
    );

    return !date.isBefore(weekStart);
  }).length;

  return DashboardStats(
    sessions: workouts.length,

    volume: double.parse(
      totalVolume.toStringAsFixed(1),
    ),

    averageVolume: double.parse(
      (totalVolume / workouts.length)
          .toStringAsFixed(1),
    ),

    streak: streak,
    weeklySessions: weekly,

    topExercise: topExercise,

    categories: categories,
    personalRecords: personalRecords,
  );
}

List<OverloadStatus> calculateOverload(
  List<WorkoutEntry> workouts,
) {
  final grouped =
      <String, List<WorkoutEntry>>{};

  for (final workout in workouts) {
    if (workout.category != 'Strength') {
      continue;
    }

    grouped
        .putIfAbsent(
          workout.exercise,
          () => [],
        )
        .add(workout);
  }

  final output = <OverloadStatus>[];

  grouped.forEach((exercise, entries) {
    entries.sort(
      (a, b) {
        final dateComparison =
            a.date.compareTo(b.date);

        if (dateComparison != 0) {
          return dateComparison;
        }

        return (a.id ?? 0)
            .compareTo(b.id ?? 0);
      },
    );

    // Must actually have 3 sessions
    // for this specific exercise.
    if (entries.length < 3) {
      return;
    }

    final previous =
        entries[entries.length - 2];

    final latest =
        entries.last;

    final difference =
        latest.volume - previous.volume;

    final status = difference > 0
        ? 'progressing'
        : difference < 0
            ? 'regressing'
            : 'plateau';

    output.add(
      OverloadStatus(
        exercise: exercise,
        status: status,
        difference: difference,
      ),
    );
  });

  return output;
}
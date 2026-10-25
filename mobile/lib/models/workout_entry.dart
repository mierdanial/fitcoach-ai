class WorkoutEntry {
  final int? id;

  final DateTime date;

  final String exercise;
  final String category;

  final int sets;
  final int reps;

  final double weight;
  final double volume;

  final int duration;
  final double distance;

  final String notes;
  // Stored locally and in Firestore; the coaching API only needs workout data.
  final String planExerciseKey;

  const WorkoutEntry({
    this.id,
    required this.date,
    required this.exercise,
    required this.category,
    this.sets = 0,
    this.reps = 0,
    this.weight = 0,
    this.volume = 0,
    this.duration = 0,
    this.distance = 0,
    this.notes = '',
    this.planExerciseKey = '',
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'date': date.toIso8601String().substring(0, 10),
      'exercise': exercise,
      'category': category,
      'sets': sets,
      'reps': reps,
      'weight': weight,
      'volume': volume,
      'duration': duration,
      'distance': distance,
      'notes': notes,
    };
  }

  Map<String, dynamic> toStorageJson() => {
        ...toJson(),
        'plan_exercise_key': planExerciseKey,
      };

  factory WorkoutEntry.fromJson(
    Map<String, dynamic> json,
  ) {
    return WorkoutEntry(
      id: json['id'],
      date: DateTime.parse(
        json['date'],
      ),
      exercise: json['exercise'],
      category: json['category'],
      sets: json['sets'] ?? 0,
      reps: json['reps'] ?? 0,
      weight: (json['weight'] ?? 0).toDouble(),
      volume: (json['volume'] ?? 0).toDouble(),
      duration: json['duration'] ?? 0,
      distance: (json['distance'] ?? 0).toDouble(),
      notes: json['notes'] ?? '',
      planExerciseKey: json['plan_exercise_key']?.toString() ?? '',
    );
  }
}

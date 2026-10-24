class WorkoutExercise {
  final String exercise;
  final String sets;
  final String reps;
  final String rest;
  final String coachingCue;

  WorkoutExercise({
    required this.exercise,
    required this.sets,
    required this.reps,
    required this.rest,
    required this.coachingCue,
  });

  factory WorkoutExercise.fromJson(
    Map<String, dynamic> json,
  ) {
    return WorkoutExercise(
      exercise: json['exercise'] ?? '',
      sets: json['sets'] ?? '',
      reps: json['reps'] ?? '',
      rest: json['rest'] ?? '',
      coachingCue:
          json['coaching_cue'] ?? '',
    );
  }
}

class WorkoutDay {
  final String day;
  final String focus;
  final List<WorkoutExercise> exercises;

  WorkoutDay({
    required this.day,
    required this.focus,
    required this.exercises,
  });

  factory WorkoutDay.fromJson(
    Map<String, dynamic> json,
  ) {
    return WorkoutDay(
      day: json['day'] ?? '',
      focus: json['focus'] ?? '',

      exercises:
          (json['exercises'] as List? ?? [])
              .map(
                (item) =>
                    WorkoutExercise.fromJson(
                  Map<String, dynamic>.from(
                    item,
                  ),
                ),
              )
              .toList(),
    );
  }
}

class TrainingPlan {
  final List<WorkoutDay> weeklyWorkoutPlan;

  final List<String>
      progressiveOverloadStrategy;

  final String nutritionGuide;
  final String recoveryProtocol;

  final List<Map<String, dynamic>>
      milestones;

  final List<String> coachNotes;

  TrainingPlan({
    required this.weeklyWorkoutPlan,
    required this.progressiveOverloadStrategy,
    required this.nutritionGuide,
    required this.recoveryProtocol,
    required this.milestones,
    required this.coachNotes,
  });

  factory TrainingPlan.fromJson(
    Map<String, dynamic> json,
  ) {
    return TrainingPlan(
      weeklyWorkoutPlan:
          (json['weekly_workout_plan']
                      as List? ??
                  [])
              .map(
                (item) =>
                    WorkoutDay.fromJson(
                  Map<String, dynamic>.from(
                    item,
                  ),
                ),
              )
              .toList(),

      progressiveOverloadStrategy:
          List<String>.from(
        json['progressive_overload_strategy']
                ?? [],
      ),

      nutritionGuide:
          json['nutrition_guide'] ?? '',

      recoveryProtocol:
          json['recovery_protocol'] ?? '',

      milestones:
          (json['milestones'] as List? ?? [])
              .map(
                (item) =>
                    Map<String, dynamic>.from(
                  item,
                ),
              )
              .toList(),

      coachNotes:
          List<String>.from(
        json['coach_notes'] ?? [],
      ),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'weekly_workout_plan':
          weeklyWorkoutPlan
              .map(
                (day) => {
                  'day': day.day,
                  'focus': day.focus,
                  'exercises':
                      day.exercises
                          .map(
                            (exercise) => {
                              'exercise':
                                  exercise.exercise,
                              'sets':
                                  exercise.sets,
                              'reps':
                                  exercise.reps,
                              'rest':
                                  exercise.rest,
                              'coaching_cue':
                                  exercise
                                      .coachingCue,
                            },
                          )
                          .toList(),
                },
              )
              .toList(),

      'progressive_overload_strategy':
          progressiveOverloadStrategy,

      'nutrition_guide':
          nutritionGuide,

      'recovery_protocol':
          recoveryProtocol,

      'milestones':
          milestones,

      'coach_notes':
          coachNotes,
    };
  }
}
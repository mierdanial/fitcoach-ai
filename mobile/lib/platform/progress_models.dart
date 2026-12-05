String _s(Object? v) => v?.toString() ?? '';
double? _d(Object? v) => (v as num?)?.toDouble();
int? _i(Object? v) => (v as num?)?.toInt();
DateTime _day(Object? v) => DateTime.parse(_s(v));
DateTime? _dayOrNull(Object? v) => v == null ? null : DateTime.parse(_s(v));

/// Body measurement fields in display order, with labels and units.
const measurementFields = <String, (String, String)>{
  'weight_kg': ('Body weight', 'kg'),
  'body_fat_pct': ('Body fat', '%'),
  'waist_cm': ('Waist', 'cm'),
  'chest_cm': ('Chest', 'cm'),
  'hip_cm': ('Hips', 'cm'),
  'arm_left_cm': ('Left arm', 'cm'),
  'arm_right_cm': ('Right arm', 'cm'),
  'thigh_left_cm': ('Left thigh', 'cm'),
  'thigh_right_cm': ('Right thigh', 'cm'),
};

const goalCategories = {
  'body_weight': 'Body weight',
  'body_fat': 'Body fat',
  'waist': 'Waist',
  'strength': 'Strength',
  'sessions': 'Training sessions',
  'general': 'General',
};

const goalStatuses = {
  'not_started': 'Not started',
  'in_progress': 'In progress',
  'completed': 'Completed',
  'paused': 'Paused',
  'cancelled': 'Cancelled',
};

const photoViews = {'front': 'Front', 'side': 'Side', 'back': 'Back', 'custom': 'Other'};

String fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

class MeasurementInfo {
  final String id;
  final DateTime measuredOn;
  final Map<String, double?> values;
  final String notes;
  final String recordedByRole; // trainer | client
  final String recordedByName;
  final bool canEdit;

  const MeasurementInfo({
    required this.id,
    required this.measuredOn,
    required this.values,
    required this.notes,
    required this.recordedByRole,
    required this.recordedByName,
    required this.canEdit,
  });

  factory MeasurementInfo.fromJson(Map<String, dynamic> j) => MeasurementInfo(
        id: _s(j['id']),
        measuredOn: _day(j['measured_on']),
        values: {for (final f in measurementFields.keys) f: _d(j[f])},
        notes: _s(j['notes']),
        recordedByRole: _s(j['recorded_by_role']),
        recordedByName: _s(j['recorded_by_name']),
        canEdit: j['can_edit'] == true,
      );
}

class LatestValue {
  final double value;
  final DateTime date;
  final double? previous;
  final DateTime? previousDate;

  const LatestValue(this.value, this.date, this.previous, this.previousDate);

  double? get change => previous == null ? null : value - previous!;
}

class ProgressOverview {
  final String clientName;
  final String viewer; // trainer | client
  final Map<String, LatestValue> latest;
  final DateTime? latestMeasurementDate;
  final int completedSessions;
  final List<int> weeklyCounts;
  final int weekStreak;
  final int activeGoals;
  final int completedGoals;
  final bool photoConsent;
  final List<(String, DateTime, String)> updates; // kind, date, text

  const ProgressOverview({
    required this.clientName,
    required this.viewer,
    required this.latest,
    required this.latestMeasurementDate,
    required this.completedSessions,
    required this.weeklyCounts,
    required this.weekStreak,
    required this.activeGoals,
    required this.completedGoals,
    required this.photoConsent,
    required this.updates,
  });

  factory ProgressOverview.fromJson(Map<String, dynamic> j) {
    final latest = <String, LatestValue>{};
    (j['latest'] as Map? ?? const {}).forEach((key, value) {
      final m = Map<String, dynamic>.from(value as Map);
      latest[key.toString()] =
          LatestValue(_d(m['value'])!, _day(m['date']), _d(m['previous']), _dayOrNull(m['previous_date']));
    });
    final consistency = Map<String, dynamic>.from(j['consistency'] as Map? ?? const {});
    return ProgressOverview(
      clientName: _s(j['client_name']),
      viewer: _s(j['viewer']),
      latest: latest,
      latestMeasurementDate: _dayOrNull(j['latest_measurement_date']),
      completedSessions: _i(j['completed_sessions']) ?? 0,
      weeklyCounts: [for (final v in consistency['weekly_counts'] as List? ?? const []) (v as num).toInt()],
      weekStreak: _i(consistency['week_streak']) ?? 0,
      activeGoals: _i(j['active_goals']) ?? 0,
      completedGoals: _i(j['completed_goals']) ?? 0,
      photoConsent: j['photo_consent'] == true,
      updates: [
        for (final u in j['updates'] as List? ?? const [])
          (_s(u['kind']), _day(u['date']), _s(u['text'])),
      ],
    );
  }
}

class ExerciseDone {
  final String exerciseId;
  final String name;
  final String measure;
  final int sessions;

  const ExerciseDone(this.exerciseId, this.name, this.measure, this.sessions);

  factory ExerciseDone.fromJson(Map<String, dynamic> j) =>
      ExerciseDone(_s(j['exercise_id']), _s(j['exercise_name']), _s(j['measure']), _i(j['sessions']) ?? 0);
}

class ExerciseSessionRow {
  final DateTime date;
  final int sets;
  final int reps;
  final double? topWeightKg;
  final int? topSetReps;
  final double volumeKg;
  final double? estimated1rm;
  final int? bestReps;
  final int? durationSeconds;
  final double? distanceM;

  const ExerciseSessionRow({
    required this.date,
    required this.sets,
    required this.reps,
    this.topWeightKg,
    this.topSetReps,
    this.volumeKg = 0,
    this.estimated1rm,
    this.bestReps,
    this.durationSeconds,
    this.distanceM,
  });

  factory ExerciseSessionRow.fromJson(Map<String, dynamic> j) => ExerciseSessionRow(
        date: _day(j['date']),
        sets: _i(j['sets']) ?? 0,
        reps: _i(j['reps']) ?? 0,
        topWeightKg: _d(j['top_weight_kg']),
        topSetReps: _i(j['top_set_reps']),
        volumeKg: _d(j['volume_kg']) ?? 0,
        estimated1rm: _d(j['estimated_1rm_kg']),
        bestReps: _i(j['best_reps']),
        durationSeconds: _i(j['duration_seconds']),
        distanceM: _d(j['distance_m']),
      );
}

class ExerciseHistory {
  final String name;
  final String? measure;
  final String? metric; // top_weight_kg | best_reps | duration_seconds | distance_m
  final List<ExerciseSessionRow> sessions;
  final int excluded;
  final double? current;
  final double? previous;
  final double? best;
  final DateTime? bestDate;
  final double? bestVolume;
  final double? best1rm;
  final List<(DateTime, double)> records;

  const ExerciseHistory({
    required this.name,
    required this.measure,
    required this.metric,
    required this.sessions,
    required this.excluded,
    this.current,
    this.previous,
    this.best,
    this.bestDate,
    this.bestVolume,
    this.best1rm,
    this.records = const [],
  });

  factory ExerciseHistory.fromJson(Map<String, dynamic> j) {
    final summary = j['summary'] == null ? null : Map<String, dynamic>.from(j['summary'] as Map);
    return ExerciseHistory(
      name: _s(j['exercise_name']),
      measure: j['measure']?.toString(),
      metric: summary?['metric']?.toString(),
      sessions: [for (final r in j['sessions'] as List? ?? const []) ExerciseSessionRow.fromJson(Map<String, dynamic>.from(r as Map))],
      excluded: _i(j['excluded']) ?? 0,
      current: _d(summary?['current']),
      previous: _d(summary?['previous']),
      best: _d(summary?['best']),
      bestDate: _dayOrNull(summary?['best_date']),
      bestVolume: _d(summary?['best_volume_kg']),
      best1rm: _d(summary?['best_estimated_1rm_kg']),
      records: [for (final r in j['records'] as List? ?? const []) (_day(r['date']), _d(r['value'])!)],
    );
  }

  /// Label and unit for the headline metric.
  (String, String) get metricLabel => switch (metric) {
        'top_weight_kg' => ('Heaviest set', 'kg'),
        'best_reps' => ('Most reps in a set', 'reps'),
        'duration_seconds' => ('Time', 'min'),
        'distance_m' => ('Distance', 'km'),
        _ => ('Result', ''),
      };

  /// Converts a metric value to the unit shown (seconds -> minutes, m -> km).
  double show(double v) => switch (metric) {
        'duration_seconds' => v / 60,
        'distance_m' => v / 1000,
        _ => v,
      };

  double? metricOf(ExerciseSessionRow r) => switch (metric) {
        'top_weight_kg' => r.topWeightKg,
        'best_reps' => r.bestReps?.toDouble(),
        'duration_seconds' => r.durationSeconds?.toDouble(),
        'distance_m' => r.distanceM,
        _ => null,
      };
}

class GoalUpdateInfo {
  final String note;
  final String? fromStatus;
  final String? toStatus;
  final String authorName;
  final DateTime at;

  const GoalUpdateInfo(this.note, this.fromStatus, this.toStatus, this.authorName, this.at);
}

class GoalInfo {
  final String id;
  final String category;
  final String title;
  final String description;
  final String? exerciseName;
  final String unit;
  final double? startValue;
  final double? targetValue;
  final double? currentValue;
  final double? progressPct;
  final DateTime startDate;
  final DateTime? targetDate;
  final String status;
  final List<GoalUpdateInfo> updates;

  const GoalInfo({
    required this.id,
    required this.category,
    required this.title,
    required this.description,
    required this.exerciseName,
    required this.unit,
    required this.startValue,
    required this.targetValue,
    required this.currentValue,
    required this.progressPct,
    required this.startDate,
    required this.targetDate,
    required this.status,
    required this.updates,
  });

  factory GoalInfo.fromJson(Map<String, dynamic> j) => GoalInfo(
        id: _s(j['id']),
        category: _s(j['category']),
        title: _s(j['title']),
        description: _s(j['description']),
        exerciseName: j['exercise_name']?.toString(),
        unit: _s(j['unit']),
        startValue: _d(j['start_value']),
        targetValue: _d(j['target_value']),
        currentValue: _d(j['current_value']),
        progressPct: _d(j['progress_pct']),
        startDate: _day(j['start_date']),
        targetDate: _dayOrNull(j['target_date']),
        status: _s(j['status']),
        updates: [
          for (final u in j['updates'] as List? ?? const [])
            GoalUpdateInfo(_s(u['note']), u['from_status']?.toString(), u['to_status']?.toString(),
                _s(u['author_name']), DateTime.parse(_s(u['at'])).toLocal()),
        ],
      );

  bool get isActive => status == 'not_started' || status == 'in_progress';

  String valueText(double? v) => v == null ? '–' : '${fmt(v)} $unit'.trim();
}

class ProgressNoteInfo {
  final String id;
  final String body;
  final bool visibleToClient;
  final String authorName;
  final DateTime createdAt;

  const ProgressNoteInfo(this.id, this.body, this.visibleToClient, this.authorName, this.createdAt);

  factory ProgressNoteInfo.fromJson(Map<String, dynamic> j) => ProgressNoteInfo(_s(j['id']), _s(j['body']),
      j['visible_to_client'] == true, _s(j['author_name']), DateTime.parse(_s(j['created_at'])).toLocal());
}

class PhotoInfo {
  final String id;
  final String view;
  final String customLabel;
  final DateTime takenOn;
  final String notes;
  final String uploadedByRole;
  final bool canDelete;

  const PhotoInfo(this.id, this.view, this.customLabel, this.takenOn, this.notes, this.uploadedByRole, this.canDelete);

  factory PhotoInfo.fromJson(Map<String, dynamic> j) => PhotoInfo(_s(j['id']), _s(j['view']), _s(j['custom_label']),
      _day(j['taken_on']), _s(j['notes']), _s(j['uploaded_by_role']), j['can_delete'] == true);

  String get viewLabel => view == 'custom' && customLabel.isNotEmpty ? customLabel : (photoViews[view] ?? view);
}

class GymProgressAnalytics {
  final int totalClients;
  final int clientsTrained30d;
  final int clientsWithActiveGoals;
  final int activeGoals;
  final int completedGoals;
  final int sessionsCompleted30d;
  final double? avgSessionsPerActiveClient;
  final List<int> weeklyCompleted;
  final List<int> weeklyNoShows;
  final List<Map<String, dynamic>> trainers;

  const GymProgressAnalytics({
    required this.totalClients,
    required this.clientsTrained30d,
    required this.clientsWithActiveGoals,
    required this.activeGoals,
    required this.completedGoals,
    required this.sessionsCompleted30d,
    required this.avgSessionsPerActiveClient,
    required this.weeklyCompleted,
    required this.weeklyNoShows,
    required this.trainers,
  });

  factory GymProgressAnalytics.fromJson(Map<String, dynamic> j) => GymProgressAnalytics(
        totalClients: _i(j['total_clients']) ?? 0,
        clientsTrained30d: _i(j['clients_trained_30d']) ?? 0,
        clientsWithActiveGoals: _i(j['clients_with_active_goals']) ?? 0,
        activeGoals: _i(j['active_goals']) ?? 0,
        completedGoals: _i(j['completed_goals']) ?? 0,
        sessionsCompleted30d: _i(j['sessions_completed_30d']) ?? 0,
        avgSessionsPerActiveClient: _d(j['avg_sessions_per_active_client_30d']),
        weeklyCompleted: [for (final v in j['weekly_completed'] as List? ?? const []) (v as num).toInt()],
        weeklyNoShows: [for (final v in j['weekly_no_shows'] as List? ?? const []) (v as num).toInt()],
        trainers: [for (final r in j['trainers'] as List? ?? const []) Map<String, dynamic>.from(r as Map)],
      );
}

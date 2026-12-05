import 'scheduling_models.dart';

String _s(Object? v) => v?.toString() ?? '';
DateTime _local(Object? v) => DateTime.parse(_s(v).replaceFirst(RegExp(r'(Z|[+-]\d\d:\d\d)$'), ''));
int? _i(Object? v) => (v as num?)?.toInt();
double? _d(Object? v) => (v as num?)?.toDouble();

const exerciseCategories = {
  'chest': 'Chest',
  'back': 'Back',
  'shoulders': 'Shoulders',
  'arms': 'Arms',
  'legs': 'Legs',
  'core': 'Core',
  'cardio': 'Cardio',
  'full_body': 'Full body',
};

const exerciseMeasures = {
  'weight_reps': 'Weight × reps',
  'reps': 'Reps only',
  'duration': 'Time',
  'duration_distance': 'Time and distance',
};

const sessionTypes = {
  'personal_training': 'Personal training',
  'assessment': 'Assessment',
  'online': 'Online session',
  'group': 'Small group',
  'other': 'Other',
};

String sessionStatusLabel(String status) => switch (status) {
      'scheduled' => 'Scheduled',
      'in_progress' => 'Draft',
      'completed' => 'Completed',
      'cancelled' => 'Cancelled',
      'missed' => 'Missed',
      _ => status,
    };

String attendanceLabel(String attendance) => switch (attendance) {
      'attended' => 'Attended',
      'late' => 'Arrived late',
      'no_show' => 'No-show',
      'cancelled' => 'Cancelled',
      _ => 'Not recorded',
    };

/// "40 kg × 12", "20:00 · 2.5 km", "45 s", "15 reps"
String formatSet(SetData s) {
  final parts = <String>[];
  if (s.weightKg != null && s.reps != null) {
    parts.add('${_num(s.weightKg!)} kg × ${s.reps}');
  } else if (s.reps != null) {
    parts.add('${s.reps} reps');
  }
  if (s.durationSeconds != null) parts.add(formatDuration(s.durationSeconds!));
  if (s.distanceM != null) {
    parts.add(s.distanceM! >= 1000 ? '${_num(s.distanceM! / 1000)} km' : '${_num(s.distanceM!)} m');
  }
  return parts.join(' · ');
}

String formatDuration(int seconds) {
  if (seconds < 60) return '$seconds s';
  final m = seconds ~/ 60, s = seconds % 60;
  return s == 0 ? '$m min' : '$m:${s.toString().padLeft(2, '0')}';
}

String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

class ExerciseInfo {
  final String id;
  final String name;
  final String category;
  final String measure;
  final String muscleGroup;
  final String equipment;
  final String description;
  final String instructions;
  final bool custom;

  const ExerciseInfo({
    required this.id,
    required this.name,
    required this.category,
    required this.measure,
    this.muscleGroup = '',
    this.equipment = '',
    this.description = '',
    this.instructions = '',
    this.custom = false,
  });

  factory ExerciseInfo.fromJson(Map<String, dynamic> j) => ExerciseInfo(
        id: _s(j['id']),
        name: _s(j['name']),
        category: _s(j['category']),
        measure: _s(j['measure']),
        muscleGroup: _s(j['muscle_group']),
        equipment: _s(j['equipment']),
        description: _s(j['description']),
        instructions: _s(j['instructions']),
        custom: j['custom'] == true,
      );
}

/// Editable set values; null means "not recorded".
class SetData {
  int? reps;
  double? weightKg;
  int? durationSeconds;
  double? distanceM;

  SetData({this.reps, this.weightKg, this.durationSeconds, this.distanceM});

  factory SetData.fromJson(Map<String, dynamic> j) => SetData(
        reps: _i(j['reps']),
        weightKg: _d(j['weight_kg']),
        durationSeconds: _i(j['duration_seconds']),
        distanceM: _d(j['distance_m']),
      );

  SetData copy() => SetData(reps: reps, weightKg: weightKg, durationSeconds: durationSeconds, distanceM: distanceM);

  Map<String, dynamic> toJson() => {
        if (reps != null) 'reps': reps,
        if (weightKg != null) 'weight_kg': weightKg,
        if (durationSeconds != null) 'duration_seconds': durationSeconds,
        if (distanceM != null) 'distance_m': distanceM,
      };

  /// What the server will refuse for this measure, or null if the set is fine.
  String? problem(String measure) => switch (measure) {
        'weight_reps' || 'reps' => reps == null ? 'reps' : null,
        'duration' => durationSeconds == null ? 'a time' : null,
        'duration_distance' => durationSeconds == null && distanceM == null ? 'a time or distance' : null,
        _ => null,
      };
}

class SessionExerciseData {
  final String exerciseId;
  final String exerciseName;
  final String measure;
  int? restSeconds;
  String notes;
  final List<SetData> sets;

  SessionExerciseData({
    required this.exerciseId,
    required this.exerciseName,
    required this.measure,
    this.restSeconds,
    this.notes = '',
    required this.sets,
  });

  factory SessionExerciseData.fromJson(Map<String, dynamic> j) => SessionExerciseData(
        exerciseId: _s(j['exercise_id']),
        exerciseName: _s(j['exercise_name']),
        measure: _s(j['measure']),
        restSeconds: _i(j['rest_seconds']),
        notes: _s(j['notes']),
        sets: [for (final s in j['sets'] as List? ?? const []) SetData.fromJson(Map<String, dynamic>.from(s as Map))],
      );

  factory SessionExerciseData.start(ExerciseInfo e) => SessionExerciseData(
        exerciseId: e.id,
        exerciseName: e.name,
        measure: e.measure,
        sets: [SetData()],
      );

  Map<String, dynamic> toJson() => {
        'exercise_id': exerciseId,
        if (restSeconds != null) 'rest_seconds': restSeconds,
        'notes': notes,
        'sets': [for (final s in sets) s.toJson()],
      };
}

class TrainingSessionInfo {
  final String id;
  final String workspaceId;
  final String workspaceName;
  final String trainerMemberId;
  final String trainerName;
  final String clientMemberId;
  final String clientName;
  final String? appointmentId;
  final String startsAt; // UTC instant as sent by the server
  final DateTime localStart;
  final DateTime localEnd;
  final int durationMinutes;
  final String sessionType;
  final String status;
  final String attendance;
  final String notes;
  final String trainerFeedback;
  final String? privateNotes;
  final bool sharedWithClient;
  final bool canEdit;
  final int exerciseCount;
  final int setCount;
  final double totalVolumeKg;
  final List<SessionExerciseData> exercises;

  const TrainingSessionInfo({
    required this.id,
    required this.workspaceId,
    required this.workspaceName,
    required this.trainerMemberId,
    required this.trainerName,
    required this.clientMemberId,
    required this.clientName,
    required this.appointmentId,
    required this.startsAt,
    required this.localStart,
    required this.localEnd,
    required this.durationMinutes,
    required this.sessionType,
    required this.status,
    required this.attendance,
    required this.notes,
    required this.trainerFeedback,
    required this.privateNotes,
    required this.sharedWithClient,
    required this.canEdit,
    required this.exerciseCount,
    required this.setCount,
    required this.totalVolumeKg,
    required this.exercises,
  });

  factory TrainingSessionInfo.fromJson(Map<String, dynamic> j) => TrainingSessionInfo(
        id: _s(j['id']),
        workspaceId: _s(j['workspace_id']),
        workspaceName: _s(j['workspace_name']),
        trainerMemberId: _s(j['trainer_member_id']),
        trainerName: _s(j['trainer_name']),
        clientMemberId: _s(j['client_member_id']),
        clientName: _s(j['client_name']),
        appointmentId: j['appointment_id']?.toString(),
        startsAt: _s(j['starts_at']),
        localStart: _local(j['local_start']),
        localEnd: _local(j['local_end']),
        durationMinutes: _i(j['duration_minutes']) ?? 0,
        sessionType: _s(j['session_type']),
        status: _s(j['status']),
        attendance: _s(j['attendance']),
        notes: _s(j['notes']),
        trainerFeedback: _s(j['trainer_feedback']),
        privateNotes: j['private_notes']?.toString(),
        sharedWithClient: j['shared_with_client'] == true,
        canEdit: j['can_edit'] == true,
        exerciseCount: _i(j['exercise_count']) ?? 0,
        setCount: _i(j['set_count']) ?? 0,
        totalVolumeKg: _d(j['total_volume_kg']) ?? 0,
        exercises: [
          for (final e in j['exercises'] as List? ?? const [])
            SessionExerciseData.fromJson(Map<String, dynamic>.from(e as Map)),
        ],
      );

  bool get isDraft => status == 'scheduled' || status == 'in_progress';

  String get whenLabel => '${shortDate(localStart)}, ${hhmm(localStart)}–${hhmm(localEnd)}';
}

class ConsistencyInfo {
  final int totalCompleted;
  final int thisMonth;
  final List<int> weeklyCounts;
  final int weekStreak;

  const ConsistencyInfo(this.totalCompleted, this.thisMonth, this.weeklyCounts, this.weekStreak);

  factory ConsistencyInfo.fromJson(Map<String, dynamic> j) => ConsistencyInfo(
        _i(j['total_completed']) ?? 0,
        _i(j['this_month']) ?? 0,
        [for (final v in j['weekly_counts'] as List? ?? const []) (v as num).toInt()],
        _i(j['week_streak']) ?? 0,
      );
}

class ToRecordInfo {
  final String appointmentId;
  final String clientName;
  final DateTime localStart;
  final int durationMinutes;

  const ToRecordInfo(this.appointmentId, this.clientName, this.localStart, this.durationMinutes);

  factory ToRecordInfo.fromJson(Map<String, dynamic> j) => ToRecordInfo(
      _s(j['appointment_id']), _s(j['client_name']), _local(j['local_start']), _i(j['duration_minutes']) ?? 60);
}

class TrainingSummaryInfo {
  final int total;
  final int completed;
  final int drafts;
  final int missed;
  final int cancelled;
  final int attended;
  final int late;
  final int noShow;
  final double? attendanceRate;
  final List<Map<String, dynamic>> byTrainer;
  final List<Map<String, dynamic>> byClient;
  final List<TrainingSessionInfo> recent;
  final List<ToRecordInfo> toRecord;

  const TrainingSummaryInfo({
    required this.total,
    required this.completed,
    required this.drafts,
    required this.missed,
    required this.cancelled,
    required this.attended,
    required this.late,
    required this.noShow,
    required this.attendanceRate,
    required this.byTrainer,
    required this.byClient,
    required this.recent,
    required this.toRecord,
  });

  factory TrainingSummaryInfo.fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> rows(String key) =>
        [for (final r in j[key] as List? ?? const []) Map<String, dynamic>.from(r as Map)];
    return TrainingSummaryInfo(
      total: _i(j['total']) ?? 0,
      completed: _i(j['completed']) ?? 0,
      drafts: _i(j['drafts']) ?? 0,
      missed: _i(j['missed']) ?? 0,
      cancelled: _i(j['cancelled']) ?? 0,
      attended: _i(j['attended']) ?? 0,
      late: _i(j['late']) ?? 0,
      noShow: _i(j['no_show']) ?? 0,
      attendanceRate: _d(j['attendance_rate']),
      byTrainer: rows('by_trainer'),
      byClient: rows('by_client'),
      recent: [for (final r in rows('recent')) TrainingSessionInfo.fromJson(r)],
      toRecord: [for (final r in rows('to_record')) ToRecordInfo.fromJson(r)],
    );
  }
}

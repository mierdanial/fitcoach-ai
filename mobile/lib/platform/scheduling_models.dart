import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

// Times from the server come in two forms:
// - `startsAt` (UTC instant) is sent back unchanged when booking a slot;
// - `localStart` is the wall-clock time in the workspace's time zone, which
//   is what trainers and clients see. No time zone maths happens in the app.

String _s(Object? v) => v?.toString() ?? '';
DateTime _local(Object? v) => DateTime.parse(_s(v).replaceFirst(RegExp(r'(Z|[+-]\d\d:\d\d)$'), ''));
DateTime? _localOrNull(Object? v) => v == null ? null : _local(v);

const weekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const weekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

String hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// "Sat 6 Dec"
String shortDate(DateTime d) => '${weekdayShort[d.weekday - 1]} ${d.day} ${monthNames[d.month - 1].substring(0, 3)}';

/// "Saturday, 6 December 2026"
String longDate(DateTime d) =>
    '${weekdayNames[d.weekday - 1]}, ${d.day} ${monthNames[d.month - 1]} ${d.year}';

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

String durationLabel(int minutes) => minutes % 60 == 0
    ? '${minutes ~/ 60} h'
    : minutes > 60
        ? '${minutes ~/ 60} h ${minutes % 60} min'
        : '$minutes min';

class WeeklyWindowInfo {
  final int weekday; // Monday = 0
  final String start; // HH:MM
  final String end;
  const WeeklyWindowInfo(this.weekday, this.start, this.end);

  Map<String, dynamic> toJson() => {'weekday': weekday, 'start': start, 'end': end};
}

class BlockInfo {
  final String id;
  final DateTime localStart;
  final DateTime localEnd;
  final String reason;
  const BlockInfo(this.id, this.localStart, this.localEnd, this.reason);

  bool get isFullDays => localStart.hour == 0 && localStart.minute == 0 &&
      localEnd.hour == 0 && localEnd.minute == 0;

  String get label {
    if (isFullDays) {
      final last = localEnd.subtract(const Duration(days: 1));
      return dateOnly(last) == dateOnly(localStart)
          ? shortDate(localStart)
          : '${shortDate(localStart)} – ${shortDate(last)}';
    }
    return '${shortDate(localStart)}, ${hhmm(localStart)}–${hhmm(localEnd)}';
  }
}

class AvailabilityInfo {
  final String trainerMemberId;
  final String trainerName;
  final String timezone;
  final int slotMinutes;
  final List<int> durations;
  final int minNoticeMinutes;
  final int maxDaysAhead;
  final List<WeeklyWindowInfo> weekly;
  final List<BlockInfo> blocks;
  final int affectedBookings;

  const AvailabilityInfo({
    required this.trainerMemberId,
    required this.trainerName,
    required this.timezone,
    required this.slotMinutes,
    required this.durations,
    required this.minNoticeMinutes,
    required this.maxDaysAhead,
    required this.weekly,
    required this.blocks,
    this.affectedBookings = 0,
  });

  factory AvailabilityInfo.fromJson(Map<String, dynamic> j) => AvailabilityInfo(
        trainerMemberId: _s(j['trainer_member_id']),
        trainerName: _s(j['trainer_name']),
        timezone: _s(j['timezone']),
        slotMinutes: (j['slot_minutes'] as num).toInt(),
        durations: [for (final d in j['durations'] as List) (d as num).toInt()],
        minNoticeMinutes: (j['min_notice_minutes'] as num).toInt(),
        maxDaysAhead: (j['max_days_ahead'] as num).toInt(),
        weekly: [
          for (final w in j['weekly'] as List)
            WeeklyWindowInfo((w['weekday'] as num).toInt(), _s(w['start']), _s(w['end'])),
        ],
        blocks: [
          for (final b in j['blocks'] as List)
            BlockInfo(_s(b['id']), _local(b['local_start']), _local(b['local_end']), _s(b['reason'])),
        ],
        affectedBookings: (j['affected_bookings'] as num?)?.toInt() ?? 0,
      );
}

class SlotInfo {
  final String startsAt; // UTC ISO string, sent back as-is when booking
  final DateTime localStart;
  final DateTime localEnd;
  const SlotInfo(this.startsAt, this.localStart, this.localEnd);

  factory SlotInfo.fromJson(Map<String, dynamic> j) =>
      SlotInfo(_s(j['starts_at']), _local(j['local_start']), _local(j['local_end']));
}

class BookableTrainer {
  final String memberId;
  final String name;
  final List<int> durations;
  const BookableTrainer(this.memberId, this.name, this.durations);

  factory BookableTrainer.fromJson(Map<String, dynamic> j) => BookableTrainer(
        _s(j['member_id']),
        _s(j['name']),
        [for (final d in j['durations'] as List) (d as num).toInt()],
      );
}

class AppointmentEventInfo {
  final String action;
  final String? fromStatus;
  final String toStatus;
  final String note;
  final String actorName;
  final DateTime at;
  const AppointmentEventInfo(
      this.action, this.fromStatus, this.toStatus, this.note, this.actorName, this.at);

  String get label => switch (action) {
        'requested' => '$actorName requested this session',
        'booked' => '$actorName booked this session',
        'approved' => '$actorName confirmed',
        'rejected' => '$actorName declined the request',
        'withdrawn' => '$actorName withdrew the request',
        'cancelled' => '$actorName cancelled',
        'cancel_requested' => '$actorName asked to cancel',
        'cancel_declined' => '$actorName kept the session',
        'reschedule_requested' => '$actorName asked to move it',
        'reschedule_declined' => '$actorName kept the original time',
        'rescheduled' => '$actorName moved the session',
        'time_changed' => '$actorName changed the requested time',
        'completed' => '$actorName marked it done',
        'notes_updated' => '$actorName updated notes',
        _ => '$actorName: $action',
      };
}

class AppointmentInfo {
  final String id;
  final String workspaceId;
  final String workspaceName;
  final String timezone;
  final String trainerMemberId;
  final String trainerName;
  final String clientMemberId;
  final String clientName;
  final DateTime localStart;
  final DateTime localEnd;
  final int durationMinutes;
  final String status;
  final String clientNote;
  final String? trainerNotes;
  final String? changeRequest; // cancel | reschedule
  final DateTime? requestedLocalStart;
  final DateTime? requestedLocalEnd;
  final String changeReason;
  final String? rescheduledFromId;
  final bool canManage;
  final List<AppointmentEventInfo> history;

  const AppointmentInfo({
    required this.id,
    required this.workspaceId,
    required this.workspaceName,
    required this.timezone,
    required this.trainerMemberId,
    required this.trainerName,
    required this.clientMemberId,
    required this.clientName,
    required this.localStart,
    required this.localEnd,
    required this.durationMinutes,
    required this.status,
    required this.clientNote,
    required this.trainerNotes,
    required this.changeRequest,
    required this.requestedLocalStart,
    required this.requestedLocalEnd,
    required this.changeReason,
    required this.rescheduledFromId,
    required this.canManage,
    required this.history,
  });

  factory AppointmentInfo.fromJson(Map<String, dynamic> j) => AppointmentInfo(
        id: _s(j['id']),
        workspaceId: _s(j['workspace_id']),
        workspaceName: _s(j['workspace_name']),
        timezone: _s(j['timezone']),
        trainerMemberId: _s(j['trainer_member_id']),
        trainerName: _s(j['trainer_name']),
        clientMemberId: _s(j['client_member_id']),
        clientName: _s(j['client_name']),
        localStart: _local(j['local_start']),
        localEnd: _local(j['local_end']),
        durationMinutes: (j['duration_minutes'] as num).toInt(),
        status: _s(j['status']),
        clientNote: _s(j['client_note']),
        trainerNotes: j['trainer_notes']?.toString(),
        changeRequest: j['change_request']?.toString(),
        requestedLocalStart: _localOrNull(j['requested_local_start']),
        requestedLocalEnd: _localOrNull(j['requested_local_end']),
        changeReason: _s(j['change_reason']),
        rescheduledFromId: j['rescheduled_from_id']?.toString(),
        canManage: j['can_manage'] == true,
        history: [
          for (final e in j['history'] as List? ?? const [])
            AppointmentEventInfo(_s(e['action']), e['from_status']?.toString(), _s(e['to_status']),
                _s(e['note']), _s(e['actor_name']), DateTime.parse(_s(e['at'])).toLocal()),
        ],
      );

  bool get isActive => status == 'pending' || status == 'confirmed';

  String get timeLabel => '${hhmm(localStart)}–${hhmm(localEnd)}';
}

/// Label and colour for each appointment status, plus open change requests.
(String, Color) statusStyle(AppointmentInfo a) {
  if (a.status == 'confirmed' && a.changeRequest == 'cancel') {
    return ('Cancellation requested', FitCoachColors.warning);
  }
  if (a.status == 'confirmed' && a.changeRequest == 'reschedule') {
    return ('New time requested', FitCoachColors.warning);
  }
  return switch (a.status) {
    'pending' => ('Pending', FitCoachColors.warning),
    'confirmed' => ('Confirmed', FitCoachColors.success),
    'completed' => ('Completed', FitCoachColors.teal),
    'cancelled' => ('Cancelled', FitCoachColors.textMuted),
    'rejected' => ('Declined', FitCoachColors.danger),
    'rescheduled' => ('Moved', FitCoachColors.textMuted),
    _ => (a.status, FitCoachColors.textMuted),
  };
}

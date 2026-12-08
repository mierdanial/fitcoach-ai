import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';
import '../platform_controller.dart';
import '../scheduling_models.dart';
import 'platform_ui.dart';
import '../../ui/components.dart';

/// Pick a date, then one of the trainer's free start times. Only times the
/// server says are free are offered; the server checks again on booking.
class SlotPicker extends ConsumerStatefulWidget {
  final String workspaceId;
  final String trainerMemberId;
  final int duration;
  final ValueChanged<SlotInfo?> onSelected;
  final int days;

  const SlotPicker({
    super.key,
    required this.workspaceId,
    required this.trainerMemberId,
    required this.duration,
    required this.onSelected,
    this.days = 28,
  });

  @override
  ConsumerState<SlotPicker> createState() => _SlotPickerState();
}

class _SlotPickerState extends ConsumerState<SlotPicker> {
  late Future<List<SlotInfo>> _future = _load();
  DateTime? _day;
  SlotInfo? _slot;

  Future<List<SlotInfo>> _load() {
    final today = dateOnly(DateTime.now());
    return ref.read(platformApiProvider).slots(widget.workspaceId, widget.trainerMemberId,
        from: today, to: today.add(Duration(days: widget.days - 1)), duration: widget.duration);
  }

  @override
  void didUpdateWidget(covariant SlotPicker old) {
    super.didUpdateWidget(old);
    if (old.duration != widget.duration || old.trainerMemberId != widget.trainerMemberId) {
      setState(() {
        _future = _load();
        _slot = null;
      });
      widget.onSelected(null);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<SlotInfo>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const PageSkeleton(rows: 3);
          }
          if (snapshot.hasError) {
            return PlatformMessage(error: true, 
              icon: Icons.cloud_off_outlined,
              title: 'Could not load free times',
              body: '${snapshot.error}',
              actionLabel: 'Try again',
              onAction: () => setState(() => _future = _load()),
            );
          }
          final slots = snapshot.data!;
          if (slots.isEmpty) {
            return const PlatformMessage(
              icon: Icons.event_busy,
              title: 'No free times',
              body: 'There are no free times in the next few weeks. Try another session length, '
                  'or ask your trainer to open more hours.',
            );
          }
          final byDay = <DateTime, List<SlotInfo>>{};
          for (final s in slots) {
            byDay.putIfAbsent(dateOnly(s.localStart), () => []).add(s);
          }
          final days = byDay.keys.toList()..sort();
          final day = _day != null && byDay.containsKey(_day) ? _day! : days.first;
          final theme = Theme.of(context).textTheme;
          final periods = <(String, List<SlotInfo>)>[
            ('Morning', [for (final s in byDay[day]!) if (s.localStart.hour < 12) s]),
            ('Afternoon', [for (final s in byDay[day]!) if (s.localStart.hour >= 12 && s.localStart.hour < 17) s]),
            ('Evening', [for (final s in byDay[day]!) if (s.localStart.hour >= 17) s]),
          ];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(longDate(day), style: theme.titleSmall),
              const SizedBox(height: 10),
              SizedBox(
                height: 62,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: days.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final d = days[i];
                    final selected = d == day;
                    final fg = selected ? Colors.white : FitCoachColors.textPrimary;
                    return Material(
                      color: selected ? FitCoachColors.primary : FitCoachColors.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(FcRadius.md),
                        side: BorderSide(color: selected ? FitCoachColors.primary : FitCoachColors.border),
                      ),
                      child: InkWell(
                        key: Key('day-${isoDate(d)}'),
                        borderRadius: BorderRadius.circular(FcRadius.md),
                        onTap: () => setState(() {
                          _day = d;
                          _slot = null;
                          widget.onSelected(null);
                        }),
                        child: SizedBox(
                          width: 54,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(weekdayShort[d.weekday - 1],
                                  style: theme.labelSmall?.copyWith(color: selected ? Colors.white70 : FitCoachColors.textMuted)),
                              const SizedBox(height: 2),
                              Text('${d.day}', style: theme.titleMedium?.copyWith(color: fg)),
                              Text(monthNames[d.month - 1].substring(0, 3),
                                  style: theme.labelSmall?.copyWith(color: selected ? Colors.white70 : FitCoachColors.textMuted, fontSize: 10)),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              for (final (label, list) in periods)
                if (list.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(label, style: theme.labelMedium),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in list)
                        ChoiceChip(
                          key: Key('slot-${hhmm(s.localStart)}'),
                          showCheckmark: false,
                          label: Text(hhmm(s.localStart)),
                          selected: _slot == s,
                          onSelected: (_) {
                            setState(() => _slot = s);
                            widget.onSelected(s);
                          },
                        ),
                    ],
                  ),
                ],
            ],
          );
        },
      );
}

/// Bottom sheet with an appointment's details, history and the actions the
/// viewer may take. Returns true if the appointment changed.
Future<bool> showAppointmentSheet(BuildContext context, AppointmentInfo appointment) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => AppointmentSheet(initial: appointment),
    ) ==
    true;

class AppointmentSheet extends ConsumerStatefulWidget {
  final AppointmentInfo initial;
  const AppointmentSheet({super.key, required this.initial});

  @override
  ConsumerState<AppointmentSheet> createState() => _AppointmentSheetState();
}

class _AppointmentSheetState extends ConsumerState<AppointmentSheet> {
  late AppointmentInfo _a = widget.initial;
  bool _busy = false;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final fresh = await ref.read(platformApiProvider).appointment(_a.workspaceId, _a.id);
      if (mounted) setState(() => _a = fresh);
    } catch (_) {
      // Keep the list's copy; actions will surface any server error.
    }
  }

  Future<void> _run(Future<AppointmentInfo> Function() call, String done) async {
    setState(() => _busy = true);
    AppointmentInfo? result;
    final ok = await runGuarded(context, () async => result = await call());
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok && result != null) {
      setState(() {
        _a = result!;
        _changed = true;
      });
      showMessage(context, done);
    }
  }

  Future<String?> _askText(String title, String hint, {String initial = '', int max = 500}) =>
      promptText(context, title: title, hint: hint, initial: initial, maxLength: max, maxLines: max > 500 ? 6 : 3);

  Future<void> _action(String action, String title, String hint, String done) async {
    final reason = await _askText(title, hint);
    if (reason == null || !mounted) return;
    await _run(() => ref.read(platformApiProvider).appointmentAction(_a.workspaceId, _a.id, action, reason: reason), done);
  }

  Future<void> _reschedule() async {
    final picked = await showModalBottomSheet<(SlotInfo, int)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _RescheduleSheet(appointment: _a),
    );
    if (picked == null || !mounted) return;
    final (slot, duration) = picked;
    await _run(
      () => ref.read(platformApiProvider).reschedule(_a.workspaceId, _a.id, startsAt: slot.startsAt, durationMinutes: duration),
      _a.canManage
          ? 'Moved to ${shortDate(slot.localStart)} ${hhmm(slot.localStart)}.'
          : _a.status == 'pending'
              ? 'Request changed to ${shortDate(slot.localStart)} ${hhmm(slot.localStart)}.'
              : 'New time requested. Your trainer will confirm.',
    );
  }

  List<Widget> _actions() {
    final api = ref.read(platformApiProvider);
    final a = _a;
    final started = !a.localStart.isAfter(DateTime.now());
    Widget button(String label, VoidCallback onTap, {bool primary = false, bool danger = false}) => primary
        ? FcPrimaryButton(label: label, loading: _busy, onPressed: _busy ? null : onTap)
        : OutlinedButton(
            onPressed: _busy ? null : onTap,
            style: danger
                ? OutlinedButton.styleFrom(
                    foregroundColor: FitCoachColors.dangerText,
                    backgroundColor: FitCoachColors.dangerTint,
                    side: BorderSide(color: FitCoachColors.danger.withValues(alpha: 0.3)))
                : null,
            child: Text(label));

    if (a.canManage) {
      return [
        if (a.status == 'pending') ...[
          button('Approve', () => _run(() => api.appointmentAction(a.workspaceId, a.id, 'approve'), 'Session confirmed.'),
              primary: true),
          button('Decline', danger: true, () => _action('reject', 'Decline this request?', 'Reason (shown to the client)', 'Request declined.')),
        ],
        if (a.status == 'confirmed' && a.changeRequest != null) ...[
          button(a.changeRequest == 'cancel' ? 'Accept cancellation' : 'Accept new time',
              () => _run(() => api.respondToChange(a.workspaceId, a.id, accept: true), 'Request accepted.'),
              primary: true),
          button('Keep as booked', () => _run(() => api.respondToChange(a.workspaceId, a.id, accept: false), 'Session kept.')),
        ],
        if (a.status == 'confirmed' && started)
          button('Mark as done', () => _run(() => api.appointmentAction(a.workspaceId, a.id, 'complete'), 'Marked as done.'),
              primary: a.changeRequest == null),
        if (a.isActive && !started) button('Reschedule', _reschedule),
        if (a.isActive) button('Cancel session', danger: true, () => _action('cancel', 'Cancel this session?', 'Reason (shown to the client)', 'Session cancelled.')),
        button(a.trainerNotes?.isNotEmpty == true ? 'Edit notes' : 'Add notes', () async {
          final notes = await _askText('Session notes', 'Only you and gym staff can see these', initial: a.trainerNotes ?? '', max: 2000);
          if (notes == null || !mounted) return;
          await _run(() => api.saveNotes(a.workspaceId, a.id, notes), 'Notes saved.');
        }),
      ];
    }
    if (!a.isActive || started) return const [];
    if (a.changeRequest != null) {
      return [Text(a.changeRequest == 'cancel' ? 'Waiting for your trainer to confirm the cancellation.' : 'Waiting for your trainer to confirm the new time.',
          style: const TextStyle(color: FitCoachColors.warning))];
    }
    return [
      button(a.status == 'pending' ? 'Change time' : 'Request a new time', _reschedule),
      button(
        a.status == 'pending' ? 'Withdraw request' : 'Request cancellation',
        () => _action('cancel', a.status == 'pending' ? 'Withdraw this request?' : 'Ask to cancel?',
            'Reason (optional)', a.status == 'pending' ? 'Request withdrawn.' : 'Cancellation requested.'),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    final theme = Theme.of(context).textTheme;
    final (label, color) = statusStyle(a);
    final staff = a.canManage;
    final name = staff ? a.clientName : a.trainerName;
    final email = staff ? a.clientEmail : (a.trainerEmail.isEmpty ? null : a.trainerEmail);
    final actions = _actions();
    final cells = <(String, String)>[
      staff ? ('Trainer', a.trainerName) : ('Where', a.workspaceName),
      ('Date', shortDate(a.localStart)),
      ('Time', a.timeLabel),
      ('Duration', durationLabel(a.durationMinutes)),
      if (staff) ('Where', a.workspaceName),
    ];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        builder: (context, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: theme.titleLarge),
                      if (email != null && email.isNotEmpty) Text(email, style: theme.bodySmall),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                StatusBadge(label, color: color),
              ],
            ),
            const SizedBox(height: 12),
            if (staff && a.conflict != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: NoticeBanner(
                  icon: Icons.warning_amber_rounded,
                  color: FitCoachColors.warning,
                  title: 'Conflict: ${conflictLabel(a.conflict!)}. Reschedule or cancel it.',
                ),
              ),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              decoration: BoxDecoration(
                color: FitCoachColors.background,
                borderRadius: BorderRadius.circular(FcRadius.md),
                border: Border.all(color: FitCoachColors.border),
              ),
              child: LayoutBuilder(
                builder: (context, c) => Wrap(
                  children: [
                    for (final (k, v) in cells)
                      SizedBox(
                        width: c.maxWidth / 2,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 8, right: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(k, style: theme.bodySmall),
                              Text(v, style: theme.titleSmall),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (a.changeRequest == 'reschedule' && a.requestedLocalStart != null)
              _block('Requested time',
                  '${shortDate(a.requestedLocalStart!)}, ${hhmm(a.requestedLocalStart!)}–${hhmm(a.requestedLocalEnd!)}'),
            if (a.changeReason.isNotEmpty && a.changeRequest != null) _block('Reason', a.changeReason),
            if (a.clientNote.isNotEmpty) _block('Client note', a.clientNote),
            if (staff && (a.trainerNotes ?? '').isNotEmpty) _block('Trainer notes', a.trainerNotes!, icon: Icons.lock_outline),
            if (a.history.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('History', style: theme.labelMedium),
              const SizedBox(height: 4),
              for (final e in a.history)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(e.label, style: theme.bodyLarge),
                      Text('${shortDate(e.at)} ${hhmm(e.at)}${e.note.isEmpty ? '' : ' · "${e.note}"'}',
                          style: theme.bodySmall),
                    ],
                  ),
                ),
            ] else if (a.updatedAt != null)
              _block('Last updated', '${shortDate(a.updatedAt!)} ${hhmm(a.updatedAt!)}'),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 16),
              for (final w in actions) Padding(padding: const EdgeInsets.only(bottom: 8), child: w),
            ],
          ],
        ),
      ),
    );
  }

  Widget _block(String label, String value, {IconData? icon}) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 13, color: FitCoachColors.textMuted),
                  const SizedBox(width: 4),
                ],
                Text(label, style: Theme.of(context).textTheme.labelMedium),
              ],
            ),
            const SizedBox(height: 2),
            Text(value, style: Theme.of(context).textTheme.bodyLarge),
          ],
        ),
      );
}

class _RescheduleSheet extends StatefulWidget {
  final AppointmentInfo appointment;
  const _RescheduleSheet({required this.appointment});

  @override
  State<_RescheduleSheet> createState() => _RescheduleSheetState();
}

class _RescheduleSheetState extends State<_RescheduleSheet> {
  SlotInfo? _slot;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Choose a new time', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text('${durationLabel(widget.appointment.durationMinutes)} with ${widget.appointment.trainerName}',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            SlotPicker(
              workspaceId: widget.appointment.workspaceId,
              trainerMemberId: widget.appointment.trainerMemberId,
              duration: widget.appointment.durationMinutes,
              onSelected: (s) => setState(() => _slot = s),
            ),
            const SizedBox(height: 16),
            FcPrimaryButton(
              label: _slot == null ? 'Pick a time' : 'Use ${shortDate(_slot!.localStart)} ${hhmm(_slot!.localStart)}',
              onPressed: _slot == null ? null : () => Navigator.pop(context, (_slot!, widget.appointment.durationMinutes)),
            ),
          ],
        ),
      );
}

/// Compact appointment row used in calendars and lists: a status-coloured
/// edge, who and when, and the status badge. Inside an [AppointmentGroup]
/// rows share one card; on their own each row is its own card.
class AppointmentTile extends StatelessWidget {
  final AppointmentInfo appointment;
  final bool showTrainer;
  final bool showClient;
  final bool showDate;
  final VoidCallback onTap;
  final bool grouped;

  const AppointmentTile({
    super.key,
    required this.appointment,
    required this.onTap,
    this.showTrainer = false,
    this.showClient = true,
    this.showDate = false,
    this.grouped = false,
  });

  @override
  Widget build(BuildContext context) {
    final a = appointment;
    final theme = Theme.of(context).textTheme;
    final (label, color) = statusStyle(a);
    final title = showClient
        ? a.clientName
        : showTrainer
            ? 'Session with ${a.trainerName}'
            : a.workspaceName;
    final details = [
      if (showDate) shortDate(a.localStart),
      '${hhmm(a.localStart)}–${hhmm(a.localEnd)}',
      if (showClient && showTrainer) a.trainerName,
    ].join(' · ');
    final row = InkWell(
      onTap: onTap,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: color),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.titleSmall),
                          const SizedBox(height: 2),
                          Text(details, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodySmall),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        StatusBadge(label, color: color),
                        if (a.conflict != null) ...[
                          const SizedBox(height: 4),
                          const StatusBadge('Conflict', color: FitCoachColors.danger),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (grouped) return row;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: FcCard(padding: EdgeInsets.zero, child: ClipRRect(borderRadius: BorderRadius.circular(FcRadius.lg), child: row)),
    );
  }
}

/// Several appointment rows in one card, divided by hairlines.
class AppointmentGroup extends StatelessWidget {
  final List<AppointmentTile> tiles;

  const AppointmentGroup({super.key, required this.tiles});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: FcCard(
          padding: EdgeInsets.zero,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(FcRadius.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, t) in tiles.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  t,
                ],
              ],
            ),
          ),
        ),
      );
}

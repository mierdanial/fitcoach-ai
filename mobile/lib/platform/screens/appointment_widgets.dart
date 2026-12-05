import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';
import '../platform_controller.dart';
import '../scheduling_models.dart';
import 'platform_ui.dart';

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
            return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
          }
          if (snapshot.hasError) {
            return PlatformMessage(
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
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(longDate(day), style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              SizedBox(
                height: 64,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: days.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final d = days[i];
                    final selected = d == day;
                    return ChoiceChip(
                      key: Key('day-${isoDate(d)}'),
                      selected: selected,
                      onSelected: (_) => setState(() {
                        _day = d;
                        _slot = null;
                        widget.onSelected(null);
                      }),
                      label: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(weekdayShort[d.weekday - 1]),
                          Text('${d.day} ${monthNames[d.month - 1].substring(0, 3)}',
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in byDay[day]!)
                    ChoiceChip(
                      key: Key('slot-${hhmm(s.localStart)}'),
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
    Widget button(String label, VoidCallback onTap, {bool primary = false}) => primary
        ? FcPrimaryButton(label: label, icon: Icons.check, loading: _busy, onPressed: _busy ? null : onTap)
        : OutlinedButton(onPressed: _busy ? null : onTap, child: Text(label));

    if (a.canManage) {
      return [
        if (a.status == 'pending') ...[
          button('Approve', () => _run(() => api.appointmentAction(a.workspaceId, a.id, 'approve'), 'Session confirmed.'),
              primary: true),
          button('Decline', () => _action('reject', 'Decline this request?', 'Reason (shown to the client)', 'Request declined.')),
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
        if (a.isActive) button('Cancel session', () => _action('cancel', 'Cancel this session?', 'Reason (shown to the client)', 'Session cancelled.')),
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
    final (label, color) = statusStyle(a);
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
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          children: [
            Row(
              children: [
                Expanded(child: Text(longDate(a.localStart), style: Theme.of(context).textTheme.titleLarge)),
                StatusPill(label, color: color),
              ],
            ),
            const SizedBox(height: 4),
            Text('${a.timeLabel} · ${durationLabel(a.durationMinutes)}',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(color: FitCoachColors.highlight)),
            const SizedBox(height: 12),
            if (a.canManage && a.conflict != null)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: FitCoachColors.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: FitCoachColors.warning.withValues(alpha: 0.5)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded, color: FitCoachColors.warning),
                    const SizedBox(width: 10),
                    Expanded(child: Text('Conflict: ${conflictLabel(a.conflict!)}. Reschedule or cancel it.')),
                  ],
                ),
              ),
            _row(Icons.sports_gymnastics, 'Trainer',
                a.trainerEmail.isEmpty ? a.trainerName : '${a.trainerName}\n${a.trainerEmail}'),
            _row(Icons.person_outline, 'Client',
                a.clientEmail == null ? a.clientName : '${a.clientName}\n${a.clientEmail}'),
            _row(Icons.store_mall_directory_outlined, 'Where', a.workspaceName),
            if (a.changeRequest == 'reschedule' && a.requestedLocalStart != null)
              _row(Icons.update, 'Requested time',
                  '${shortDate(a.requestedLocalStart!)}, ${hhmm(a.requestedLocalStart!)}–${hhmm(a.requestedLocalEnd!)}'),
            if (a.changeReason.isNotEmpty && a.changeRequest != null) _row(Icons.chat_bubble_outline, 'Reason', a.changeReason),
            if (a.clientNote.isNotEmpty) _row(Icons.notes, 'Client note', a.clientNote),
            if (a.canManage && (a.trainerNotes ?? '').isNotEmpty) _row(Icons.lock_outline, 'Trainer notes', a.trainerNotes!),
            if (a.updatedAt != null) _row(Icons.history, 'Last updated', '${shortDate(a.updatedAt!)} ${hhmm(a.updatedAt!)}'),
            const SizedBox(height: 16),
            ...[for (final w in _actions()) Padding(padding: const EdgeInsets.only(bottom: 8), child: w)],
            if (a.history.isNotEmpty) ...[
              const SizedBox(height: 12),
              const FcHeading('History'),
              FcCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final e in a.history)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.label),
                            Text(
                              '${shortDate(e.at)} ${hhmm(e.at)}${e.note.isEmpty ? '' : ' · "${e.note}"'}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(IconData icon, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: FitCoachColors.textMuted),
            const SizedBox(width: 10),
            SizedBox(width: 110, child: Text(label, style: Theme.of(context).textTheme.bodySmall)),
            Expanded(child: Text(value)),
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

/// Compact appointment row used in calendars and lists.
class AppointmentTile extends StatelessWidget {
  final AppointmentInfo appointment;
  final bool showTrainer;
  final bool showClient;
  final bool showDate;
  final VoidCallback onTap;

  const AppointmentTile({
    super.key,
    required this.appointment,
    required this.onTap,
    this.showTrainer = false,
    this.showClient = true,
    this.showDate = false,
  });

  @override
  Widget build(BuildContext context) {
    final a = appointment;
    final (label, color) = statusStyle(a);
    final who = [if (showClient) a.clientName, if (showTrainer) 'with ${a.trainerName}'].join(' ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: FcCard(
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(0, 0, 12, 0),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 5, color: color),
              const SizedBox(width: 12),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: SizedBox(
                  width: 56,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(hhmm(a.localStart), style: Theme.of(context).textTheme.titleSmall),
                      Text(hhmm(a.localEnd), style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(who.isEmpty ? a.workspaceName : who,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
                      if (showDate) Text(shortDate(a.localStart), style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          StatusPill(label, color: color),
                          if (a.conflict != null)
                            const StatusPill('Conflict', color: FitCoachColors.danger),
                          StatusPill(durationLabel(a.durationMinutes), color: FitCoachColors.textMuted),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

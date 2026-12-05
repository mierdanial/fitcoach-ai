import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';
import '../platform_controller.dart';
import '../scheduling_models.dart';
import 'platform_ui.dart';

/// Weekly hours, session settings and blocked dates for one trainer.
/// Opened by the trainer, or by a gym owner/manager for any trainer.
class AvailabilityScreen extends ConsumerStatefulWidget {
  final String workspaceId;
  final String trainerMemberId;
  final String? trainerName;

  const AvailabilityScreen({
    super.key,
    required this.workspaceId,
    required this.trainerMemberId,
    this.trainerName,
  });

  @override
  ConsumerState<AvailabilityScreen> createState() => _AvailabilityScreenState();
}

class _AvailabilityScreenState extends ConsumerState<AvailabilityScreen> {
  static const _lengths = [30, 45, 60, 90, 120];
  static const _intervals = [15, 30, 60];
  static const _notices = [0, 60, 120, 240, 720, 1440, 2880];
  static const _windows = [7, 14, 30, 60, 90];
  static const _buffers = [0, 5, 10, 15, 30];

  AvailabilityInfo? _loaded;
  Object? _error;
  bool _saving = false;
  bool _dirty = false;

  final _weekly = <int, List<WeeklyWindowInfo>>{};
  List<int> _durations = [60];
  int _interval = 30;
  int _notice = 120;
  int _window = 60;
  int _buffer = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      _apply(await ref.read(platformApiProvider).availability(widget.workspaceId, widget.trainerMemberId));
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  void _apply(AvailabilityInfo info) {
    if (!mounted) return;
    setState(() {
      _loaded = info;
      _weekly
        ..clear()
        ..addAll({for (var d = 0; d < 7; d++) d: info.weekly.where((w) => w.weekday == d).toList()});
      _durations = [...info.durations];
      _interval = info.slotMinutes;
      _notice = info.minNoticeMinutes;
      _window = info.maxDaysAhead;
      _buffer = info.bufferMinutes;
      _dirty = false;
    });
  }

  String get _api => widget.workspaceId;

  Future<void> _save() async {
    setState(() => _saving = true);
    final ok = await runGuarded(context, () async {
      _apply(await ref.read(platformApiProvider).saveAvailability(_api, widget.trainerMemberId,
          slotMinutes: _interval,
          durations: _durations,
          minNoticeMinutes: _notice,
          maxDaysAhead: _window,
          bufferMinutes: _buffer,
          weekly: [for (final list in _weekly.values) ...list]));
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) showMessage(context, 'Availability saved.');
  }

  Future<String?> _pickTime(String help, TimeOfDay initial) async {
    final picked = await showTimePicker(context: context, initialTime: initial, helpText: help);
    if (picked == null) return null;
    return '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _addHours(int weekday) async {
    final start = await _pickTime('Starts at', const TimeOfDay(hour: 9, minute: 0));
    if (start == null || !mounted) return;
    final end = await _pickTime('Ends at', const TimeOfDay(hour: 17, minute: 0));
    if (end == null || !mounted) return;
    if (end.compareTo(start) <= 0) {
      showMessage(context, 'The end time must be after the start time.');
      return;
    }
    final day = [..._weekly[weekday]!];
    final overlaps = day.any((w) => start.compareTo(w.end) < 0 && w.start.compareTo(end) < 0);
    if (overlaps) {
      showMessage(context, 'Those hours overlap hours you already set for ${weekdayNames[weekday]}.');
      return;
    }
    day
      ..add(WeeklyWindowInfo(weekday, start, end))
      ..sort((a, b) => a.start.compareTo(b.start));
    setState(() {
      _weekly[weekday] = day;
      _dirty = true;
    });
  }

  Future<void> _blockDates() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: dateOnly(now),
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Days you are unavailable',
    );
    if (range == null || !mounted) return;
    final reason = await _askReason();
    if (reason == null || !mounted) return;
    await _afterBlock(() => ref.read(platformApiProvider).addBlock(_api, widget.trainerMemberId,
        startDate: range.start, endDate: range.end, reason: reason));
  }

  Future<void> _blockPartDay() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      firstDate: dateOnly(now),
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Date',
    );
    if (date == null || !mounted) return;
    final start = await _pickTime('Unavailable from', const TimeOfDay(hour: 12, minute: 0));
    if (start == null || !mounted) return;
    final end = await _pickTime('Unavailable until', const TimeOfDay(hour: 14, minute: 0));
    if (end == null || !mounted) return;
    final reason = await _askReason();
    if (reason == null || !mounted) return;
    await _afterBlock(() => ref.read(platformApiProvider).addBlock(_api, widget.trainerMemberId,
        startDate: date, startTime: start, endTime: end, reason: reason));
  }

  Future<void> _afterBlock(Future<AvailabilityInfo> Function() call) async {
    AvailabilityInfo? info;
    final ok = await runGuarded(context, () async => info = await call());
    if (!ok || info == null || !mounted) return;
    // Keep unsaved hour edits; only refresh the blocks list.
    setState(() => _loaded = info);
    showMessage(
      context,
      info!.affectedBookings > 0
          ? 'Blocked. ${info!.affectedBookings} existing booking'
              '${info!.affectedBookings == 1 ? ' falls' : 's fall'} in that time; '
              'cancel or move ${info!.affectedBookings == 1 ? 'it' : 'them'} from the schedule.'
          : 'Time blocked. Clients can no longer book it.',
    );
  }

  Future<String?> _askReason() => promptText(context,
      title: 'Reason (optional)', hint: 'e.g. Holiday, course', confirm: 'Block', maxLength: 200, maxLines: 1);

  Future<void> _deleteBlock(BlockInfo block) async {
    AvailabilityInfo? info;
    final ok = await runGuarded(context,
        () async => info = await ref.read(platformApiProvider).deleteBlock(_api, widget.trainerMemberId, block.id));
    if (ok && info != null && mounted) setState(() => _loaded = info);
  }

  String _noticeLabel(int minutes) => minutes == 0
      ? 'No minimum'
      : minutes < 1440
          ? '${minutes ~/ 60} hour${minutes == 60 ? '' : 's'} ahead'
          : '${minutes ~/ 1440} day${minutes == 1440 ? '' : 's'} ahead';

  Widget _dropdown<T>(String label, T value, List<T> options, String Function(T) text,
          ValueChanged<T> onChanged) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<T>(
          initialValue: options.contains(value) ? value : options.first,
          decoration: InputDecoration(labelText: label),
          items: [for (final o in options) DropdownMenuItem(value: o, child: Text(text(o)))],
          onChanged: (v) {
            if (v == null) return;
            setState(() {
              onChanged(v);
              _dirty = true;
            });
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    final info = _loaded;
    final title = widget.trainerName == null ? 'My availability' : '${widget.trainerName}\'s availability';
    if (info == null) {
      return PlatformPage(title: title, showBack: true, children: [
        if (_error != null)
          PlatformMessage(
            icon: Icons.cloud_off_outlined,
            title: 'Could not load availability',
            body: '$_error',
            actionLabel: 'Try again',
            onAction: _load,
          )
        else
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
      ]);
    }
    final noHours = _weekly.values.every((list) => list.isEmpty);
    return PlatformPage(
      title: title,
      showBack: true,
      children: [
        FcHeading('Working hours',
            subtitle: 'Times are in ${info.timezone.replaceAll('_', ' ')}. Days without hours are rest days.'),
        if (noHours)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text('No hours yet, so clients cannot book you. Add the times you work.',
                style: TextStyle(color: FitCoachColors.warning)),
          ),
        FcCard(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Column(
            children: [
              for (var d = 0; d < 7; d++) ...[
                if (d > 0) const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 96,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(weekdayNames[d], style: Theme.of(context).textTheme.titleSmall),
                        ),
                      ),
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (_weekly[d]!.isEmpty)
                              const Padding(
                                padding: EdgeInsets.only(top: 8),
                                child: Text('Rest day', style: TextStyle(color: FitCoachColors.textMuted)),
                              ),
                            for (final w in _weekly[d]!)
                              InputChip(
                                label: Text('${w.start}–${w.end}'),
                                onDeleted: () => setState(() {
                                  _weekly[d] = [..._weekly[d]!]..remove(w);
                                  _dirty = true;
                                }),
                                deleteButtonTooltipMessage: 'Remove ${weekdayNames[d]} ${w.start}–${w.end}',
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Add hours on ${weekdayNames[d]}',
                        onPressed: () => _addHours(d),
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        const FcHeading('Sessions'),
        FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Session lengths clients can book', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final length in {..._lengths, ..._durations}.toList()..sort())
                    FilterChip(
                      label: Text(durationLabel(length)),
                      selected: _durations.contains(length),
                      onSelected: (on) {
                        if (!on && _durations.length == 1) {
                          showMessage(context, 'Offer at least one session length.');
                          return;
                        }
                        setState(() {
                          _durations = on ? ([..._durations, length]..sort()) : (_durations..remove(length));
                          _dirty = true;
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
              _dropdown<int>('Start times every', _interval, {..._intervals, _interval}.toList()..sort(),
                  (v) => '$v minutes', (v) => _interval = v),
              _dropdown<int>('Break between sessions', _buffer, {..._buffers, _buffer}.toList()..sort(),
                  (v) => v == 0 ? 'No break' : '$v minutes', (v) => _buffer = v),
              _dropdown<int>('Minimum notice for bookings', _notice, {..._notices, _notice}.toList()..sort(),
                  _noticeLabel, (v) => _notice = v),
              _dropdown<int>('Clients can book up to', _window, {..._windows, _window}.toList()..sort(),
                  (v) => '$v days ahead', (v) => _window = v),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FcPrimaryButton(
          label: _dirty ? 'Save availability' : 'Saved',
          icon: Icons.check,
          loading: _saving,
          onPressed: _dirty ? _save : null,
        ),
        const SizedBox(height: 28),
        const FcHeading('Unavailable dates', subtitle: 'Holidays, leave or personal time. Clients cannot book these.'),
        FcCard(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (info.blocks.isEmpty)
                const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No blocked dates.')),
              for (final b in info.blocks)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_busy, color: FitCoachColors.warning),
                  title: Text(b.label),
                  subtitle: b.reason.isEmpty ? null : Text(b.reason),
                  trailing: IconButton(
                    tooltip: 'Remove block ${b.label}',
                    onPressed: () => _deleteBlock(b),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                      onPressed: _blockDates, icon: const Icon(Icons.date_range), label: const Text('Block days')),
                  TextButton.icon(
                      onPressed: _blockPartDay, icon: const Icon(Icons.schedule), label: const Text('Block part of a day')),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

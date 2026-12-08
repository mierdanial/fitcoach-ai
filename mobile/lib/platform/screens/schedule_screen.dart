import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';
import '../platform_controller.dart';
import '../platform_models.dart';
import '../scheduling_models.dart';
import 'appointment_widgets.dart';
import 'availability_screen.dart';
import 'platform_ui.dart';
import '../../ui/app_date.dart';
import '../../ui/components.dart';

enum CalendarView { day, week, month, history }

/// Trainer and gym staff calendar: requests to answer, then a day, week or
/// month view. Gym owners and managers can filter by trainer.
class ScheduleScreen extends ConsumerStatefulWidget {
  final String workspaceId;
  final bool isAdmin;
  final String? ownTrainerMemberId;

  const ScheduleScreen({
    super.key,
    required this.workspaceId,
    required this.isAdmin,
    this.ownTrainerMemberId,
  });

  @override
  ConsumerState<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleData {
  final List<AppointmentInfo> inView;
  final List<AppointmentInfo> attention;
  final List<TrainerAvailabilityRow> overview;
  const _ScheduleData(this.inView, this.attention, [this.overview = const []]);
}

class _ScheduleScreenState extends ConsumerState<ScheduleScreen> {
  CalendarView _view = CalendarView.week;
  DateTime _anchor = dateOnly(DateTime.now());
  DateTime _selectedDay = dateOnly(DateTime.now());
  String? _trainerFilter;
  List<WorkspaceMemberInfo> _trainers = const [];
  late Future<_ScheduleData> _future = _load();

  @override
  void initState() {
    super.initState();
    if (widget.isAdmin) _loadTrainers();
  }

  Future<void> _loadTrainers() async {
    try {
      final trainers = await ref.read(platformApiProvider).members(widget.workspaceId, role: 'trainer');
      if (mounted) setState(() => _trainers = trainers);
    } catch (_) {
      // The calendar still works without the filter.
    }
  }

  (DateTime, DateTime) get _range => switch (_view) {
        CalendarView.history => (dateOnly(DateTime.now()).subtract(const Duration(days: 90)), dateOnly(DateTime.now())),
        CalendarView.day => (_anchor, _anchor),
        CalendarView.week => (
            _anchor.subtract(Duration(days: _anchor.weekday - 1)),
            _anchor.add(Duration(days: 7 - _anchor.weekday)),
          ),
        CalendarView.month => (
            DateTime(_anchor.year, _anchor.month, 1),
            DateTime(_anchor.year, _anchor.month + 1, 0),
          ),
      };

  Future<_ScheduleData> _load() async {
    final api = ref.read(platformApiProvider);
    final (first, last) = _range;
    // Ask with a day of margin each side; times are then matched on the
    // workspace's local dates returned by the server.
    final now = DateTime.now();
    final overview = widget.isAdmin && _trainerFilter == null
        ? api.availabilityOverview(widget.workspaceId).catchError((Object _) => <TrainerAvailabilityRow>[])
        : Future.value(<TrainerAvailabilityRow>[]);
    final results = await Future.wait([
      api.appointments(widget.workspaceId,
          from: first.subtract(const Duration(days: 1)),
          to: last.add(const Duration(days: 2)),
          trainerMemberId: _trainerFilter),
      api.appointments(widget.workspaceId,
          from: now, to: now.add(const Duration(days: 120)), trainerMemberId: _trainerFilter),
    ]);
    final inView = results[0]
        .where((a) => !dateOnly(a.localStart).isBefore(first) && !dateOnly(a.localStart).isAfter(last))
        .where((a) => a.status != 'rescheduled')
        .where((a) => _view != CalendarView.history || !a.localEnd.isAfter(now))
        .toList();
    final attention = results[1]
        .where((a) => a.status == 'pending' || (a.status == 'confirmed' && a.changeRequest != null))
        .toList();
    return _ScheduleData(inView, attention, await overview);
  }

  void _reload() => setState(() {
        _future = _load();
      });

  void _move(int direction) {
    if (_view == CalendarView.history) return;
    setState(() {
      _anchor = switch (_view) {
        CalendarView.day => _anchor.add(Duration(days: direction)),
        CalendarView.week => _anchor.add(Duration(days: 7 * direction)),
        CalendarView.month => DateTime(_anchor.year, _anchor.month + direction, 1),
        CalendarView.history => _anchor,
      };
      _selectedDay = _anchor;
      _future = _load();
    });
  }

  String get _title {
    final (first, last) = _range;
    return switch (_view) {
      CalendarView.day => longDate(_anchor),
      CalendarView.week => AppDate.range(first, last),
      CalendarView.month => '${monthNames[_anchor.month - 1]} ${_anchor.year}',
      CalendarView.history => 'Last 90 days',
    };
  }

  Future<void> _open(AppointmentInfo a) async {
    if (await showAppointmentSheet(context, a)) _reload();
  }

  void _openAvailability() {
    final trainerId = _trainerFilter ?? widget.ownTrainerMemberId;
    if (trainerId == null) {
      showMessage(context, 'Choose a trainer first to see their availability.');
      return;
    }
    final name = _trainerFilter == null ? null : _trainers.where((t) => t.memberId == trainerId).firstOrNull?.displayName;
    Navigator.of(context)
        .push(MaterialPageRoute<void>(
          builder: (_) => AvailabilityScreen(
            workspaceId: widget.workspaceId,
            trainerMemberId: trainerId,
            trainerName: name,
          ),
        ))
        .then((_) => _reload());
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: () async {
          _reload();
          await _future.then((_) {}, onError: (_) {});
        },
        child: ListView(
          padding: EdgeInsets.fromLTRB(FcSpace.page(MediaQuery.sizeOf(context).width), FcSpace.xl,
              FcSpace.page(MediaQuery.sizeOf(context).width), FcSpace.xxl),
          children: [
            SegmentedButton<CalendarView>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: CalendarView.day, label: Text('Day')),
                ButtonSegment(value: CalendarView.week, label: Text('Week')),
                ButtonSegment(value: CalendarView.month, label: Text('Month')),
                ButtonSegment(value: CalendarView.history, label: Text('History')),
              ],
              selected: {_view},
              onSelectionChanged: (v) => setState(() {
                _view = v.first;
                _future = _load();
              }),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton(
                    tooltip: 'Previous',
                    onPressed: _view == CalendarView.history ? null : () => _move(-1),
                    icon: const Icon(Icons.chevron_left)),
                Expanded(
                  child: Text(_title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleSmall),
                ),
                IconButton(
                    tooltip: 'Next',
                    onPressed: _view == CalendarView.history ? null : () => _move(1),
                    icon: const Icon(Icons.chevron_right)),
                TextButton(
                  onPressed: () => setState(() {
                    _anchor = _selectedDay = dateOnly(DateTime.now());
                    _future = _load();
                  }),
                  child: const Text('Today'),
                ),
              ],
            ),
            Row(
              children: [
                if (widget.isAdmin && _trainers.isNotEmpty)
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      key: const Key('trainer-filter'),
                      initialValue: _trainerFilter,
                      isExpanded: true,
                      decoration: const InputDecoration(hintText: 'Trainer'),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('All trainers')),
                        for (final t in _trainers)
                          DropdownMenuItem<String?>(value: t.memberId, child: Text(t.displayName)),
                      ],
                      onChanged: (value) => setState(() {
                        _trainerFilter = value;
                        _future = _load();
                      }),
                    ),
                  )
                else
                  const Spacer(),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _openAvailability,
                  icon: const Icon(Icons.edit_calendar_outlined, size: 16),
                  label: Text(widget.isAdmin && _trainerFilter != null ? 'Availability' : 'My availability'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            FutureBuilder<_ScheduleData>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const PageSkeleton(rows: 3);
                }
                if (snapshot.hasError) {
                  return PlatformMessage(error: true, 
                    icon: Icons.cloud_off_outlined,
                    title: 'Could not load the schedule',
                    body: '${snapshot.error}',
                    actionLabel: 'Try again',
                    onAction: _reload,
                  );
                }
                final data = snapshot.data!;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (data.attention.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      FcHeading('Needs your answer (${data.attention.length})',
                          subtitle: 'Booking requests and changes clients asked for'),
                      AppointmentGroup(tiles: [
                        for (final a in data.attention)
                          AppointmentTile(
                            appointment: a,
                            showDate: true,
                            showTrainer: widget.isAdmin,
                            grouped: true,
                            onTap: () => _open(a),
                          ),
                      ]),
                      const SizedBox(height: 12),
                    ],
                    if (data.overview.isNotEmpty) ..._overview(data.overview),
                    ...switch (_view) {
                      CalendarView.day => _dayList(_anchor, data.inView),
                      CalendarView.week => _week(data.inView),
                      CalendarView.month => _month(data.inView),
                      CalendarView.history => _history(data.inView),
                    },
                  ],
                );
              },
            ),
          ],
        ),
      );

  List<Widget> _history(List<AppointmentInfo> all) {
    final past = [...all]..sort((a, b) => b.localStart.compareTo(a.localStart));
    if (past.isEmpty) {
      return const [
        Padding(padding: EdgeInsets.all(8), child: Text('No past sessions in the last 90 days.')),
      ];
    }
    return [
      AppointmentGroup(tiles: [
        for (final a in past)
          AppointmentTile(
              appointment: a, showDate: true, showTrainer: widget.isAdmin, grouped: true, onTap: () => _open(a)),
      ]),
    ];
  }

  List<Widget> _overview(List<TrainerAvailabilityRow> rows) => [
        const FcHeading('Trainer availability', subtitle: 'Working hours, days off and load for the next 7 days'),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FcCard(
              onTap: () => setState(() {
                _trainerFilter = r.trainerMemberId;
                _future = _load();
              }),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(r.name, style: Theme.of(context).textTheme.titleSmall)),
                      if (r.conflicts > 0) StatusPill('${r.conflicts} conflict${r.conflicts == 1 ? '' : 's'}', color: FitCoachColors.danger),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(r.hoursSummary, style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      StatusPill('${r.sessionsNext7d} sessions this week', color: FitCoachColors.teal),
                      if (r.openRequests > 0) StatusPill('${r.openRequests} to answer', color: FitCoachColors.warning),
                      if (r.bufferMinutes > 0) StatusPill('${r.bufferMinutes} min breaks', color: FitCoachColors.textMuted),
                      for (final b in r.upcomingBlocks) StatusPill('Off ${b.label}', color: FitCoachColors.textMuted),
                    ],
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),
      ];

  List<AppointmentInfo> _on(DateTime day, List<AppointmentInfo> all) =>
      all.where((a) => dateOnly(a.localStart) == day).toList()..sort((a, b) => a.localStart.compareTo(b.localStart));

  List<Widget> _dayList(DateTime day, List<AppointmentInfo> all, {bool header = false}) {
    final items = _on(day, all);
    return [
      if (header)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
          child: Text(
            shortDate(day),
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: day == dateOnly(DateTime.now()) ? FitCoachColors.highlight : null,
                ),
          ),
        ),
      if (items.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text(header ? 'No sessions' : 'No sessions on this day.',
              style: const TextStyle(color: FitCoachColors.textMuted)),
        ),
      if (items.isNotEmpty)
        AppointmentGroup(tiles: [
          for (final a in items)
            AppointmentTile(appointment: a, showTrainer: widget.isAdmin, grouped: true, onTap: () => _open(a)),
        ]),
    ];
  }

  List<Widget> _week(List<AppointmentInfo> all) {
    final (first, _) = _range;
    return [for (var i = 0; i < 7; i++) ..._dayList(first.add(Duration(days: i)), all, header: true)];
  }

  List<Widget> _month(List<AppointmentInfo> all) {
    final (first, last) = _range;
    final leading = first.weekday - 1;
    final cells = leading + last.day;
    final rows = (cells / 7).ceil();
    final selected = _selectedDay.month == first.month ? _selectedDay : first;
    return [
      Row(
        children: [
          for (final d in weekdayShort)
            Expanded(child: Center(child: Text(d.substring(0, 1), style: Theme.of(context).textTheme.bodySmall))),
        ],
      ),
      const SizedBox(height: 4),
      for (var r = 0; r < rows; r++)
        Row(
          children: [
            for (var c = 0; c < 7; c++)
              Expanded(
                child: Builder(builder: (context) {
                  final index = r * 7 + c - leading;
                  if (index < 0 || index >= last.day) return const SizedBox(height: 52);
                  final day = DateTime(first.year, first.month, index + 1);
                  final items = _on(day, all);
                  final isSelected = day == selected;
                  return InkWell(
                    key: Key('month-${isoDate(day)}'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _selectedDay = day),
                    child: Container(
                      height: 52,
                      margin: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: isSelected ? FitCoachColors.primaryContainer : null,
                        borderRadius: BorderRadius.circular(10),
                        border: day == dateOnly(DateTime.now()) ? Border.all(color: FitCoachColors.accent) : null,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('${day.day}'),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (final a in items.take(3))
                                Container(
                                  width: 6,
                                  height: 6,
                                  margin: const EdgeInsets.symmetric(horizontal: 1),
                                  decoration: BoxDecoration(color: statusStyle(a).$2, shape: BoxShape.circle),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
          ],
        ),
      const SizedBox(height: 12),
      ..._dayList(selected, all, header: true),
    ];
  }
}

import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/theme/app_theme.dart';
import '../../ui/adaptive_shell.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';
import '../platform_controller.dart';
import '../platform_models.dart';
import '../progress_models.dart';
import 'platform_ui.dart';
import '../../ui/app_date.dart';
import '../../ui/components.dart';

String _dayMonth(DateTime d) => AppDate.short(d);
String _dayMonthYear(DateTime d) => AppDate.date(d);

// ================================================================== chart

/// Line chart over real dates. With fewer than two points it shows a
/// message instead of a line, so a single value never looks like a trend.
class ProgressLineChart extends StatelessWidget {
  final List<(DateTime, double)> points;
  final String unit;
  final String emptyMessage;
  final Color color;
  final Set<DateTime> highlighted;

  const ProgressLineChart({
    super.key,
    required this.points,
    required this.unit,
    required this.emptyMessage,
    this.color = FitCoachColors.secondary,
    this.highlighted = const {},
  });

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) {
      return Container(
        height: 120,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(color: FitCoachColors.border),
          borderRadius: BorderRadius.circular(FcRadius.lg),
        ),
        child: Text(emptyMessage, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
      );
    }
    final sorted = [...points]..sort((a, b) => a.$1.compareTo(b.$1));
    final first = sorted.first.$1;
    double x(DateTime d) => d.difference(first).inHours / 24;
    final values = sorted.map((p) => p.$2);
    final lo = values.reduce(math.min), hi = values.reduce(math.max);
    final pad = math.max((hi - lo) * 0.15, hi.abs() * 0.02 + 0.5);
    final maxX = math.max(1.0, x(sorted.last.$1));
    return Semantics(
      label: '$unit over time: ${sorted.map((p) => '${_dayMonth(p.$1)} ${fmt(p.$2)} $unit').join(', ')}',
      child: SizedBox(
        height: 200,
        child: LineChart(
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200),
          LineChartData(
            minX: 0,
            maxX: maxX,
            minY: math.max(0, lo - pad),
            maxY: hi + pad,
            borderData: FlBorderData(show: false),
            gridData: FlGridData(
              drawVerticalLine: false,
              getDrawingHorizontalLine: (_) => const FlLine(color: FitCoachColors.border, strokeWidth: 0.5),
            ),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: AxisTitles(
                axisNameWidget: Text(unit, style: const TextStyle(fontSize: 10, color: FitCoachColors.textMuted)),
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 42,
                  maxIncluded: false,
                  minIncluded: false,
                  getTitlesWidget: (value, meta) => Text(fmt(value),
                      style: const TextStyle(fontSize: 10, color: FitCoachColors.textMuted)),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 28,
                  interval: maxX,
                  getTitlesWidget: (value, meta) {
                    final date = first.add(Duration(hours: (value * 24).round()));
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(_dayMonth(date), style: const TextStyle(fontSize: 10, color: FitCoachColors.textMuted)),
                    );
                  },
                ),
              ),
            ),
            lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                fitInsideHorizontally: true,
                fitInsideVertically: true,
                getTooltipColor: (_) => FitCoachColors.sidebar,
                getTooltipItems: (spots) => spots.map((spot) {
                  final p = sorted.firstWhere((p) => (x(p.$1) - spot.x).abs() < 0.01 && p.$2 == spot.y,
                      orElse: () => sorted.first);
                  return LineTooltipItem('${fmt(spot.y)} $unit\n${_dayMonthYear(p.$1)}',
                      const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500));
                }).toList(),
              ),
            ),
            lineBarsData: [
              LineChartBarData(
                spots: [for (final p in sorted) FlSpot(x(p.$1), p.$2)],
                color: color,
                barWidth: 3,
                dotData: FlDotData(
                  show: true,
                  getDotPainter: (spot, _, __, ___) {
                    final record = highlighted.any((d) => (x(d) - spot.x).abs() < 0.01);
                    return FlDotCirclePainter(
                      radius: record ? 5 : 3,
                      color: record ? FitCoachColors.warning : color,
                      strokeWidth: 0,
                    );
                  },
                ),
                belowBarData: BarAreaData(show: true, color: color.withValues(alpha: 0.08)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Simple weekly bars (most recent on the right).
class WeeklyBars extends StatelessWidget {
  final List<int> counts;
  final List<int>? secondary;
  final String caption;
  const WeeklyBars({super.key, required this.counts, this.secondary, required this.caption});

  @override
  Widget build(BuildContext context) {
    final max = [...counts, ...?secondary].fold<int>(1, (m, v) => v > m ? v : m);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 76,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < counts.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text('${counts[i]}', style: Theme.of(context).textTheme.labelSmall),
                        Container(
                          height: 4 + 40 * counts[i] / max,
                          decoration: BoxDecoration(
                            color: counts[i] == 0 ? FitCoachColors.input : FitCoachColors.teal,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        if (secondary != null && secondary![i] > 0)
                          Container(
                            margin: const EdgeInsets.only(top: 2),
                            height: 3 + 12 * secondary![i] / max,
                            decoration: BoxDecoration(color: FitCoachColors.danger, borderRadius: BorderRadius.circular(3)),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text(caption, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

// ======================================================= progress screen

enum _Range { all, months3, months6, year }

DateTime? _rangeStart(_Range r) {
  final now = DateTime.now();
  return switch (r) {
    _Range.all => null,
    _Range.months3 => DateTime(now.year, now.month - 3, now.day),
    _Range.months6 => DateTime(now.year, now.month - 6, now.day),
    _Range.year => DateTime(now.year - 1, now.month, now.day),
  };
}

Widget _rangeChips(_Range value, ValueChanged<_Range> onChanged) => Wrap(
      spacing: 6,
      children: [
        for (final (r, label) in [(_Range.months3, '3 months'), (_Range.months6, '6 months'), (_Range.year, '1 year'), (_Range.all, 'All')])
          ChoiceChip(label: Text(label), selected: value == r, onSelected: (_) => onChanged(r)),
      ],
    );

/// A client's progress: overview, body, strength, goals and photos. Used by
/// the client themself and by their trainer (with editing).
class ClientProgressScreen extends ConsumerStatefulWidget {
  final String workspaceId;
  final String clientMemberId;
  final String clientName;
  final bool isTrainer;

  const ClientProgressScreen({
    super.key,
    required this.workspaceId,
    required this.clientMemberId,
    required this.clientName,
    required this.isTrainer,
  });

  @override
  ConsumerState<ClientProgressScreen> createState() => _ClientProgressScreenState();
}

class _ClientProgressScreenState extends ConsumerState<ClientProgressScreen> {
  int _version = 0; // bump to reload every tab

  void _changed() => setState(() => _version++);

  @override
  Widget build(BuildContext context) {
    final args = _ProgressArgs(widget.workspaceId, widget.clientMemberId, widget.isTrainer, _changed);
    return DefaultTabController(
      length: 5,
      child: TabbedPage(
        title: widget.isTrainer ? widget.clientName : 'My progress',
        maxWidth: 820,
        // Five short tabs fit a phone, so none hides off-screen.
        tabs: const [Tab(text: 'Overview'), Tab(text: 'Body'), Tab(text: 'Strength'), Tab(text: 'Goals'), Tab(text: 'Photos')],
        views: [
          _OverviewTab(key: ValueKey('o$_version'), args: args),
          _BodyTab(key: ValueKey('b$_version'), args: args),
          _StrengthTab(key: ValueKey('s$_version'), args: args),
          _GoalsTab(key: ValueKey('g$_version'), args: args),
          _PhotosTab(key: ValueKey('p$_version'), args: args),
        ],
      ),
    );
  }
}

class _ProgressArgs {
  final String ws;
  final String client;
  final bool isTrainer;
  final VoidCallback changed;
  const _ProgressArgs(this.ws, this.client, this.isTrainer, this.changed);
}

Widget _loading() => const PageSkeleton(rows: 3);

Widget _failed(Object? error, VoidCallback retry) => Padding(
      padding: const EdgeInsets.all(16),
      child: PlatformMessage(error: true, icon: Icons.cloud_off_outlined, title: 'Could not load this', body: '$error',
          actionLabel: 'Try again', onAction: retry),
    );

// ---------------------------------------------------------------- overview

class _OverviewTab extends ConsumerStatefulWidget {
  final _ProgressArgs args;
  const _OverviewTab({super.key, required this.args});

  @override
  ConsumerState<_OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends ConsumerState<_OverviewTab> {
  late Future<(ProgressOverview, List<ProgressNoteInfo>)> _future = _load();

  Future<(ProgressOverview, List<ProgressNoteInfo>)> _load() async {
    final api = ref.read(platformApiProvider);
    final a = widget.args;
    final results = await Future.wait<Object>([api.progressOverview(a.ws, a.client), api.progressNotes(a.ws, a.client)]);
    return (results[0] as ProgressOverview, results[1] as List<ProgressNoteInfo>);
  }

  Future<void> _addNote() async {
    final result = await showDialog<(String, bool)>(context: context, builder: (_) => const _NoteDialog());
    if (result == null || !mounted) return;
    final ok = await runGuarded(context,
        () => ref.read(platformApiProvider).addProgressNote(widget.args.ws, widget.args.client, result.$1, visibleToClient: result.$2));
    if (ok && mounted) setState(() { _future = _load(); });
  }

  Widget _latest(ProgressOverview o, String field) {
    final (label, unit) = measurementFields[field]!;
    final v = o.latest[field];
    final change = v?.change;
    return Expanded(
      child: FcCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 4),
            Text(v == null ? '–' : '${fmt(v.value)} $unit', style: Theme.of(context).textTheme.titleLarge),
            if (change != null)
              Text('${change > 0 ? '+' : ''}${fmt(change)} $unit since ${_dayMonth(v!.previousDate!)}',
                  style: Theme.of(context).textTheme.bodySmall)
            else if (v != null)
              Text('on ${_dayMonth(v.date)}', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<(ProgressOverview, List<ProgressNoteInfo>)>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return _loading();
          if (snap.hasError) return _failed(snap.error, () => setState(() { _future = _load(); }));
          final (o, notes) = snap.data!;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              Row(children: [_latest(o, 'weight_kg'), const SizedBox(width: 10), _latest(o, 'body_fat_pct')]),
              const SizedBox(height: 10),
              FcCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Training consistency', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 6),
                    Text(o.latestMeasurementDate == null
                        ? 'No measurements recorded yet.'
                        : 'Last measured ${_dayMonthYear(o.latestMeasurementDate!)}'),
                    const SizedBox(height: 4),
                    Text('${o.completedSessions} completed training session${o.completedSessions == 1 ? '' : 's'} · '
                        '${o.activeGoals} active goal${o.activeGoals == 1 ? '' : 's'} · ${o.completedGoals} reached'),
                    if (o.weeklyCounts.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      WeeklyBars(counts: o.weeklyCounts, caption: 'Sessions per week, last ${o.weeklyCounts.length} weeks'),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const FcHeading('Latest updates'),
              if (o.updates.isEmpty)
                const Text('Nothing recorded yet.')
              else
                FcCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (final (i, (kind, date, text)) in o.updates.indexed) ...[
                        if (i > 0) const Divider(),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          child: Row(
                            children: [
                              FcIconTile(
                                switch (kind) {
                                  'measurement' => Icons.straighten,
                                  'session' => Icons.fitness_center,
                                  'goal' => Icons.flag_outlined,
                                  _ => Icons.notes,
                                },
                                size: 32,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(text, style: Theme.of(context).textTheme.bodyLarge),
                                    Text(_dayMonthYear(date), style: Theme.of(context).textTheme.bodySmall),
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
              const SizedBox(height: 8),
              FcHeading(widget.args.isTrainer ? 'Trainer notes' : 'Notes from your trainer',
                  actionLabel: widget.args.isTrainer ? 'Add note' : null, onAction: widget.args.isTrainer ? _addNote : null),
              if (notes.isEmpty) const Text('No notes yet.'),
              for (final n in notes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FcCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(n.body),
                        const SizedBox(height: 4),
                        Text('${n.authorName} · ${_dayMonthYear(n.createdAt)}'
                            '${widget.args.isTrainer && !n.visibleToClient ? ' · private' : ''}',
                            style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      );
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog();
  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  final _text = TextEditingController();
  bool _visible = true;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Progress note'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _text, maxLength: 4000, maxLines: 5, minLines: 2, autofocus: true,
                decoration: const InputDecoration(hintText: 'Observations about their progress')),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Client can read this'),
              value: _visible,
              onChanged: (v) => setState(() => _visible = v),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => _text.text.trim().isEmpty ? null : Navigator.pop(context, (_text.text.trim(), _visible)),
            child: const Text('Save'),
          ),
        ],
      );
}

// -------------------------------------------------------------------- body

class _BodyTab extends ConsumerStatefulWidget {
  final _ProgressArgs args;
  const _BodyTab({super.key, required this.args});

  @override
  ConsumerState<_BodyTab> createState() => _BodyTabState();
}

class _BodyTabState extends ConsumerState<_BodyTab> {
  String _field = 'weight_kg';
  _Range _range = _Range.all;
  late Future<List<MeasurementInfo>> _future = _load();

  Future<List<MeasurementInfo>> _load() =>
      ref.read(platformApiProvider).measurements(widget.args.ws, widget.args.client, from: _rangeStart(_range));

  void _reload() => setState(() {
        _future = _load();
      });

  Future<void> _edit([MeasurementInfo? existing]) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _MeasurementSheet(args: widget.args, existing: existing),
    );
    if (saved == true) widget.args.changed();
  }

  Future<void> _delete(MeasurementInfo m) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this measurement?'),
        content: Text('Recorded on ${_dayMonthYear(m.measuredOn)}. It is removed from charts; the change is logged.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final ok = await runGuarded(context, () => ref.read(platformApiProvider).deleteMeasurement(widget.args.ws, widget.args.client, m.id));
    if (ok) widget.args.changed();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<MeasurementInfo>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return _loading();
          if (snap.hasError) return _failed(snap.error, _reload);
          final rows = snap.data!;
          final (label, unit) = measurementFields[_field]!;
          final points = [for (final r in rows) if (r.values[_field] != null) (r.measuredOn, r.values[_field]!)];
          final withValues = rows.where((r) => r.values.values.any((v) => v != null)).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              FcHeading('Body measurements', actionLabel: 'Add', onAction: () => _edit()),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final e in measurementFields.entries)
                    ChoiceChip(
                      key: Key('field-${e.key}'),
                      label: Text(e.value.$1),
                      selected: _field == e.key,
                      onSelected: (_) => setState(() => _field = e.key),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              _rangeChips(_range, (r) => setState(() {
                    _range = r;
                    _future = _load();
                  })),
              const SizedBox(height: 12),
              FcCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$label over time', style: Theme.of(context).textTheme.titleSmall),
                    if (points.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text('${fmt(points.last.$2)} $unit', style: Theme.of(context).textTheme.displaySmall),
                          if (points.length >= 2) ...[
                            const SizedBox(width: 8),
                            StatusPill(
                                '${points.last.$2 - points.first.$2 > 0 ? '+' : ''}${fmt(points.last.$2 - points.first.$2)} $unit',
                                color: FitCoachColors.textSecondary),
                          ],
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    ProgressLineChart(
                      points: points,
                      unit: unit,
                      emptyMessage: points.isEmpty
                          ? 'No ${label.toLowerCase()} recorded in this period.'
                          : 'Only one ${label.toLowerCase()} reading so far. Record another to see a trend.',
                    ),
                    if (points.length >= 2) ...[
                      const SizedBox(height: 8),
                      Text(
                        'First ${fmt(points.first.$2)} $unit (${_dayMonth(points.first.$1)}) · '
                        'latest ${fmt(points.last.$2)} $unit (${_dayMonth(points.last.$1)}) · '
                        'change ${points.last.$2 - points.first.$2 > 0 ? '+' : ''}${fmt(points.last.$2 - points.first.$2)} $unit',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
              if (withValues.length >= 2) ...[
                const SizedBox(height: 16),
                const FcHeading('Compare'),
                _CompareTable(previous: withValues[withValues.length - 2], latest: withValues.last),
              ],
              const SizedBox(height: 16),
              const FcHeading('History'),
              if (rows.isEmpty) const Text('No measurements yet.'),
              if (rows.isNotEmpty)
                FcCard(
                  padding: EdgeInsets.zero,
                  child: Column(children: [
                    for (final (i, m) in rows.reversed.indexed) ...[
                      if (i > 0) const Divider(),
                      Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                                Text(_dayMonthYear(m.measuredOn), style: Theme.of(context).textTheme.titleSmall),
                                StatusPill(m.recordedByRole == 'trainer' ? 'Trainer: ${m.recordedByName}' : 'Entered by client',
                                    color: m.recordedByRole == 'trainer' ? FitCoachColors.teal : FitCoachColors.accent),
                              ]),
                              const SizedBox(height: 4),
                              Text([
                                for (final e in measurementFields.entries)
                                  if (m.values[e.key] != null) '${e.value.$1} ${fmt(m.values[e.key]!)} ${e.value.$2}'
                              ].join(' · ')),
                              if (m.notes.isNotEmpty) Text(m.notes, style: Theme.of(context).textTheme.bodySmall),
                            ],
                          ),
                        ),
                        if (m.canEdit)
                          PopupMenuButton<String>(
                            tooltip: 'Measurement actions',
                            onSelected: (v) => v == 'edit' ? _edit(m) : _delete(m),
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'edit', child: Text('Correct')),
                              PopupMenuItem(value: 'delete', child: Text('Delete')),
                            ],
                          ),
                      ],
                    ),
                      ),
                    ],
                  ]),
                ),
            ],
          );
        },
      );
}

class _CompareTable extends StatelessWidget {
  final MeasurementInfo previous;
  final MeasurementInfo latest;
  const _CompareTable({required this.previous, required this.latest});

  @override
  Widget build(BuildContext context) {
    final rows = [
      for (final e in measurementFields.entries)
        if (previous.values[e.key] != null || latest.values[e.key] != null) e,
    ];
    TextStyle? small = Theme.of(context).textTheme.bodySmall;
    return FcCard(
      child: Table(
        columnWidths: const {0: FlexColumnWidth(2), 1: FlexColumnWidth(1.3), 2: FlexColumnWidth(1.3), 3: FlexColumnWidth(1.3)},
        children: [
          TableRow(children: [
            const SizedBox(),
            Text(_dayMonth(previous.measuredOn), style: small),
            Text(_dayMonth(latest.measuredOn), style: small),
            Text('Change', style: small),
          ]),
          for (final e in rows)
            TableRow(children: [
              Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(e.value.$1)),
              Text(previous.values[e.key] == null ? '–' : fmt(previous.values[e.key]!)),
              Text(latest.values[e.key] == null ? '–' : fmt(latest.values[e.key]!)),
              Text(previous.values[e.key] == null || latest.values[e.key] == null
                  ? '–'
                  : '${latest.values[e.key]! - previous.values[e.key]! > 0 ? '+' : ''}${fmt(latest.values[e.key]! - previous.values[e.key]!)} ${e.value.$2}'),
            ]),
        ],
      ),
    );
  }
}

class _MeasurementSheet extends ConsumerStatefulWidget {
  final _ProgressArgs args;
  final MeasurementInfo? existing;
  const _MeasurementSheet({required this.args, this.existing});

  @override
  ConsumerState<_MeasurementSheet> createState() => _MeasurementSheetState();
}

class _MeasurementSheetState extends ConsumerState<_MeasurementSheet> {
  late DateTime _date = widget.existing?.measuredOn ?? DateTime.now();
  late final Map<String, TextEditingController> _fields = {
    for (final f in measurementFields.keys)
      f: TextEditingController(text: widget.existing?.values[f] == null ? '' : fmt(widget.existing!.values[f]!)),
  };
  late final _notes = TextEditingController(text: widget.existing?.notes ?? '');
  bool _busy = false;

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final values = {for (final e in _fields.entries) e.key: double.tryParse(e.value.text.trim().replaceAll(',', '.'))};
    if (values.values.every((v) => v == null)) {
      showMessage(context, 'Enter at least one measurement.');
      return;
    }
    setState(() => _busy = true);
    final ok = await runGuarded(context, () => ref.read(platformApiProvider).saveMeasurement(widget.args.ws, widget.args.client,
        id: widget.existing?.id, measuredOn: _date, values: values, notes: _notes.text.trim()));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.existing == null ? 'Record measurements' : 'Correct measurements',
                  style: Theme.of(context).textTheme.titleMedium),
              Text('Fill in only what you measured.', style: Theme.of(context).textTheme.bodySmall),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: Text(_dayMonthYear(_date)),
                trailing: const Icon(Icons.edit_outlined, size: 18),
                onTap: () async {
                  final picked = await showDatePicker(
                      context: context, initialDate: _date, firstDate: DateTime(2015), lastDate: DateTime.now());
                  if (picked != null) setState(() => _date = picked);
                },
              ),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  for (final e in measurementFields.entries)
                    SizedBox(
                      width: 150,
                      child: TextField(
                        key: Key('m-${e.key}'),
                        controller: _fields[e.key],
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                        decoration: InputDecoration(labelText: e.value.$1, suffixText: e.value.$2),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(controller: _notes, maxLength: 1000, decoration: const InputDecoration(labelText: 'Notes (optional)')),
              const SizedBox(height: 8),
              FcPrimaryButton(label: 'Save', icon: Icons.check, loading: _busy, onPressed: _busy ? null : _save),
            ],
          ),
        ),
      );
}

// ---------------------------------------------------------------- strength

class _StrengthTab extends ConsumerStatefulWidget {
  final _ProgressArgs args;
  const _StrengthTab({super.key, required this.args});

  @override
  ConsumerState<_StrengthTab> createState() => _StrengthTabState();
}

class _StrengthTabState extends ConsumerState<_StrengthTab> {
  late Future<List<ExerciseDone>> _exercises = _loadExercises();
  String? _exerciseId;
  _Range _range = _Range.all;

  Future<List<ExerciseDone>> _loadExercises() =>
      ref.read(platformApiProvider).exercisesDone(widget.args.ws, widget.args.client);
  Future<ExerciseHistory>? _history;

  void _select(String id) => setState(() {
        _exerciseId = id;
        _history = ref.read(platformApiProvider).exerciseHistory(widget.args.ws, widget.args.client, id, from: _rangeStart(_range));
      });

  Widget _stat(String label, String value) => Expanded(
        child: FcCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 4),
              Text(value, style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => FutureBuilder<List<ExerciseDone>>(
        future: _exercises,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return _loading();
          if (snap.hasError) return _failed(snap.error, () => setState(() { _exercises = _loadExercises(); }));
          final exercises = snap.data!;
          if (exercises.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: PlatformMessage(
                icon: Icons.fitness_center,
                title: 'No training recorded yet',
                body: 'Strength progress appears once completed sessions include exercises.',
              ),
            );
          }
          if (_exerciseId == null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _exerciseId == null) _select(exercises.first.exerciseId);
            });
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              DropdownButtonFormField<String>(
                key: const Key('exercise-select'),
                initialValue: _exerciseId ?? exercises.first.exerciseId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Exercise'),
                items: [
                  for (final e in exercises)
                    DropdownMenuItem(value: e.exerciseId, child: Text('${e.name} (${e.sessions} session${e.sessions == 1 ? '' : 's'})')),
                ],
                onChanged: (v) => v == null ? null : _select(v),
              ),
              const SizedBox(height: 10),
              _rangeChips(_range, (r) {
                setState(() => _range = r);
                if (_exerciseId != null) _select(_exerciseId!);
              }),
              const SizedBox(height: 12),
              if (_history != null)
                FutureBuilder<ExerciseHistory>(
                  future: _history,
                  builder: (context, hs) {
                    if (hs.connectionState != ConnectionState.done) return _loading();
                    if (hs.hasError) return _failed(hs.error, () => _select(_exerciseId!));
                    final h = hs.data!;
                    if (h.sessions.isEmpty) return const Text('No sessions with this exercise in this period.');
                    final (label, unit) = h.metricLabel;
                    final points = [
                      for (final r in h.sessions)
                        if (h.metricOf(r) != null) (r.date, h.show(h.metricOf(r)!)),
                    ];
                    final recordDates = {for (final r in h.records) r.$1};
                    String show(double? v) => v == null ? '–' : '${fmt(h.show(v))} $unit';
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [
                          _stat('Previous', show(h.previous)),
                          const SizedBox(width: 8),
                          _stat('Latest', show(h.current)),
                          const SizedBox(width: 8),
                          _stat('Best', show(h.best)),
                        ]),
                        if (h.bestVolume != null || h.best1rm != null) ...[
                          const SizedBox(height: 8),
                          Row(children: [
                            if (h.bestVolume != null) _stat('Best session volume', '${fmt(h.bestVolume!)} kg'),
                            if (h.bestVolume != null && h.best1rm != null) const SizedBox(width: 8),
                            if (h.best1rm != null) _stat('Estimated 1-rep max', '${fmt(h.best1rm!)} kg'),
                          ]),
                        ],
                        const SizedBox(height: 12),
                        FcCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('$label per session', style: Theme.of(context).textTheme.titleSmall),
                              const SizedBox(height: 4),
                              Text('Larger orange dots are new personal bests.', style: Theme.of(context).textTheme.bodySmall),
                              const SizedBox(height: 10),
                              ProgressLineChart(
                                points: points,
                                unit: unit,
                                highlighted: recordDates,
                                emptyMessage: 'Only one session so far. Another session will show the trend.',
                              ),
                            ],
                          ),
                        ),
                        if (h.measure == 'weight_reps') ...[
                          const SizedBox(height: 12),
                          FcCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Training volume (kg lifted × reps)', style: Theme.of(context).textTheme.titleSmall),
                                const SizedBox(height: 10),
                                ProgressLineChart(
                                  points: [for (final r in h.sessions) (r.date, r.volumeKg)],
                                  unit: 'kg',
                                  color: FitCoachColors.teal,
                                  emptyMessage: 'Volume trend appears after two sessions.',
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (h.excluded > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                                '${h.excluded} older session${h.excluded == 1 ? ' was' : 's were'} recorded differently and are not compared.',
                                style: Theme.of(context).textTheme.bodySmall),
                          ),
                        const SizedBox(height: 16),
                        const FcHeading('Personal bests'),
                        for (final (date, value) in h.records.reversed)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.emoji_events_outlined, color: FitCoachColors.warning),
                            title: Text('${fmt(h.show(value))} $unit'),
                            subtitle: Text(_dayMonthYear(date)),
                          ),
                        const SizedBox(height: 8),
                        const FcHeading('Sessions'),
                        FcCard(
                          child: Table(
                            columnWidths: const {0: FlexColumnWidth(1.4)},
                            children: [
                              TableRow(children: [
                                for (final t in ['Date', 'Sets', 'Reps', h.measure == 'weight_reps' ? 'Top kg' : label])
                                  Text(t, style: Theme.of(context).textTheme.bodySmall),
                              ]),
                              for (final r in h.sessions.reversed)
                                TableRow(children: [
                                  Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(_dayMonth(r.date))),
                                  Text('${r.sets}'),
                                  Text('${r.reps}'),
                                  Text(h.metricOf(r) == null ? '–' : fmt(h.show(h.metricOf(r)!))),
                                ]),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
            ],
          );
        },
      );
}

// ------------------------------------------------------------------- goals

class _GoalsTab extends ConsumerStatefulWidget {
  final _ProgressArgs args;
  const _GoalsTab({super.key, required this.args});

  @override
  ConsumerState<_GoalsTab> createState() => _GoalsTabState();
}

class _GoalsTabState extends ConsumerState<_GoalsTab> {
  late Future<List<GoalInfo>> _future = ref.read(platformApiProvider).goals(widget.args.ws, widget.args.client);

  Future<void> _create() async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _GoalSheet(args: widget.args),
    );
    if (created == true) widget.args.changed();
  }

  Future<void> _open(GoalInfo g) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _GoalDetailSheet(args: widget.args, goal: g),
    );
    if (changed == true) widget.args.changed();
  }

  Widget _goalCard(GoalInfo g) {
    final theme = Theme.of(context).textTheme;
    final color = switch (g.status) {
      'completed' => FitCoachColors.success,
      'paused' => FitCoachColors.warning,
      'cancelled' => FitCoachColors.textMuted,
      _ => FitCoachColors.accent,
    };
    Widget value(String text, {TextAlign align = TextAlign.start, bool current = false}) => Expanded(
          child: Text(text,
              textAlign: align,
              style: theme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600, color: current ? color : FitCoachColors.textPrimary)),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: FcCard(
        onTap: () => _open(g),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(g.title, style: theme.titleMedium)),
                const SizedBox(width: 8),
                StatusPill(goalStatuses[g.status] ?? g.status, color: color),
              ],
            ),
            const SizedBox(height: 2),
            Text([goalCategories[g.category] ?? g.category, if (g.exerciseName != null) g.exerciseName!].join(' · '),
                style: theme.bodySmall),
            const SizedBox(height: 12),
            if (g.progressPct != null) ...[
              Row(children: [
                value(g.valueText(g.startValue)),
                value(g.valueText(g.currentValue), align: TextAlign.center, current: true),
                value(g.valueText(g.targetValue), align: TextAlign.end),
              ]),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: (g.progressPct! / 100).clamp(0, 1).toDouble(),
                  minHeight: 8,
                  backgroundColor: FitCoachColors.surfaceMuted,
                  color: color == FitCoachColors.textMuted ? FitCoachColors.border : color,
                ),
              ),
              const SizedBox(height: 6),
              Text('${fmt(g.progressPct!)}% · now ${g.valueText(g.currentValue)} · from ${g.valueText(g.startValue)} to ${g.valueText(g.targetValue)}',
                  style: theme.bodySmall),
            ] else
              Text(g.targetValue == null
                  ? 'Tracked with notes'
                  : 'Now ${g.valueText(g.currentValue)} · target ${g.valueText(g.targetValue)}',
                  style: theme.bodySmall),
            if (g.targetDate != null) ...[
              const SizedBox(height: 2),
              Text('Due ${_dayMonthYear(g.targetDate!)}', style: theme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<GoalInfo>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return _loading();
          if (snap.hasError) {
            return _failed(snap.error, () => setState(() { _future = ref.read(platformApiProvider).goals(widget.args.ws, widget.args.client); }));
          }
          final goals = snap.data!;
          final active = goals.where((g) => g.isActive || g.status == 'paused').toList();
          final done = goals.where((g) => g.status == 'completed').toList();
          final other = goals.where((g) => g.status == 'cancelled').toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              FcHeading('Goals', subtitle: '${active.length} active · ${done.length} reached',
                  actionLabel: widget.args.isTrainer ? 'New goal' : null, onAction: widget.args.isTrainer ? _create : null),
              if (goals.isEmpty)
                PlatformMessage(
                  icon: Icons.flag_outlined,
                  title: 'No goals yet',
                  body: widget.args.isTrainer ? 'Set a goal for this client.' : 'Your trainer will set goals with you.',
                ),
              if (active.isNotEmpty) ...active.map(_goalCard),
              if (done.isNotEmpty) ...[
                Text('Reached', style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: 6),
                ...done.map(_goalCard),
              ],
              if (other.isNotEmpty) ...[
                Text('Cancelled', style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: 6),
                ...other.map(_goalCard),
              ],
            ],
          );
        },
      );
}

class _GoalSheet extends ConsumerStatefulWidget {
  final _ProgressArgs args;
  const _GoalSheet({required this.args});

  @override
  ConsumerState<_GoalSheet> createState() => _GoalSheetState();
}

class _GoalSheetState extends ConsumerState<_GoalSheet> {
  String _category = 'body_weight';
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _target = TextEditingController();
  final _unit = TextEditingController();
  DateTime? _targetDate;
  String? _exerciseId;
  late final Future<List<ExerciseDone>> _exercises =
      ref.read(platformApiProvider).exercisesDone(widget.args.ws, widget.args.client);
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_title, _description, _target, _unit]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final target = double.tryParse(_target.text.trim().replaceAll(',', '.'));
    if (_title.text.trim().length < 2) {
      showMessage(context, 'Give the goal a title.');
      return;
    }
    setState(() => _busy = true);
    final ok = await runGuarded(context, () => ref.read(platformApiProvider).createGoal(widget.args.ws, widget.args.client, {
          'category': _category,
          'title': _title.text.trim(),
          'description': _description.text.trim(),
          if (target != null) 'target_value': target,
          if (_category == 'strength') 'exercise_id': _exerciseId,
          if (_category == 'general') 'unit': _unit.text.trim(),
          if (_category == 'general' && target != null) 'start_value': 0,
          if (_targetDate != null) 'target_date': _targetDate!.toIso8601String().substring(0, 10),
        }));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('New goal', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: const Key('goal-category'),
                initialValue: _category,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Kind of goal'),
                items: [for (final e in goalCategories.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _category = v ?? _category),
              ),
              TextField(key: const Key('goal-title'), controller: _title, maxLength: 120,
                  decoration: const InputDecoration(labelText: 'Title', hintText: 'e.g. Reach 75 kg')),
              if (_category == 'strength')
                FutureBuilder<List<ExerciseDone>>(
                  future: _exercises,
                  builder: (context, snap) {
                    final weighted = (snap.data ?? const <ExerciseDone>[]).where((e) => e.measure == 'weight_reps').toList();
                    if (snap.connectionState == ConnectionState.done && weighted.isEmpty) {
                      return const Text('Record a weighted exercise in a session first.');
                    }
                    return DropdownButtonFormField<String>(
                      initialValue: _exerciseId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Exercise'),
                      items: [for (final e in weighted) DropdownMenuItem(value: e.exerciseId, child: Text(e.name))],
                      onChanged: (v) => setState(() => _exerciseId = v),
                    );
                  },
                ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('goal-target'),
                      controller: _target,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: _category == 'general' ? 'Target (optional)' : 'Target',
                        suffixText: switch (_category) {
                          'body_weight' || 'strength' => 'kg',
                          'body_fat' => '%',
                          'waist' => 'cm',
                          'sessions' => 'sessions',
                          _ => null,
                        },
                      ),
                    ),
                  ),
                  if (_category == 'general') ...[
                    const SizedBox(width: 12),
                    Expanded(child: TextField(controller: _unit, maxLength: 16, decoration: const InputDecoration(labelText: 'Unit (optional)'))),
                  ],
                ],
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: Text(_targetDate == null ? 'Target date (optional)' : 'By ${_dayMonthYear(_targetDate!)}'),
                onTap: () async {
                  final picked = await showDatePicker(context: context, firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 730)), initialDate: DateTime.now().add(const Duration(days: 60)));
                  if (picked != null) setState(() => _targetDate = picked);
                },
              ),
              TextField(controller: _description, maxLength: 2000, maxLines: 3, minLines: 1,
                  decoration: const InputDecoration(labelText: 'Description (optional)')),
              Text(
                _category == 'general'
                    ? 'General goals are tracked with notes, or with a number you update.'
                    : 'Progress is worked out from recorded ${_category == 'sessions' ? 'sessions' : _category == 'strength' ? 'training' : 'measurements'}.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              FcPrimaryButton(label: 'Create goal', icon: Icons.flag, loading: _busy, onPressed: _busy ? null : _save),
            ],
          ),
        ),
      );
}

class _GoalDetailSheet extends ConsumerStatefulWidget {
  final _ProgressArgs args;
  final GoalInfo goal;
  const _GoalDetailSheet({required this.args, required this.goal});

  @override
  ConsumerState<_GoalDetailSheet> createState() => _GoalDetailSheetState();
}

class _GoalDetailSheetState extends ConsumerState<_GoalDetailSheet> {
  late GoalInfo _g = widget.goal;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    ref.read(platformApiProvider).goal(widget.args.ws, widget.args.client, _g.id).then((g) {
      if (mounted) setState(() => _g = g);
    }, onError: (_) {});
  }

  Future<void> _apply(Future<GoalInfo> Function() call) async {
    GoalInfo? result;
    final ok = await runGuarded(context, () async => result = await call());
    if (ok && result != null && mounted) {
      setState(() {
        _g = result!;
        _changed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = ref.read(platformApiProvider);
    final a = widget.args;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (context, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Text(_g.title, style: Theme.of(context).textTheme.titleLarge),
            if (_g.description.isNotEmpty) Text(_g.description),
            const SizedBox(height: 8),
            Text('Started ${_dayMonthYear(_g.startDate)}${_g.targetDate == null ? '' : ' · target ${_dayMonthYear(_g.targetDate!)}'}',
                style: Theme.of(context).textTheme.bodySmall),
            if (_g.progressPct != null) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(value: _g.progressPct! / 100, minHeight: 8, color: FitCoachColors.teal,
                  backgroundColor: FitCoachColors.input),
              Text('${fmt(_g.progressPct!)}% · now ${_g.valueText(_g.currentValue)}'),
            ],
            if (a.isTrainer) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final e in goalStatuses.entries)
                    ChoiceChip(
                      label: Text(e.value),
                      selected: _g.status == e.key,
                      onSelected: (_) => _apply(() => api.updateGoal(a.ws, a.client, _g.id, {'status': e.key})),
                    ),
                ],
              ),
              if (_g.category == 'general' && _g.targetValue != null)
                TextButton.icon(
                  onPressed: () async {
                    final v = await promptText(context, title: 'Current value', hint: _g.unit, maxLength: 12, maxLines: 1);
                    final value = double.tryParse((v ?? '').replaceAll(',', '.'));
                    if (value != null && mounted) {
                      await _apply(() => api.updateGoal(a.ws, a.client, _g.id, {'manual_value': value}));
                    }
                  },
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Update current value'),
                ),
            ] else
              Padding(padding: const EdgeInsets.only(top: 8), child: StatusPill(goalStatuses[_g.status] ?? _g.status)),
            const SizedBox(height: 12),
            FcHeading('Progress notes', actionLabel: 'Add note', onAction: () async {
              final note = await promptText(context, title: 'Progress note', hint: 'How is it going?', maxLength: 2000);
              if (note != null && note.isNotEmpty && mounted) {
                await _apply(() => api.addGoalNote(a.ws, a.client, _g.id, note));
              }
            }),
            for (final u in _g.updates.reversed)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(u.note.isNotEmpty
                    ? u.note
                    : 'Status: ${goalStatuses[u.fromStatus] ?? u.fromStatus ?? ''} → ${goalStatuses[u.toStatus] ?? u.toStatus ?? ''}'),
                subtitle: Text('${u.authorName} · ${_dayMonthYear(u.at)}'
                    '${u.note.isNotEmpty && u.toStatus != null && u.fromStatus != null ? ' · now ${goalStatuses[u.toStatus]}' : ''}'),
              ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ photos

/// Small in-memory cache so the gallery and comparison don't refetch.
final _photoCache = <String, Uint8List>{};

class _PhotoImage extends ConsumerWidget {
  final _ProgressArgs args;
  final PhotoInfo photo;
  final BoxFit fit;
  const _PhotoImage({required this.args, required this.photo, this.fit = BoxFit.cover});

  @override
  Widget build(BuildContext context, WidgetRef ref) => FutureBuilder<Uint8List>(
        future: _photoCache[photo.id] != null
            ? Future.value(_photoCache[photo.id])
            : ref.read(platformApiProvider).photoBytes(args.ws, args.client, photo.id).then((b) {
                if (_photoCache.length > 60) _photoCache.clear();
                return _photoCache[photo.id] = b;
              }),
        builder: (context, snap) {
          if (snap.hasData) return Image.memory(snap.data!, fit: fit, gaplessPlayback: true);
          if (snap.hasError) return const Center(child: Icon(Icons.broken_image_outlined));
          return const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)));
        },
      );
}

class _PhotosTab extends ConsumerStatefulWidget {
  final _ProgressArgs args;
  const _PhotosTab({super.key, required this.args});

  @override
  ConsumerState<_PhotosTab> createState() => _PhotosTabState();
}

class _PhotosTabState extends ConsumerState<_PhotosTab> {
  late Future<(bool, List<PhotoInfo>)> _future = _load();
  final _selected = <String>[];

  Future<(bool, List<PhotoInfo>)> _load() async {
    final api = ref.read(platformApiProvider);
    final a = widget.args;
    final consent = await api.photoConsent(a.ws, a.client);
    if (a.isTrainer && !consent) return (false, <PhotoInfo>[]);
    return (consent, await api.photos(a.ws, a.client));
  }

  void _reload() => setState(() {
        _future = _load();
        _selected.clear();
      });

  Future<void> _setConsent(bool granted) async {
    var deletePhotos = false;
    if (!granted) {
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Stop sharing progress photos?'),
          content: const Text('Your trainer will no longer see or add photos. You can also delete every progress photo now.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back')),
            TextButton(onPressed: () => Navigator.pop(context, 'keep'), child: const Text('Stop sharing')),
            FilledButton(onPressed: () => Navigator.pop(context, 'delete'), child: const Text('Stop and delete all')),
          ],
        ),
      );
      if (choice == null) return;
      deletePhotos = choice == 'delete';
    }
    if (!mounted) return;
    final ok = await runGuarded(context, () => ref.read(platformApiProvider)
        .setPhotoConsent(widget.args.ws, widget.args.client, granted: granted, deletePhotos: deletePhotos));
    if (ok) _reload();
  }

  Future<void> _upload() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Take a photo'),
              onTap: () => Navigator.pop(context, ImageSource.camera)),
          ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(context, ImageSource.gallery)),
        ]),
      ),
    );
    if (source == null || !mounted) return;
    final XFile? file;
    try {
      file = await ImagePicker().pickImage(source: source, maxWidth: 2048, maxHeight: 2048, imageQuality: 85);
    } catch (error) {
      if (mounted) showMessage(context, 'Could not open the ${source == ImageSource.camera ? 'camera' : 'gallery'}.');
      return;
    }
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    final details = await showDialog<(String, String, DateTime, String)>(
        context: context, builder: (_) => const _PhotoDetailsDialog());
    if (details == null || !mounted) return;
    final ok = await runGuarded(context, () => ref.read(platformApiProvider).uploadPhoto(widget.args.ws, widget.args.client,
        bytes: bytes, view: details.$1, customLabel: details.$2, takenOn: details.$3, notes: details.$4));
    if (ok && mounted) {
      showMessage(context, 'Photo saved privately.');
      _reload();
    }
  }

  Future<void> _delete(PhotoInfo p) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this photo?'),
        content: const Text('It is erased permanently.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final ok = await runGuarded(context, () => ref.read(platformApiProvider).deletePhoto(widget.args.ws, widget.args.client, p.id));
    if (ok) {
      _photoCache.remove(p.id);
      _reload();
    }
  }

  void _compare(List<PhotoInfo> photos) {
    final chosen = photos.where((p) => _selected.contains(p.id)).toList()..sort((a, b) => a.takenOn.compareTo(b.takenOn));
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => FcBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(title: const Text('Before and after')),
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                for (final (i, p) in chosen.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      children: [
                        Text(i == 0 ? 'Before' : 'After', style: Theme.of(context).textTheme.titleSmall),
                        Text('${_dayMonthYear(p.takenOn)} · ${p.viewLabel}', style: Theme.of(context).textTheme.bodySmall),
                        const SizedBox(height: 8),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: InteractiveViewer(child: _PhotoImage(args: widget.args, photo: p, fit: BoxFit.contain)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<(bool, List<PhotoInfo>)>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return _loading();
          if (snap.hasError) return _failed(snap.error, _reload);
          final (consent, photos) = snap.data!;
          final a = widget.args;
          final children = <Widget>[];
          if (a.isTrainer && !consent) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: PlatformMessage(
                icon: Icons.lock_outline,
                title: 'Photos need the client\'s permission',
                body: 'Ask your client to allow progress photos in their My progress page. Until then you can\'t add or see photos.',
              ),
            );
          }
          if (!a.isTrainer) {
            children.add(FcCard(
              padding: EdgeInsets.zero,
              child: SwitchListTile(
                key: const Key('photo-consent'),
                title: const Text('Share progress photos with my trainer'),
                subtitle: const Text('Photos are private: only you and your trainer can see them, never a public link.'),
                value: consent,
                onChanged: _setConsent,
              ),
            ));
            children.add(const SizedBox(height: 12));
          }
          children.add(FcHeading('Progress photos',
              subtitle: _selected.length == 2 ? 'Two photos selected' : 'Select two photos to compare them',
              actionLabel: 'Add photo', onAction: _upload));
          if (_selected.length == 2) {
            children.add(FcPrimaryButton(label: 'Compare before and after', icon: Icons.compare, onPressed: () => _compare(photos)));
            children.add(const SizedBox(height: 12));
          }
          if (photos.isEmpty) {
            children.add(const PlatformMessage(
                icon: Icons.photo_camera_outlined, title: 'No photos yet', body: 'Front, side and back photos taken every few weeks show change best.'));
          }
          final byDate = <DateTime, List<PhotoInfo>>{};
          for (final p in photos) {
            byDate.putIfAbsent(p.takenOn, () => []).add(p);
          }
          for (final date in byDate.keys.toList()..sort()) {
            children.add(Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 6),
              child: Text(_dayMonthYear(date), style: Theme.of(context).textTheme.labelLarge),
            ));
            children.add(Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in byDate[date]!)
                  GestureDetector(
                    key: Key('photo-${p.id}'),
                    onTap: () => setState(() {
                      if (_selected.contains(p.id)) {
                        _selected.remove(p.id);
                      } else {
                        if (_selected.length == 2) _selected.removeAt(0);
                        _selected.add(p.id);
                      }
                    }),
                    onLongPress: p.canDelete ? () => _delete(p) : null,
                    child: Container(
                      width: 110,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: _selected.contains(p.id) ? FitCoachColors.accent : FitCoachColors.border,
                            width: _selected.contains(p.id) ? 3 : 1),
                      ),
                      child: Column(
                        children: [
                          ClipRRect(
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
                            child: SizedBox(height: 140, width: 110, child: _PhotoImage(args: a, photo: p)),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(4),
                            child: Text(p.viewLabel, style: Theme.of(context).textTheme.bodySmall),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ));
          }
          if (photos.isNotEmpty) {
            children.add(Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('Press and hold a photo to delete it.', style: Theme.of(context).textTheme.bodySmall),
            ));
          }
          return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 32), children: children);
        },
      );
}

class _PhotoDetailsDialog extends StatefulWidget {
  const _PhotoDetailsDialog();
  @override
  State<_PhotoDetailsDialog> createState() => _PhotoDetailsDialogState();
}

class _PhotoDetailsDialogState extends State<_PhotoDetailsDialog> {
  String _view = 'front';
  DateTime _date = DateTime.now();
  final _label = TextEditingController();
  final _notes = TextEditingController();

  @override
  void dispose() {
    _label.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Photo details'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(spacing: 6, children: [
                for (final e in photoViews.entries)
                  ChoiceChip(label: Text(e.value), selected: _view == e.key, onSelected: (_) => setState(() => _view = e.key)),
              ]),
              if (_view == 'custom')
                TextField(controller: _label, maxLength: 60, decoration: const InputDecoration(labelText: 'Label, e.g. Posing')),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: Text(_dayMonthYear(_date)),
                onTap: () async {
                  final picked = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2015), lastDate: DateTime.now());
                  if (picked != null) setState(() => _date = picked);
                },
              ),
              TextField(controller: _notes, maxLength: 1000, decoration: const InputDecoration(labelText: 'Notes (optional)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, (_view, _label.text.trim(), _date, _notes.text.trim())),
              child: const Text('Save photo')),
        ],
      );
}

// ============================================================ client entry

/// "My progress" for a client: picks the workspace when they train in more
/// than one, then shows their progress.
class MyProgressScreen extends ConsumerStatefulWidget {
  const MyProgressScreen({super.key});

  @override
  ConsumerState<MyProgressScreen> createState() => _MyProgressScreenState();
}

class _MyProgressScreenState extends ConsumerState<MyProgressScreen> {
  String? _memberId;

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(platformProvider).value;
    final places = me?.memberships.where((m) => m.role == 'client').toList() ?? const <Membership>[];
    if (places.isEmpty) {
      return const PlatformPage(title: 'My progress', showBack: true, children: [
        PlatformMessage(
          icon: Icons.insights_outlined,
          title: 'Connect with a trainer first',
          body: 'Your measurements, goals and photos are kept with your trainer. Connect from My coaching.',
        ),
      ]);
    }
    final chosen = places.firstWhere((p) => p.memberId == _memberId, orElse: () => places.first);
    final screen = ClientProgressScreen(
      key: ValueKey(chosen.memberId),
      workspaceId: chosen.workspaceId,
      clientMemberId: chosen.memberId,
      clientName: me!.user.displayName,
      isTrainer: false,
    );
    if (places.length == 1) return screen;
    return Column(
      children: [
        Material(
          color: FitCoachColors.surface,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              child: DropdownButton<String>(
                value: chosen.memberId,
                isExpanded: true,
                items: [for (final p in places) DropdownMenuItem(value: p.memberId, child: Text(p.workspaceName))],
                onChanged: (v) => setState(() => _memberId = v),
              ),
            ),
          ),
        ),
        Expanded(child: screen),
      ],
    );
  }
}

// ============================================================ gym analytics

class GymProgressAnalyticsScreen extends ConsumerStatefulWidget {
  final String workspaceId;
  const GymProgressAnalyticsScreen({super.key, required this.workspaceId});

  @override
  ConsumerState<GymProgressAnalyticsScreen> createState() => _GymProgressAnalyticsScreenState();
}

class _GymProgressAnalyticsScreenState extends ConsumerState<GymProgressAnalyticsScreen> {
  late Future<GymProgressAnalytics> _future = ref.read(platformApiProvider).gymProgressAnalytics(widget.workspaceId);

  Widget _tile(String label, String value) => Expanded(
        child: FcCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, style: Theme.of(context).textTheme.headlineSmall),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PlatformPage(
        title: 'Client progression',
        showBack: true,
        children: [
          FutureBuilder<GymProgressAnalytics>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) return _loading();
              if (snap.hasError) {
                return _failed(snap.error, () => setState(() {
                      _future = ref.read(platformApiProvider).gymProgressAnalytics(widget.workspaceId);
                    }));
              }
              final a = snap.data!;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Totals across the gym. Individual measurements and photos stay private to each client and their trainer.',
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 12),
                  Row(children: [
                    _tile('Clients', '${a.totalClients}'),
                    const SizedBox(width: 8),
                    _tile('Trained in 30 days', '${a.clientsTrained30d}'),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    _tile('Clients with goals', '${a.clientsWithActiveGoals}'),
                    const SizedBox(width: 8),
                    _tile('Goals reached', '${a.completedGoals}'),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    _tile('Sessions in 30 days', '${a.sessionsCompleted30d}'),
                    const SizedBox(width: 8),
                    _tile('Per active client', a.avgSessionsPerActiveClient == null ? '–' : fmt(a.avgSessionsPerActiveClient!)),
                  ]),
                  const SizedBox(height: 16),
                  FcCard(
                    child: WeeklyBars(
                      counts: a.weeklyCompleted,
                      secondary: a.weeklyNoShows,
                      caption: 'Completed sessions per week (teal) and no-shows (red), last 8 weeks',
                    ),
                  ),
                  const SizedBox(height: 16),
                  const FcHeading('By trainer'),
                  FcCard(
                    child: Table(
                      columnWidths: const {0: FlexColumnWidth(2)},
                      children: [
                        TableRow(children: [
                          for (final t in ['Trainer', 'Clients', 'With goals', 'Sessions 30d'])
                            Text(t, style: Theme.of(context).textTheme.bodySmall),
                        ]),
                        for (final r in a.trainers)
                          TableRow(children: [
                            Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text('${r['name']}')),
                            Text('${r['clients']}'),
                            Text('${r['clients_with_active_goals']}'),
                            Text('${r['sessions_completed_30d']}'),
                          ]),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      );
}

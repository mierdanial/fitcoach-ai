import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';
import '../platform_controller.dart';
import '../platform_models.dart';
import '../scheduling_models.dart';
import '../training_models.dart';
import 'platform_ui.dart';
import '../../ui/app_date.dart';
import '../../ui/components.dart';

(Color, String) _statusStyle(TrainingSessionInfo s) => switch (s.status) {
      'completed' => (FitCoachColors.success, 'Completed'),
      'missed' => (FitCoachColors.danger, 'Missed'),
      'cancelled' => (FitCoachColors.textMuted, 'Cancelled'),
      'scheduled' => (FitCoachColors.accent, 'Scheduled'),
      _ => (FitCoachColors.warning, 'Draft'),
    };

/// One row in a list of sessions.
class SessionTile extends StatelessWidget {
  final TrainingSessionInfo session;
  final bool showClient;
  final bool showTrainer;
  final VoidCallback onTap;
  final bool grouped;

  const SessionTile({
    super.key,
    required this.session,
    required this.onTap,
    this.showClient = true,
    this.showTrainer = false,
    this.grouped = false,
  });

  @override
  Widget build(BuildContext context) {
    final s = session;
    final (color, label) = _statusStyle(s);
    final title = [if (showClient) s.clientName, if (showTrainer) 'with ${s.trainerName}'].join(' ');
    final summary = s.exerciseCount == 0
        ? sessionTypes[s.sessionType] ?? s.sessionType
        : '${s.exerciseCount} exercise${s.exerciseCount == 1 ? '' : 's'} · ${s.setCount} sets'
            '${s.totalVolumeKg > 0 ? ' · ${s.totalVolumeKg.round()} kg volume' : ''}';
    final row = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title.isEmpty ? (sessionTypes[s.sessionType] ?? 'Session') : title,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 2),
              Text('${s.whenLabel} · $summary',
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        const SizedBox(width: 8),
        StatusBadge(label, color: color),
      ],
    );
    if (grouped) {
      return InkWell(
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.fromLTRB(14, 10, 12, 10), child: row),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: FcCard(onTap: onTap, padding: const EdgeInsets.fromLTRB(14, 10, 12, 10), child: row),
    );
  }
}

/// Session rows sharing one card.
class SessionGroup extends StatelessWidget {
  final String? title;
  final List<SessionTile> tiles;

  const SessionGroup({super.key, this.title, required this.tiles});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: FcCard(
          padding: EdgeInsets.zero,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(FcRadius.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (title != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                    child: Text(title!, style: Theme.of(context).textTheme.titleMedium),
                  ),
                for (final (i, t) in tiles.indexed) ...[
                  if (i > 0 || title != null) const Divider(height: 1),
                  t,
                ],
              ],
            ),
          ),
        ),
      );
}

// =================================================================== trainer

/// Training tab for trainers (record and review their own sessions) and gym
/// owners/managers (read-only activity across the gym).
class TrainingScreen extends ConsumerStatefulWidget {
  final String workspaceId;
  final bool isAdmin;
  final bool isTrainer;

  const TrainingScreen({super.key, required this.workspaceId, required this.isAdmin, required this.isTrainer});

  @override
  ConsumerState<TrainingScreen> createState() => _TrainingScreenState();
}

class _TrainingData {
  final TrainingSummaryInfo summary;
  final List<TrainingSessionInfo> sessions;
  const _TrainingData(this.summary, this.sessions);
}

class _TrainingScreenState extends ConsumerState<TrainingScreen> {
  String? _clientFilter;
  String? _trainerFilter;
  DateTimeRange? _range;
  List<ClientInfo> _clients = const [];
  List<WorkspaceMemberInfo> _trainers = const [];
  late Future<_TrainingData> _future = _load();

  @override
  void initState() {
    super.initState();
    final api = ref.read(platformApiProvider);
    api.clients(widget.workspaceId).then((c) {
      if (mounted) setState(() => _clients = c);
    }, onError: (_) {});
    if (widget.isAdmin) {
      api.members(widget.workspaceId, role: 'trainer').then((t) {
        if (mounted) setState(() => _trainers = t);
      }, onError: (_) {});
    }
  }

  Future<_TrainingData> _load() async {
    final api = ref.read(platformApiProvider);
    final range = _range;
    final results = await Future.wait<Object>([
      api.trainingSummary(widget.workspaceId),
      api.sessions(widget.workspaceId,
          clientMemberId: _clientFilter,
          trainerMemberId: _trainerFilter,
          from: range?.start,
          to: range?.end.add(const Duration(days: 1))),
    ]);
    return _TrainingData(results[0] as TrainingSummaryInfo, results[1] as List<TrainingSessionInfo>);
  }

  void _reload() => setState(() {
        _future = _load();
      });

  Future<void> _openSession(TrainingSessionInfo s) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => s.canEdit
          ? SessionEditorScreen(workspaceId: widget.workspaceId, sessionId: s.id)
          : SessionDetailScreen(workspaceId: widget.workspaceId, sessionId: s.id),
    ));
    _reload();
  }

  Future<void> _create({String? appointmentId}) async {
    final api = ref.read(platformApiProvider);
    TrainingSessionInfo? created;
    if (appointmentId != null) {
      final ok = await runGuarded(context, () async {
        created = await api.createSession(widget.workspaceId, appointmentId: appointmentId);
      });
      if (!ok || created == null) return;
    } else {
      final mine = _clients.where((c) => c.trainerMemberId != null).toList();
      final choice = await showModalBottomSheet<(ClientInfo, int, String)>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _NewSessionSheet(clients: mine.isEmpty ? _clients : mine),
      );
      if (choice == null || !mounted) return;
      final (client, minutes, type) = choice;
      final ok = await runGuarded(context, () async {
        created = await api.createSession(widget.workspaceId,
            clientMemberId: client.memberId,
            startsAt: DateTime.now().subtract(Duration(minutes: minutes)),
            durationMinutes: minutes,
            sessionType: type);
      });
      if (!ok || created == null) return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SessionEditorScreen(workspaceId: widget.workspaceId, sessionId: created!.id),
    ));
    _reload();
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now.add(const Duration(days: 60)),
      initialDateRange: _range,
    );
    if (picked != null) {
      setState(() {
        _range = picked;
        _future = _load();
      });
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_TrainingData>(
        future: _future,
        builder: (context, snapshot) {
          final children = <Widget>[
            PageIntro(
              description:
                  widget.isTrainer ? 'Record what your clients did, set by set.' : 'Training activity across the gym.',
              actions: [
                if (widget.isTrainer)
                  FilledButton.icon(
                    onPressed: () => _create(),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('New session'),
                  ),
              ],
            ),
          ];
          if (snapshot.connectionState != ConnectionState.done) {
            children.add(const PageSkeleton(rows: 3));
          } else if (snapshot.hasError) {
            children.add(PlatformMessage(error: true, 
              icon: Icons.cloud_off_outlined,
              title: 'Could not load training',
              body: '${snapshot.error}',
              actionLabel: 'Try again',
              onAction: _reload,
            ));
          } else {
            final d = snapshot.data!;
            final sum = d.summary;
            children.add(StatGrid(maxColumns: 3, children: [
              StatCard(label: 'Completed', value: '${sum.completed}', icon: Icons.check_circle_outline),
              StatCard(label: 'Drafts', value: '${sum.drafts}', icon: Icons.edit_note),
              StatCard(
                  label: 'Attendance',
                  value: sum.attendanceRate == null ? '–' : '${(sum.attendanceRate! * 100).round()}%',
                  icon: Icons.how_to_reg_outlined),
            ]));
            if (sum.toRecord.isNotEmpty && widget.isTrainer) {
              children.add(const SizedBox(height: 16));
              children.add(SectionCard(
                title: 'Sessions to record (${sum.toRecord.length})',
                subtitle: 'Past appointments without a training record',
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final (i, a) in sum.toRecord.indexed) ...[
                      if (i > 0) const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(a.clientName, style: Theme.of(context).textTheme.titleSmall),
                                  Text(
                                      '${shortDate(a.localStart)}, ${hhmm(a.localStart)} · ${durationLabel(a.durationMinutes)}',
                                      style: Theme.of(context).textTheme.bodySmall),
                                ],
                              ),
                            ),
                            OutlinedButton(
                                onPressed: () => _create(appointmentId: a.appointmentId), child: const Text('Record')),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ));
            }
            if (widget.isAdmin && sum.byTrainer.isNotEmpty) {
              children.add(const SizedBox(height: 16));
              children.add(SectionCard(
                title: 'By trainer',
                child: Column(children: [
                  for (final r in sum.byTrainer)
                    _countRow(r['name'].toString(), r['completed'] as int, r['missed'] as int),
                ]),
              ));
            }
            if (sum.byClient.isNotEmpty) {
              children.add(const SizedBox(height: 16));
              children.add(SectionCard(
                title: 'By client',
                child: Column(children: [
                  for (final r in sum.byClient.take(10))
                    _countRow(r['name'].toString(), r['completed'] as int, r['missed'] as int),
                ]),
              ));
            }
            children.add(const SizedBox(height: 16));
            children.add(Text('Sessions', style: Theme.of(context).textTheme.titleLarge));
            children.add(const SizedBox(height: 8));
            children.add(Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_clients.isNotEmpty)
                  SizedBox(
                    width: 200,
                    child: DropdownButtonFormField<String?>(
                      key: const Key('client-filter'),
                      initialValue: _clientFilter,
                      isExpanded: true,
                      decoration: const InputDecoration(hintText: 'Client'),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('All clients')),
                        for (final c in _clients) DropdownMenuItem<String?>(value: c.memberId, child: Text(c.displayName)),
                      ],
                      onChanged: (v) => setState(() {
                        _clientFilter = v;
                        _future = _load();
                      }),
                    ),
                  ),
                if (widget.isAdmin && _trainers.isNotEmpty)
                  SizedBox(
                    width: 200,
                    child: DropdownButtonFormField<String?>(
                      key: const Key('trainer-filter'),
                      initialValue: _trainerFilter,
                      isExpanded: true,
                      decoration: const InputDecoration(hintText: 'Trainer'),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('All trainers')),
                        for (final t in _trainers) DropdownMenuItem<String?>(value: t.memberId, child: Text(t.displayName)),
                      ],
                      onChanged: (v) => setState(() {
                        _trainerFilter = v;
                        _future = _load();
                      }),
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: _pickRange,
                  icon: const Icon(Icons.date_range, size: 18),
                  label: Text(_range == null ? 'Any date' : AppDate.range(_range!.start, _range!.end)),
                ),
                if (_range != null)
                  IconButton(
                    tooltip: 'Clear dates',
                    onPressed: () => setState(() {
                      _range = null;
                      _future = _load();
                    }),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ));
            children.add(const SizedBox(height: 10));
            if (d.sessions.isEmpty) {
              children.add(PlatformMessage(
                icon: Icons.fitness_center,
                title: 'No sessions yet',
                body: widget.isTrainer
                    ? 'Record a session from a past appointment, or tap New session.'
                    : 'Sessions your trainers record will appear here.',
              ));
            }
            final drafts = d.sessions.where((s) => s.isDraft).toList();
            final done = d.sessions.where((s) => !s.isDraft).toList();
            if (drafts.isNotEmpty) {
              children.add(SessionGroup(title: 'Drafts', tiles: [
                for (final s in drafts)
                  SessionTile(session: s, showTrainer: widget.isAdmin, grouped: true, onTap: () => _openSession(s)),
              ]));
            }
            if (done.isNotEmpty) {
              children.add(SessionGroup(title: 'History', tiles: [
                for (final s in done)
                  SessionTile(session: s, showTrainer: widget.isAdmin, grouped: true, onTap: () => _openSession(s)),
              ]));
            }
          }
          return RefreshIndicator(
            onRefresh: () async {
              _reload();
              await _future.then((_) {}, onError: (_) {});
            },
            child: ListView(
              padding: EdgeInsets.fromLTRB(FcSpace.page(MediaQuery.sizeOf(context).width), FcSpace.xl,
                  FcSpace.page(MediaQuery.sizeOf(context).width), FcSpace.xxl),
              children: children,
            ),
          );
        },
      );

  Widget _countRow(String name, int completed, int missed) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)),
            Text('$completed done', style: const TextStyle(color: FitCoachColors.success)),
            if (missed > 0) ...[
              const SizedBox(width: 10),
              Text('$missed missed', style: const TextStyle(color: FitCoachColors.danger)),
            ],
          ],
        ),
      );
}

class _NewSessionSheet extends StatefulWidget {
  final List<ClientInfo> clients;
  const _NewSessionSheet({required this.clients});

  @override
  State<_NewSessionSheet> createState() => _NewSessionSheetState();
}

class _NewSessionSheetState extends State<_NewSessionSheet> {
  ClientInfo? _client;
  int _minutes = 60;
  String _type = 'personal_training';

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('New training session', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text('For a session that just happened without a booking. You can change the time in the editor.',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 14),
            if (widget.clients.isEmpty)
              const Text('You have no clients yet.')
            else
              DropdownButtonFormField<ClientInfo>(
                key: const Key('new-session-client'),
                initialValue: _client,
                decoration: const InputDecoration(labelText: 'Client'),
                items: [for (final c in widget.clients) DropdownMenuItem(value: c, child: Text(c.displayName))],
                onChanged: (v) => setState(() => _client = v),
              ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _minutes,
              decoration: const InputDecoration(labelText: 'Length'),
              items: [for (final m in [30, 45, 60, 75, 90, 120]) DropdownMenuItem(value: m, child: Text(durationLabel(m)))],
              onChanged: (v) => setState(() => _minutes = v ?? 60),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Type'),
              items: [for (final e in sessionTypes.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => _type = v ?? _type),
            ),
            const SizedBox(height: 16),
            FcPrimaryButton(
              label: 'Start recording',
              icon: Icons.edit_note,
              onPressed: _client == null ? null : () => Navigator.pop(context, (_client!, _minutes, _type)),
            ),
          ],
        ),
      );
}

// ============================================================ session editor

/// Record or edit a session: details, exercises with individual sets, notes.
class SessionEditorScreen extends ConsumerStatefulWidget {
  final String workspaceId;
  final String sessionId;

  const SessionEditorScreen({super.key, required this.workspaceId, required this.sessionId});

  @override
  ConsumerState<SessionEditorScreen> createState() => _SessionEditorScreenState();
}

class _SessionEditorScreenState extends ConsumerState<SessionEditorScreen> {
  TrainingSessionInfo? _session;
  Object? _error;
  bool _busy = false;
  bool _dirty = false;

  late DateTime _start;
  int _minutes = 60;
  String _type = 'personal_training';
  List<SessionExerciseData> _exercises = [];
  final _notes = TextEditingController();
  final _feedback = TextEditingController();
  final _private = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
    for (final c in [_notes, _feedback, _private]) {
      c.addListener(_markDirty);
    }
  }

  @override
  void dispose() {
    for (final c in [_notes, _feedback, _private]) {
      c.dispose();
    }
    super.dispose();
  }

  void _markDirty() {
    if (!_dirty && _session != null) setState(() => _dirty = true);
  }

  Future<void> _load() async {
    try {
      _apply(await ref.read(platformApiProvider).session(widget.workspaceId, widget.sessionId));
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  void _apply(TrainingSessionInfo s) {
    if (!mounted) return;
    setState(() {
      _session = s;
      _start = DateTime.parse(s.startsAt).toLocal();
      _minutes = s.durationMinutes;
      _type = s.sessionType;
      _exercises = s.exercises;
      _notes.text = s.notes;
      _feedback.text = s.trainerFeedback;
      _private.text = s.privateNotes ?? '';
      _dirty = false;
    });
  }

  String? _problem() {
    for (final e in _exercises) {
      for (var i = 0; i < e.sets.length; i++) {
        final need = e.sets[i].problem(e.measure);
        if (need != null) return '${e.exerciseName}, set ${i + 1}: add $need.';
      }
    }
    return null;
  }

  Future<bool> _save({bool quiet = false}) async {
    final problem = _problem();
    if (problem != null) {
      showMessage(context, problem);
      return false;
    }
    setState(() => _busy = true);
    TrainingSessionInfo? saved;
    final ok = await runGuarded(context, () async {
      saved = await ref.read(platformApiProvider).saveSession(widget.workspaceId, widget.sessionId,
          startsAt: _start,
          durationMinutes: _minutes,
          sessionType: _type,
          notes: _notes.text.trim(),
          trainerFeedback: _feedback.text.trim(),
          privateNotes: _private.text.trim(),
          exercises: _exercises);
    });
    if (!mounted) return false;
    setState(() => _busy = false);
    if (ok && saved != null) {
      _apply(saved!);
      if (!quiet) showMessage(context, 'Saved.');
    }
    return ok;
  }

  Future<void> _complete() async {
    if (_exercises.isEmpty) {
      showMessage(context, 'Add at least one exercise before completing.');
      return;
    }
    final attendance = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('How did the client attend?'),
        children: [
          SimpleDialogOption(onPressed: () => Navigator.pop(context, 'attended'), child: const Text('On time')),
          SimpleDialogOption(onPressed: () => Navigator.pop(context, 'late'), child: const Text('Arrived late')),
        ],
      ),
    );
    if (attendance == null || !mounted) return;
    if (!await _save(quiet: true) || !mounted) return;
    await _action('complete', 'Session completed and shared with the client.', attendance: attendance);
  }

  Future<void> _action(String action, String done, {String? attendance}) async {
    setState(() => _busy = true);
    TrainingSessionInfo? result;
    final ok = await runGuarded(context, () async {
      result = await ref.read(platformApiProvider).sessionAction(widget.workspaceId, widget.sessionId, action,
          attendance: attendance);
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok && result != null) {
      _apply(result!);
      showMessage(context, done);
    }
  }

  Future<void> _confirmAction(String action, String title, String body, String done) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Back')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirm')),
        ],
      ),
    );
    if (yes == true && mounted) await _action(action, done);
  }

  Future<void> _addExercise() async {
    final picked = await showModalBottomSheet<ExerciseInfo>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ExercisePickerSheet(workspaceId: widget.workspaceId),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _exercises = [..._exercises, SessionExerciseData.start(picked)];
      _dirty = true;
    });
  }

  Future<void> _pickStart() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _start,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_start));
    if (time == null || !mounted) return;
    setState(() {
      _start = DateTime(date.year, date.month, date.day, time.hour, time.minute);
      _dirty = true;
    });
  }

  void _change(VoidCallback update) => setState(() {
        update();
        _dirty = true;
      });

  @override
  Widget build(BuildContext context) {
    final s = _session;
    if (s == null) {
      return PlatformPage(title: 'Training session', showBack: true, children: [
        if (_error != null)
          PlatformMessage(error: true, icon: Icons.cloud_off_outlined, title: 'Could not open the session', body: '$_error',
              actionLabel: 'Try again', onAction: _load)
        else
          const PageSkeleton(rows: 3),
      ]);
    }
    final editable = s.canEdit && (s.isDraft || s.status == 'completed');
    if (!editable) return SessionDetailScreen(workspaceId: widget.workspaceId, sessionId: s.id, initial: s);
    final (color, label) = _statusStyle(s);
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Leave without saving?'),
            content: const Text('Your changes to this session have not been saved.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep editing')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Discard')),
            ],
          ),
        );
        if (leave == true && context.mounted) {
          setState(() => _dirty = false);
          Navigator.of(context).pop();
        }
      },
      child: PlatformPage(
        title: s.clientName,
        showBack: true,
        actions: [
          TextButton(
            onPressed: _busy || !_dirty ? null : () => _save(),
            child: Text(_dirty ? 'Save' : 'Saved'),
          ),
        ],
        children: [
          FcCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Session details', style: Theme.of(context).textTheme.titleSmall)),
                    StatusPill(label, color: color),
                  ],
                ),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event),
                  title: Text('${longDate(_start)}, ${hhmm(_start)}'),
                  subtitle: s.appointmentId != null ? const Text('From an appointment') : null,
                  trailing: const Icon(Icons.edit_outlined, size: 18),
                  onTap: _pickStart,
                ),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: _minutes,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Length'),
                        items: [
                          for (final m in {..._durations, _minutes}.toList()..sort())
                            DropdownMenuItem(value: m, child: Text(durationLabel(m))),
                        ],
                        onChanged: (v) => _change(() => _minutes = v ?? _minutes),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _type,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Type'),
                        items: [for (final e in sessionTypes.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                        onChanged: (v) => _change(() => _type = v ?? _type),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          FcHeading('Exercises (${_exercises.length})', actionLabel: 'Add', onAction: _addExercise),
          if (_exercises.isEmpty)
            PlatformMessage(
              icon: Icons.fitness_center,
              title: 'No exercises yet',
              body: 'Add the exercises the client did, then record each set.',
              actionLabel: 'Add exercise',
              onAction: _addExercise,
            ),
          for (var i = 0; i < _exercises.length; i++)
            _ExerciseEditor(
              key: ObjectKey(_exercises[i]),
              data: _exercises[i],
              index: i,
              count: _exercises.length,
              onChanged: () => _change(() {}),
              onMove: (delta) => _change(() {
                final list = [..._exercises];
                final item = list.removeAt(i);
                list.insert(i + delta, item);
                _exercises = list;
              }),
              onRemove: () => _change(() => _exercises = [..._exercises]..removeAt(i)),
            ),
          if (_exercises.isNotEmpty)
            TextButton.icon(onPressed: _addExercise, icon: const Icon(Icons.add), label: const Text('Add exercise')),
          const SizedBox(height: 12),
          const FcHeading('Notes'),
          FcCard(
            child: Column(
              children: [
                TextField(
                  controller: _notes,
                  maxLength: 4000,
                  maxLines: 4,
                  minLines: 2,
                  decoration: const InputDecoration(labelText: 'Session notes', helperText: 'Shared with the client.'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _feedback,
                  maxLength: 4000,
                  maxLines: 4,
                  minLines: 2,
                  decoration: const InputDecoration(labelText: 'Feedback for the client', helperText: 'Shared with the client.'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _private,
                  maxLength: 4000,
                  maxLines: 4,
                  minLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Private notes',
                    helperText: 'Only you can read these, unless your gym owner allows managers to.',
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (s.isDraft) ...[
            FcPrimaryButton(label: 'Complete session', icon: Icons.check, loading: _busy, onPressed: _busy ? null : _complete),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _busy ? null : () => _save(),
              child: const Text('Save as draft'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: _busy
                        ? null
                        : () => _confirmAction('missed', 'Mark as missed?',
                            'Records that the client did not attend (a no-show).', 'Marked as missed.'),
                    child: const Text('Client didn\'t attend'),
                  ),
                ),
                Expanded(
                  child: TextButton(
                    onPressed: _busy
                        ? null
                        : () => _confirmAction('cancel', 'Cancel this session record?',
                            'The record is kept as cancelled.', 'Session cancelled.'),
                    child: const Text('Cancel session'),
                  ),
                ),
              ],
            ),
          ] else
            FcPrimaryButton(
              label: _dirty ? 'Save changes' : 'Saved',
              icon: Icons.check,
              loading: _busy,
              onPressed: _dirty ? () => _save() : null,
            ),
        ],
      ),
    );
  }

  static const _durations = [30, 45, 60, 75, 90, 120];
}

/// One exercise with its sets, inputs shaped by how the exercise is measured.
class _ExerciseEditor extends StatefulWidget {
  final SessionExerciseData data;
  final int index;
  final int count;
  final VoidCallback onChanged;
  final ValueChanged<int> onMove;
  final VoidCallback onRemove;

  const _ExerciseEditor({
    super.key,
    required this.data,
    required this.index,
    required this.count,
    required this.onChanged,
    required this.onMove,
    required this.onRemove,
  });

  @override
  State<_ExerciseEditor> createState() => _ExerciseEditorState();
}

class _ExerciseEditorState extends State<_ExerciseEditor> {
  bool _showMore = false;

  SessionExerciseData get d => widget.data;

  Widget _number(String label, num? value, ValueChanged<String> onChanged, {bool decimal = false, Key? key}) => Expanded(
        child: TextFormField(
          key: key,
          initialValue: value == null ? '' : (value is double && value == value.roundToDouble() ? value.toInt().toString() : '$value'),
          keyboardType: TextInputType.numberWithOptions(decimal: decimal || label.contains('min')),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.:]'))],
          decoration: InputDecoration(labelText: label, isDense: true),
          onChanged: onChanged,
        ),
      );

  /// "20" -> minutes (or seconds for holds), "1:30" -> 90 seconds.
  int? _parseTime(String text, {required bool minutes}) {
    final t = text.trim();
    if (t.isEmpty) return null;
    if (t.contains(':')) {
      final parts = t.split(':');
      final m = int.tryParse(parts[0]) ?? 0, s = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0;
      return m * 60 + s;
    }
    final v = double.tryParse(t);
    if (v == null) return null;
    return minutes ? (v * 60).round() : v.round();
  }

  Widget _setRow(int i, SetData set) {
    final prefix = 'ex${widget.index}-set$i';
    final fields = switch (d.measure) {
      'weight_reps' => [
          _number('kg', set.weightKg, (v) {
            set.weightKg = double.tryParse(v);
            widget.onChanged();
          }, decimal: true, key: Key('$prefix-kg')),
          const SizedBox(width: 8),
          _number('Reps', set.reps, (v) {
            set.reps = int.tryParse(v);
            widget.onChanged();
          }, key: Key('$prefix-reps')),
        ],
      'reps' => [
          _number('Reps', set.reps, (v) {
            set.reps = int.tryParse(v);
            widget.onChanged();
          }, key: Key('$prefix-reps')),
        ],
      'duration' => [
          _number('Seconds', set.durationSeconds, (v) {
            set.durationSeconds = _parseTime(v, minutes: false);
            widget.onChanged();
          }, key: Key('$prefix-sec')),
        ],
      _ => [
          _number('Time (min)', set.durationSeconds == null ? null : set.durationSeconds! / 60, (v) {
            set.durationSeconds = _parseTime(v, minutes: true);
            widget.onChanged();
          }, decimal: true, key: Key('$prefix-min')),
          const SizedBox(width: 8),
          _number('km', set.distanceM == null ? null : set.distanceM! / 1000, (v) {
            final km = double.tryParse(v);
            set.distanceM = km == null ? null : km * 1000;
            widget.onChanged();
          }, decimal: true, key: Key('$prefix-km')),
        ],
    };
    return Padding(
      key: ObjectKey(set),
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(width: 44, child: Text('Set ${i + 1}', style: Theme.of(context).textTheme.bodySmall)),
          ...fields,
          IconButton(
            tooltip: 'Remove set ${i + 1}',
            onPressed: d.sets.length == 1
                ? null
                : () {
                    setState(() => d.sets.removeAt(i));
                    widget.onChanged();
                  },
            icon: const Icon(Icons.remove_circle_outline, size: 20),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: FcCard(
          padding: const EdgeInsets.fromLTRB(14, 6, 4, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('${widget.index + 1}. ${d.exerciseName}', style: Theme.of(context).textTheme.titleSmall),
                  ),
                  IconButton(
                    tooltip: 'Move ${d.exerciseName} up',
                    onPressed: widget.index == 0 ? null : () => widget.onMove(-1),
                    icon: const Icon(Icons.arrow_upward, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Move ${d.exerciseName} down',
                    onPressed: widget.index == widget.count - 1 ? null : () => widget.onMove(1),
                    icon: const Icon(Icons.arrow_downward, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Remove ${d.exerciseName}',
                    onPressed: widget.onRemove,
                    icon: const Icon(Icons.delete_outline, size: 20),
                  ),
                ],
              ),
              for (var i = 0; i < d.sets.length; i++) _setRow(i, d.sets[i]),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: d.sets.length >= 30
                        ? null
                        : () {
                            setState(() => d.sets.add(d.sets.last.copy()));
                            widget.onChanged();
                          },
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add set'),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _showMore = !_showMore),
                    child: Text(_showMore ? 'Less' : 'Rest and notes'),
                  ),
                ],
              ),
              if (_showMore)
                Padding(
                  padding: const EdgeInsets.only(right: 10, bottom: 4),
                  child: Column(
                    children: [
                      TextFormField(
                        initialValue: d.restSeconds?.toString() ?? '',
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        decoration: const InputDecoration(labelText: 'Rest between sets (seconds)', isDense: true),
                        onChanged: (v) {
                          d.restSeconds = int.tryParse(v);
                          widget.onChanged();
                        },
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        initialValue: d.notes,
                        maxLength: 1000,
                        decoration: const InputDecoration(labelText: 'Notes for this exercise', isDense: true),
                        onChanged: (v) {
                          d.notes = v;
                          widget.onChanged();
                        },
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
}

/// Search the library by name, muscle or equipment, filter by category, or
/// add a custom exercise. Returns the chosen exercise.
class ExercisePickerSheet extends ConsumerStatefulWidget {
  final String workspaceId;
  const ExercisePickerSheet({super.key, required this.workspaceId});

  @override
  ConsumerState<ExercisePickerSheet> createState() => _ExercisePickerSheetState();
}

class _ExercisePickerSheetState extends ConsumerState<ExercisePickerSheet> {
  String _query = '';
  String? _category;
  List<ExerciseInfo> _all = const [];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await ref.read(platformApiProvider).exercises(widget.workspaceId);
      if (mounted) setState(() => _all = list);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<ExerciseInfo> get _shown {
    final q = _query.trim().toLowerCase();
    return _all.where((e) {
      if (_category != null && e.category != _category) return false;
      if (q.isEmpty) return true;
      return e.name.toLowerCase().contains(q) ||
          e.muscleGroup.toLowerCase().contains(q) ||
          e.equipment.toLowerCase().contains(q);
    }).toList();
  }

  Future<void> _createCustom() async {
    final created = await showDialog<ExerciseInfo>(
      context: context,
      builder: (_) => _CustomExerciseDialog(workspaceId: widget.workspaceId, initialName: _query.trim(), category: _category),
    );
    if (created != null && mounted) Navigator.pop(context, created);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.85,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.viewInsetsOf(context).bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('exercise-search'),
                autofocus: true,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search exercises, muscles or equipment'),
                onChanged: (v) => setState(() => _query = v),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final c in [null, ...exerciseCategories.keys])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(c == null ? 'All' : exerciseCategories[c]!),
                          selected: _category == c,
                          onSelected: (_) => setState(() => _category = c),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                        ? Center(child: Text('$_error'))
                        : ListView(
                            children: [
                              for (final e in _shown)
                                ListTile(
                                  title: Text(e.name),
                                  subtitle: Text(
                                    [exerciseCategories[e.category] ?? e.category, if (e.muscleGroup.isNotEmpty) e.muscleGroup,
                                      if (e.equipment.isNotEmpty) e.equipment].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: e.custom ? const StatusPill('Custom') : null,
                                  onTap: () => Navigator.pop(context, e),
                                ),
                              ListTile(
                                leading: const Icon(Icons.add),
                                title: Text(_query.trim().isEmpty ? 'Add a custom exercise' : 'Add "${_query.trim()}" as a custom exercise'),
                                onTap: _createCustom,
                              ),
                            ],
                          ),
              ),
            ],
          ),
        ),
      );
}

class _CustomExerciseDialog extends ConsumerStatefulWidget {
  final String workspaceId;
  final String initialName;
  final String? category;
  const _CustomExerciseDialog({required this.workspaceId, required this.initialName, this.category});

  @override
  ConsumerState<_CustomExerciseDialog> createState() => _CustomExerciseDialogState();
}

class _CustomExerciseDialogState extends ConsumerState<_CustomExerciseDialog> {
  late final _name = TextEditingController(text: widget.initialName);
  final _muscles = TextEditingController();
  final _equipment = TextEditingController();
  late String _category = widget.category ?? 'full_body';
  String _measure = 'weight_reps';
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _muscles.dispose();
    _equipment.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().length < 2) {
      setState(() => _error = 'Give the exercise a name.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final created = await ref.read(platformApiProvider).createExercise(widget.workspaceId,
          name: _name.text, category: _category, measure: _measure, muscleGroup: _muscles.text, equipment: _equipment.text);
      if (mounted) Navigator.pop(context, created);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Custom exercise'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(key: const Key('custom-name'), controller: _name, maxLength: 120, decoration: const InputDecoration(labelText: 'Name')),
              DropdownButtonFormField<String>(
                initialValue: _category,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [for (final e in exerciseCategories.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _category = v ?? _category),
              ),
              DropdownButtonFormField<String>(
                initialValue: _measure,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Recorded as'),
                items: [for (final e in exerciseMeasures.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _measure = v ?? _measure),
              ),
              TextField(controller: _muscles, maxLength: 80, decoration: const InputDecoration(labelText: 'Target muscles (optional)')),
              TextField(controller: _equipment, maxLength: 80, decoration: const InputDecoration(labelText: 'Equipment (optional)')),
              if (_error != null) Text(_error!, style: const TextStyle(color: FitCoachColors.danger)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Adding…' : 'Add')),
        ],
      );
}

// ============================================================ read-only view

/// Session summary for clients, gym admins and finished records.
class SessionDetailScreen extends ConsumerStatefulWidget {
  final String workspaceId;
  final String sessionId;
  final TrainingSessionInfo? initial;

  const SessionDetailScreen({super.key, required this.workspaceId, required this.sessionId, this.initial});

  @override
  ConsumerState<SessionDetailScreen> createState() => _SessionDetailScreenState();
}

class _SessionDetailScreenState extends ConsumerState<SessionDetailScreen> {
  late Future<TrainingSessionInfo> _future = widget.initial != null
      ? Future.value(widget.initial!)
      : ref.read(platformApiProvider).session(widget.workspaceId, widget.sessionId);

  @override
  Widget build(BuildContext context) => FutureBuilder<TrainingSessionInfo>(
        future: _future,
        builder: (context, snapshot) {
          final s = snapshot.data;
          return PlatformPage(
            title: s == null ? 'Training session' : longDate(s.localStart),
            showBack: true,
            children: [
              if (snapshot.hasError)
                PlatformMessage(error: true, 
                  icon: Icons.cloud_off_outlined,
                  title: 'Could not open the session',
                  body: '${snapshot.error}',
                  actionLabel: 'Try again',
                  onAction: () => setState(() {
                    _future = ref.read(platformApiProvider).session(widget.workspaceId, widget.sessionId);
                  }),
                )
              else if (s == null)
                const PageSkeleton(rows: 3)
              else
                ...SessionSummary.build(context, s),
            ],
          );
        },
      );
}

class SessionSummary {
  static List<Widget> build(BuildContext context, TrainingSessionInfo s) {
    final theme = Theme.of(context).textTheme;
    final (color, label) = _statusStyle(s);
    Widget fact(String name, String value) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: theme.labelSmall?.copyWith(color: FitCoachColors.textMuted)),
              const SizedBox(height: 2),
              Text(value, style: theme.bodyLarge?.copyWith(fontWeight: FontWeight.w600, color: FitCoachColors.textPrimary)),
            ],
          ),
        );
    Widget block(String title, String text, {Widget? badge}) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: FcCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [Expanded(child: Text(title, style: theme.titleSmall)), if (badge != null) badge]),
                const SizedBox(height: 6),
                Text(text, style: theme.bodyLarge),
              ],
            ),
          ),
        );
    return [
      FcCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(s.clientName, style: theme.titleLarge?.copyWith(fontSize: 18))),
                const SizedBox(width: 8),
                StatusPill(label, color: color),
              ],
            ),
            const SizedBox(height: 2),
            Text('with ${s.trainerName} · ${sessionTypes[s.sessionType] ?? s.sessionType}', style: theme.bodyMedium),
            const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider()),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                fact('Time', '${hhmm(s.localStart)}–${hhmm(s.localEnd)}'),
                fact('Duration', durationLabel(s.durationMinutes)),
                fact('Attendance', attendanceLabel(s.attendance)),
              ],
            ),
            if (s.totalVolumeKg > 0) ...[
              const SizedBox(height: 10),
              Text('Total volume ${s.totalVolumeKg.round()} kg', style: theme.bodySmall),
            ],
          ],
        ),
      ),
      if (s.trainerFeedback.isNotEmpty) block('Trainer feedback', s.trainerFeedback),
      const SizedBox(height: 16),
      FcHeading('Exercises (${s.exercises.length})'),
      if (s.exercises.isEmpty) const Text('No exercises recorded.'),
      for (final e in s.exercises)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: FcCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(e.exerciseName, style: theme.titleSmall),
                const SizedBox(height: 4),
                for (var i = 0; i < e.sets.length; i++) ...[
                  if (i > 0) const Divider(),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Expanded(child: Text('Set ${i + 1}', style: theme.bodyMedium)),
                        Text(formatSet(e.sets[i]),
                            style: theme.bodyLarge?.copyWith(fontWeight: FontWeight.w600, color: FitCoachColors.textPrimary)),
                      ],
                    ),
                  ),
                ],
                if (e.restSeconds != null || e.notes.isNotEmpty) const SizedBox(height: 4),
                if (e.restSeconds != null) Text('Rest ${formatDuration(e.restSeconds!)}', style: theme.bodySmall),
                if (e.notes.isNotEmpty) Text(e.notes, style: theme.bodySmall),
              ],
            ),
          ),
        ),
      if (s.notes.isNotEmpty) block('Session notes', s.notes),
      if ((s.privateNotes ?? '').isNotEmpty)
        block('Private notes', s.privateNotes!,
            badge: const StatusBadge('Trainer only', color: FitCoachColors.textMuted, icon: Icons.lock_outline)),
    ];
  }
}

// ==================================================================== client

/// Client's completed sessions and training consistency.
class MyTrainingScreen extends ConsumerStatefulWidget {
  const MyTrainingScreen({super.key});

  @override
  ConsumerState<MyTrainingScreen> createState() => _MyTrainingScreenState();
}

class _MyTrainingScreenState extends ConsumerState<MyTrainingScreen> {
  late Future<(ConsistencyInfo, List<TrainingSessionInfo>)> _future = ref.read(platformApiProvider).myTraining();

  @override
  Widget build(BuildContext context) => PlatformPage(
        title: 'My training',
        showBack: true,
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => setState(() {
              _future = ref.read(platformApiProvider).myTraining();
            }),
            icon: const Icon(Icons.refresh),
          ),
        ],
        children: [
          FutureBuilder<(ConsistencyInfo, List<TrainingSessionInfo>)>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const PageSkeleton(rows: 3);
              }
              if (snapshot.hasError) {
                return PlatformMessage(error: true, icon: Icons.cloud_off_outlined, title: 'Could not load your training', body: '${snapshot.error}');
              }
              final (c, sessions) = snapshot.data!;
              final max = c.weeklyCounts.fold<int>(1, (m, v) => v > m ? v : m);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FcCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Consistency', style: Theme.of(context).textTheme.titleSmall),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            _stat(context, '${c.thisMonth}', 'this month'),
                            _stat(context, '${c.totalCompleted}', 'sessions in total'),
                            _stat(context, '${c.weekStreak}', 'week streak'),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 76,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              for (var i = 0; i < c.weeklyCounts.length; i++)
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 3),
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        Container(
                                          height: 8 + 40 * c.weeklyCounts[i] / max,
                                          decoration: BoxDecoration(
                                            color: c.weeklyCounts[i] == 0 ? FitCoachColors.input : FitCoachColors.teal,
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(i == c.weeklyCounts.length - 1 ? 'Now' : '', style: Theme.of(context).textTheme.labelSmall),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Text('Sessions per week, last ${c.weeklyCounts.length} weeks', style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const FcHeading('Sessions'),
                  if (sessions.isEmpty)
                    const PlatformMessage(
                      icon: Icons.fitness_center,
                      title: 'No sessions yet',
                      body: 'When your trainer completes a session with you, it appears here with every set you did.',
                    ),
                  for (final s in sessions)
                    SessionTile(
                      session: s,
                      showClient: false,
                      showTrainer: true,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => SessionDetailScreen(workspaceId: s.workspaceId, sessionId: s.id, initial: s),
                      )),
                    ),
                ],
              );
            },
          ),
        ],
      );

  Widget _stat(BuildContext context, String value, String label) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: Theme.of(context).textTheme.headlineSmall),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      );
}

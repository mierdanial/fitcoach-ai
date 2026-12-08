import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';
import '../platform_controller.dart';
import '../platform_models.dart';
import '../scheduling_models.dart';
import 'appointment_widgets.dart';
import 'platform_ui.dart';
import '../../ui/components.dart';

/// Client books a session with a trainer they are allowed to book.
class BookingScreen extends ConsumerStatefulWidget {
  const BookingScreen({super.key});

  @override
  ConsumerState<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends ConsumerState<BookingScreen> {
  String? _workspaceId;
  Future<List<BookableTrainer>>? _trainers;
  BookableTrainer? _trainer;
  int? _duration;
  SlotInfo? _slot;
  final _note = TextEditingController();
  bool _booking = false;
  int _slotReloads = 0; // bumps the picker to refetch free times

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _chooseWorkspace(String id) {
    setState(() {
      _workspaceId = id;
      _trainer = null;
      _duration = null;
      _slot = null;
      _trainers = ref.read(platformApiProvider).bookableTrainers(id).then((list) {
        if (list.length == 1 && mounted) {
          setState(() {
            _trainer = list.first;
            _duration = list.first.durations.first;
          });
        }
        return list;
      });
    });
  }

  Future<void> _book() async {
    final slot = _slot, trainer = _trainer, duration = _duration;
    if (slot == null || trainer == null || duration == null) return;
    setState(() => _booking = true);
    final ok = await runGuarded(
      context,
      () => ref.read(platformApiProvider).book(_workspaceId!,
          trainerMemberId: trainer.memberId,
          startsAt: slot.startsAt,
          durationMinutes: duration,
          note: _note.text.trim()),
    );
    if (!mounted) return;
    setState(() => _booking = false);
    if (ok) {
      showMessage(context, 'Request sent for ${shortDate(slot.localStart)} at ${hhmm(slot.localStart)}. '
          '${trainer.name} will confirm it.');
      Navigator.of(context).pop(true);
    } else {
      // The time may have just been taken: refresh the free times.
      setState(() {
        _slot = null;
        _slotReloads++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(platformProvider).value;
    final places = me?.memberships.where((m) => m.role == 'client').toList() ?? const <Membership>[];
    if (_workspaceId == null && places.length == 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _workspaceId == null) _chooseWorkspace(places.first.workspaceId);
      });
    }
    return PlatformPage(
      title: 'Book a session',
      showBack: true,
      children: [
        if (places.isEmpty)
          const PlatformMessage(
            icon: Icons.sports_gymnastics,
            title: 'Connect with a trainer first',
            body: 'Once a trainer or gym accepts you as a client, you can book sessions here.',
          ),
        if (places.length > 1) ...[
          DropdownButtonFormField<String>(
            initialValue: _workspaceId,
            decoration: const InputDecoration(labelText: 'Where'),
            items: [for (final p in places) DropdownMenuItem(value: p.workspaceId, child: Text(p.workspaceName))],
            onChanged: (v) => v == null ? null : _chooseWorkspace(v),
          ),
          const SizedBox(height: 16),
        ],
        if (_trainers != null)
          FutureBuilder<List<BookableTrainer>>(
            future: _trainers,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const PageSkeleton(rows: 3);
              }
              if (snapshot.hasError) {
                return PlatformMessage(error: true, 
                  icon: Icons.cloud_off_outlined,
                  title: 'Could not load trainers',
                  body: '${snapshot.error}',
                  actionLabel: 'Try again',
                  onAction: () => _chooseWorkspace(_workspaceId!),
                );
              }
              final trainers = snapshot.data!;
              if (trainers.isEmpty) {
                return const PlatformMessage(
                  icon: Icons.hourglass_empty,
                  title: 'No trainer assigned yet',
                  body: 'Your gym will assign you a trainer. You can book once they do.',
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (trainers.length > 1) ...[
                    DropdownButtonFormField<String>(
                      initialValue: _trainer?.memberId,
                      decoration: const InputDecoration(labelText: 'Trainer'),
                      items: [for (final t in trainers) DropdownMenuItem(value: t.memberId, child: Text(t.name))],
                      onChanged: (v) => setState(() {
                        _trainer = trainers.firstWhere((t) => t.memberId == v);
                        _duration = _trainer!.durations.first;
                        _slot = null;
                      }),
                    ),
                    const SizedBox(height: 16),
                  ] else ...[
                    FcCard(
                      child: Row(
                        children: [
                          InitialsAvatar(trainers.first.name, size: 40),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('With ${trainers.first.name}', style: Theme.of(context).textTheme.titleMedium),
                                Text(_placeName(places), style: Theme.of(context).textTheme.bodySmall),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (_trainer != null) ...[
                    Text('Session length', style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final d in _trainer!.durations)
                          ChoiceChip(
                            showCheckmark: false,
                            label: Text(durationLabel(d)),
                            selected: _duration == d,
                            onSelected: (_) => setState(() {
                              _duration = d;
                              _slot = null;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    FcCard(
                      child: SlotPicker(
                        key: ValueKey('${_trainer!.memberId}-$_duration-$_slotReloads'),
                        workspaceId: _workspaceId!,
                        trainerMemberId: _trainer!.memberId,
                        duration: _duration!,
                        onSelected: (s) => setState(() => _slot = s),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _note,
                      maxLength: 500,
                      maxLines: 3,
                      minLines: 1,
                      decoration: const InputDecoration(
                          labelText: 'Note for your trainer (optional)', hintText: 'What you want to work on'),
                    ),
                    const SizedBox(height: 8),
                    FcPrimaryButton(
                      label: _slot == null
                          ? 'Choose a time'
                          : 'Request ${shortDate(_slot!.localStart)} at ${hhmm(_slot!.localStart)}',
                      icon: Icons.send_rounded,
                      loading: _booking,
                      onPressed: _slot == null ? null : _book,
                    ),
                    const SizedBox(height: 8),
                    Text('Your trainer confirms each request. Times are local to ${_placeName(places)}.',
                        style: Theme.of(context).textTheme.bodySmall),
                  ],
                ],
              );
            },
          ),
      ],
    );
  }

  String _placeName(List<Membership> places) =>
      places.where((p) => p.workspaceId == _workspaceId).firstOrNull?.workspaceName ?? 'your gym';
}

/// Client's upcoming and past sessions, with actions in the details sheet.
class MyAppointmentsScreen extends ConsumerStatefulWidget {
  const MyAppointmentsScreen({super.key});

  @override
  ConsumerState<MyAppointmentsScreen> createState() => _MyAppointmentsScreenState();
}

class _MyAppointmentsScreenState extends ConsumerState<MyAppointmentsScreen> {
  late Future<List<AppointmentInfo>> _future = _load();
  late final Future<List<CoachingInfo>> _trainers = ref.read(platformApiProvider).myCoaching();

  Future<List<AppointmentInfo>> _load() => ref.read(platformApiProvider).myAppointments(upcoming: false);

  void _reload() => setState(() {
        _future = _load();
      });

  Future<void> _book() async {
    final booked = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const BookingScreen()));
    if (booked == true) _reload();
  }

  @override
  Widget build(BuildContext context) => PlatformPage(
        title: 'My appointments',
        showBack: true,
        actions: [IconButton(tooltip: 'Refresh', onPressed: _reload, icon: const Icon(Icons.refresh))],
        children: [
          FutureBuilder<List<CoachingInfo>>(
            future: _trainers,
            builder: (context, snapshot) {
              final trainers = (snapshot.data ?? const <CoachingInfo>[]).where((t) => t.trainerName != null);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final t in trainers)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: FcCard(
                        child: Row(
                          children: [
                            InitialsAvatar(t.trainerName!, size: 40),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Your trainer', style: Theme.of(context).textTheme.bodySmall),
                                  Text(t.trainerName!, style: Theme.of(context).textTheme.titleMedium),
                                  if (t.trainerEmail != null) SelectableText(t.trainerEmail!),
                                  Text(t.workspaceName, style: Theme.of(context).textTheme.bodySmall),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          FcPrimaryButton(label: 'Book a session', icon: Icons.add, onPressed: _book),
          const SizedBox(height: 20),
          FutureBuilder<List<AppointmentInfo>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const PageSkeleton(rows: 3);
              }
              if (snapshot.hasError) {
                return PlatformMessage(error: true, 
                  icon: Icons.cloud_off_outlined,
                  title: 'Could not load your sessions',
                  body: '${snapshot.error}',
                  actionLabel: 'Try again',
                  onAction: _reload,
                );
              }
              final now = DateTime.now();
              final all = snapshot.data!.where((a) => a.status != 'rescheduled').toList();
              final upcoming = all.where((a) => a.isActive && a.localEnd.isAfter(now)).toList()
                ..sort((a, b) => a.localStart.compareTo(b.localStart));
              final past = all.where((a) => !upcoming.contains(a)).toList()
                ..sort((a, b) => b.localStart.compareTo(a.localStart));
              Future<void> open(AppointmentInfo a) async {
                if (await showAppointmentSheet(context, a)) _reload();
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const FcHeading('Upcoming'),
                  if (upcoming.isEmpty)
                    const Text('No upcoming sessions.', style: TextStyle(color: FitCoachColors.textMuted)),
                  if (upcoming.isNotEmpty)
                    AppointmentGroup(tiles: [
                      for (final a in upcoming)
                        AppointmentTile(
                            appointment: a, showClient: false, showTrainer: true, showDate: true, grouped: true, onTap: () => open(a)),
                    ]),
                  if (past.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const FcHeading('History'),
                    AppointmentGroup(tiles: [
                      for (final a in past.take(30))
                        AppointmentTile(
                            appointment: a, showClient: false, showTrainer: true, showDate: true, grouped: true, onTap: () => open(a)),
                    ]),
                  ],
                ],
              );
            },
          ),
        ],
      );
}

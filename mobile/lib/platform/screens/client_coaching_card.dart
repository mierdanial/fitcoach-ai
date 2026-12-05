import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';
import '../platform_controller.dart';
import '../platform_models.dart';
import '../scheduling_models.dart';
import 'client_booking_screens.dart';
import '../training_models.dart';
import 'my_coaching_screen.dart';
import 'training_screens.dart';
import 'onboarding_screens.dart';
import 'platform_ui.dart';
import 'progress_screens.dart';

class _CoachingSummary {
  final List<CoachingInfo> trainers;
  final List<ConnectionRequestInfo> pending;
  final AppointmentInfo? nextSession;
  final ConsistencyInfo? training;
  const _CoachingSummary(this.trainers, this.pending, this.nextSession, this.training);
}

/// Coaching section on the client's Home screen: their trainer, pending
/// requests and invitations. Hidden quietly if the server is unreachable so
/// the existing personal dashboard always works.
class ClientCoachingCard extends ConsumerStatefulWidget {
  final int pendingInvitations;

  const ClientCoachingCard({super.key, required this.pendingInvitations});

  @override
  ConsumerState<ClientCoachingCard> createState() => _ClientCoachingCardState();
}

class _ClientCoachingCardState extends ConsumerState<ClientCoachingCard> {
  late Future<_CoachingSummary> _future = _load();

  Future<_CoachingSummary> _load() async {
    final api = ref.read(platformApiProvider);
    final results = await Future.wait<Object>([
      api.myCoaching(),
      api.myConnectionRequests(),
      // Sessions are a bonus here: never hide the trainer if they fail to load.
      api.myAppointments().catchError((Object _) => <AppointmentInfo>[]),
      api.myTraining().then<Object>((t) => t.$1).catchError((Object _) => const ConsistencyInfo(0, 0, [], 0)),
    ]);
    final upcoming = results[2] as List<AppointmentInfo>;
    return _CoachingSummary(
      results[0] as List<CoachingInfo>,
      (results[1] as List<ConnectionRequestInfo>).where((r) => r.status == 'pending').toList(),
      upcoming.isEmpty ? null : upcoming.first,
      results[3] as ConsistencyInfo,
    );
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    if (!mounted) return;
    setState(() {
      _future = _load();
    });
    await runGuarded(context, () => ref.read(platformProvider.notifier).refresh());
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_CoachingSummary>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done || snapshot.hasError) {
            return const SizedBox.shrink();
          }
          final data = snapshot.data!;
          final trainer = data.trainers.where((t) => t.trainerName != null).firstOrNull;
          final String title;
          final String body;
          if (trainer != null) {
            title = 'Coached by ${trainer.trainerName}';
            body = data.trainers.length > 1
                ? '${trainer.workspaceName} and ${data.trainers.length - 1} more'
                : '${trainer.workspaceName} · since ${relativeDay(trainer.since)}';
          } else if (data.trainers.isNotEmpty) {
            title = 'Joined ${data.trainers.first.workspaceName}';
            body = 'Your gym will assign you a trainer soon.';
          } else if (data.pending.isNotEmpty) {
            title = 'Request sent to ${data.pending.first.trainerName}';
            body = 'Waiting for your trainer to approve.';
          } else {
            title = 'Train with a coach';
            body = 'Have a trainer code? Connect with your personal trainer.';
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: FcCard(
              onTap: () => _open(const MyCoachingScreen()),
              child: Column(
                children: [
                  Row(
                    children: [
                      const FcIconTile(Icons.sports_gymnastics, color: FitCoachColors.teal),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: Theme.of(context).textTheme.titleSmall),
                            const SizedBox(height: 2),
                            Text(body, style: Theme.of(context).textTheme.bodySmall),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right, color: FitCoachColors.textMuted),
                    ],
                  ),
                  if (trainer != null) ...[
                    const Divider(height: 24),
                    Row(
                      children: [
                        const Icon(Icons.event_available_outlined, color: FitCoachColors.teal, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(data.nextSession == null
                              ? 'No upcoming sessions'
                              : 'Next: ${shortDate(data.nextSession!.localStart)} at '
                                  '${hhmm(data.nextSession!.localStart)}'
                                  '${data.nextSession!.status == 'pending' ? ' (waiting for confirmation)' : ''}'),
                        ),
                        TextButton(
                          onPressed: () => _open(data.nextSession == null
                              ? const BookingScreen()
                              : const MyAppointmentsScreen()),
                          child: Text(data.nextSession == null ? 'Book' : 'View'),
                        ),
                      ],
                    ),
                  ],
                  if (data.training != null && data.training!.totalCompleted > 0) ...[
                    const Divider(height: 24),
                    Row(
                      children: [
                        const Icon(Icons.fitness_center, color: FitCoachColors.teal, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('My training: ${data.training!.thisMonth} session'
                              '${data.training!.thisMonth == 1 ? '' : 's'} this month'
                              '${data.training!.weekStreak > 1 ? ' · ${data.training!.weekStreak}-week streak' : ''}'),
                        ),
                        TextButton(onPressed: () => _open(const MyTrainingScreen()), child: const Text('View')),
                      ],
                    ),
                  ],
                  if (trainer != null) ...[
                    const Divider(height: 24),
                    Row(
                      children: [
                        const Icon(Icons.insights_outlined, color: FitCoachColors.teal, size: 20),
                        const SizedBox(width: 10),
                        const Expanded(child: Text('My progress: measurements, goals and photos')),
                        TextButton(onPressed: () => _open(const MyProgressScreen()), child: const Text('Open')),
                      ],
                    ),
                  ],
                  if (widget.pendingInvitations > 0) ...[
                    const Divider(height: 24),
                    InkWell(
                      onTap: () => _open(const InvitationsScreen()),
                      child: Row(
                        children: [
                          const Icon(Icons.mail_outline, color: FitCoachColors.warning, size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                                'You have ${widget.pendingInvitations} invitation'
                                '${widget.pendingInvitations == 1 ? '' : 's'}'),
                          ),
                          const Text('View', style: TextStyle(color: FitCoachColors.accent)),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      );
}

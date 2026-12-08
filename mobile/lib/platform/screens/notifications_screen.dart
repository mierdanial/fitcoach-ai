import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../platform_controller.dart';
import '../scheduling_models.dart';
import 'appointment_widgets.dart';
import 'platform_ui.dart';
import '../../ui/components.dart';

/// App-bar bell with an unread badge. Checks for new notifications every
/// minute while it is on screen, and whenever the inbox closes.
class NotificationBell extends ConsumerStatefulWidget {
  final Duration interval;
  const NotificationBell({super.key, this.interval = const Duration(minutes: 1)});

  @override
  ConsumerState<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends ConsumerState<NotificationBell> {
  int _unread = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _check();
    _timer = Timer.periodic(widget.interval, (_) => _check());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    try {
      final count = await ref.read(platformApiProvider).unreadNotifications();
      if (mounted && count != _unread) setState(() => _unread = count);
    } catch (_) {
      // Offline or signed out: keep the last count; the next tick retries.
    }
  }

  Future<void> _open() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NotificationsScreen()));
    _check();
  }

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: _unread == 0 ? 'Notifications' : 'Notifications ($_unread unread)',
        onPressed: _open,
        icon: Badge(
          isLabelVisible: _unread > 0,
          label: Text(_unread > 99 ? '99+' : '$_unread'),
          child: const Icon(Icons.notifications_outlined),
        ),
      );
}

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  late Future<List<NotificationInfo>> _future = _load();

  Future<List<NotificationInfo>> _load() => ref.read(platformApiProvider).notifications();

  void _reload() => setState(() {
        _future = _load();
      });

  Future<void> _readAll() async {
    final ok = await runGuarded(context, () => ref.read(platformApiProvider).markAllNotificationsRead());
    if (ok && mounted) _reload();
  }

  Future<void> _open(NotificationInfo n) async {
    final api = ref.read(platformApiProvider);
    if (!n.read) {
      try {
        await api.markNotificationRead(n.id);
      } catch (_) {
        // Opening still works; it will show as unread until next time.
      }
    }
    if (n.appointmentId != null && n.workspaceId != null && mounted) {
      AppointmentInfo? appointment;
      final ok = await runGuarded(context, () async => appointment = await api.appointment(n.workspaceId!, n.appointmentId!));
      if (ok && appointment != null && mounted) await showAppointmentSheet(context, appointment!);
    }
    if (mounted) _reload();
  }

  IconData _icon(String kind) => switch (kind) {
        'booking_requested' || 'time_changed' => Icons.event_note_outlined,
        'booking_confirmed' || 'booking_booked' => Icons.event_available_outlined,
        'booking_declined' || 'change_declined' => Icons.event_busy_outlined,
        'booking_cancelled' || 'booking_withdrawn' || 'cancel_requested' => Icons.event_busy_outlined,
        'booking_rescheduled' || 'reschedule_requested' => Icons.update,
        _ => Icons.notifications_outlined,
      };

  String _ago(DateTime at) {
    final minutes = DateTime.now().difference(at).inMinutes;
    if (minutes < 1) return 'just now';
    if (minutes < 60) return '$minutes min ago';
    if (minutes < 24 * 60) return '${minutes ~/ 60} h ago';
    return shortDate(at);
  }

  Color _tone(String kind) => switch (kind) {
        'booking_confirmed' || 'booking_booked' => FitCoachColors.success,
        'booking_declined' || 'change_declined' || 'booking_cancelled' || 'booking_withdrawn' || 'cancel_requested' =>
          FitCoachColors.danger,
        'booking_rescheduled' || 'reschedule_requested' || 'time_changed' => FitCoachColors.warning,
        _ => FitCoachColors.primary,
      };

  Widget _tile(BuildContext context, NotificationInfo n) => InkWell(
        onTap: () => _open(n),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: n.read ? FitCoachColors.surfaceMuted : FitCoachColors.tintOf(_tone(n.kind)),
                  shape: BoxShape.circle,
                ),
                child: Icon(_icon(n.kind),
                    size: 17, color: n.read ? FitCoachColors.textMuted : FitCoachColors.textOn(_tone(n.kind))),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(n.title,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: n.read ? FontWeight.w500 : FontWeight.w700,
                            )),
                    const SizedBox(height: 2),
                    Text(n.body, style: Theme.of(context).textTheme.bodyMedium),
                    const SizedBox(height: 4),
                    Text(_ago(n.createdAt), style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
              if (!n.read)
                Container(
                  key: Key('unread-${n.id}'),
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(top: 6, left: 8),
                  decoration: const BoxDecoration(color: FitCoachColors.primary, shape: BoxShape.circle),
                ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PlatformPage(
        title: 'Notifications',
        showBack: true,
        actions: [TextButton(onPressed: _readAll, child: const Text('Mark all read'))],
        children: [
          FutureBuilder<List<NotificationInfo>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const PageSkeleton(rows: 3);
              }
              if (snapshot.hasError) {
                return PlatformMessage(error: true, 
                  icon: Icons.cloud_off_outlined,
                  title: 'Could not load notifications',
                  body: '${snapshot.error}',
                  actionLabel: 'Try again',
                  onAction: _reload,
                );
              }
              final items = snapshot.data!;
              if (items.isEmpty) {
                return const PlatformMessage(
                  icon: Icons.notifications_none,
                  title: 'Nothing new',
                  body: 'Booking requests and changes to your sessions will appear here.',
                );
              }
              final today = DateUtils.dateOnly(DateTime.now());
              final recent = [for (final n in items) if (!n.createdAt.toLocal().isBefore(today)) n];
              final earlier = [for (final n in items) if (n.createdAt.toLocal().isBefore(today)) n];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (label, group) in [('Today', recent), ('Earlier', earlier)])
                    if (group.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6, top: 4),
                        child: Text(label, style: Theme.of(context).textTheme.labelMedium),
                      ),
                      FcCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final (i, n) in group.indexed) ...[
                              if (i > 0) const Divider(),
                              _tile(context, n),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                ],
              );
            },
          ),
        ],
      );
}

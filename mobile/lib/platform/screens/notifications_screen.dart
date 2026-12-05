import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../platform_controller.dart';
import '../scheduling_models.dart';
import 'appointment_widgets.dart';
import 'platform_ui.dart';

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
                return const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
              }
              if (snapshot.hasError) {
                return PlatformMessage(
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
              return Column(
                children: [
                  for (final n in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: FcCard(
                        onTap: () => _open(n),
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(_icon(n.kind), color: n.read ? FitCoachColors.textMuted : FitCoachColors.accent),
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
                                  Text(n.body),
                                  const SizedBox(height: 4),
                                  Text(_ago(n.createdAt), style: Theme.of(context).textTheme.bodySmall),
                                ],
                              ),
                            ),
                            if (!n.read)
                              Container(
                                key: Key('unread-${n.id}'),
                                width: 9,
                                height: 9,
                                margin: const EdgeInsets.only(top: 6),
                                decoration: const BoxDecoration(color: FitCoachColors.accent, shape: BoxShape.circle),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      );
}

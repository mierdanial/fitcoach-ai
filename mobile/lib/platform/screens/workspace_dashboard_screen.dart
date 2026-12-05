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
import 'progress_screens.dart';
import 'workspace_settings_screen.dart';

/// Overview for gym owners/managers (business view) and trainers (own book).
/// [onOpenTab] switches the shell to another tab, e.g. "Clients".
class WorkspaceDashboardScreen extends ConsumerStatefulWidget {
  final String workspaceId;
  final ValueChanged<String> onOpenTab;

  const WorkspaceDashboardScreen({
    super.key,
    required this.workspaceId,
    required this.onOpenTab,
  });

  @override
  ConsumerState<WorkspaceDashboardScreen> createState() => _WorkspaceDashboardScreenState();
}

class _WorkspaceDashboardScreenState extends ConsumerState<WorkspaceDashboardScreen> {
  late Future<DashboardInfo> _future = _load();
  List<AppointmentInfo> _today = const [];

  Future<DashboardInfo> _load() async {
    final api = ref.read(platformApiProvider);
    final now = DateTime.now();
    final start = dateOnly(now);
    // Today's sessions are a bonus: the dashboard still loads without them.
    final today = api
        .appointments(widget.workspaceId,
            from: start.subtract(const Duration(days: 1)), to: start.add(const Duration(days: 2)))
        .catchError((Object _) => <AppointmentInfo>[]);
    final dashboard = await api.dashboard(widget.workspaceId);
    _today = (await today)
        .where((a) => dateOnly(a.localStart) == start && a.status != 'rescheduled' && a.status != 'rejected')
        .toList()
      ..sort((a, b) => a.localStart.compareTo(b.localStart));
    return dashboard;
  }

  Widget _todayCard(bool showTrainer) => FcCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FcHeading('Today',
                subtitle: longDate(DateTime.now()), actionLabel: 'Schedule', onAction: () => widget.onOpenTab('Schedule')),
            if (_today.isEmpty) const Text('No sessions today.'),
            for (final a in _today)
              AppointmentTile(
                appointment: a,
                showTrainer: showTrainer,
                onTap: () async {
                  if (await showAppointmentSheet(context, a)) _reload();
                },
              ),
          ],
        ),
      );

  void _reload() => setState(() {
        _future = _load();
      });

  @override
  Widget build(BuildContext context) {
    final name = ref.watch(platformProvider).value?.user.displayName.split(' ').first ?? '';
    return FutureBuilder<DashboardInfo>(
      future: _future,
      builder: (context, snapshot) {
        final children = <Widget>[
          Text(name.isEmpty ? 'Welcome back' : 'Hey $name',
              style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 4),
        ];
        if (snapshot.connectionState != ConnectionState.done) {
          children.add(const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          ));
        } else if (snapshot.hasError) {
          children.add(const SizedBox(height: 16));
          children.add(PlatformMessage(
            icon: Icons.cloud_off_outlined,
            title: 'Could not load your dashboard',
            body: snapshot.error.toString(),
            actionLabel: 'Try again',
            onAction: _reload,
          ));
        } else {
          final d = snapshot.data!;
          children.addAll(d.isBusiness ? _business(d) : _trainer(d));
        }
        return RefreshIndicator(
          onRefresh: () async {
            _reload();
            await _future.then((_) {}, onError: (_) {});
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: children,
          ),
        );
      },
    );
  }

  // ------------------------------------------------------ gym business

  List<Widget> _business(DashboardInfo d) => [
        Text('Here is ${d.workspaceName} today.',
            style: const TextStyle(color: FitCoachColors.textSecondary)),
        const SizedBox(height: 20),
        if (d.pendingRequests > 0 || d.unassignedClients > 0 || d.pendingBookings > 0 || d.conflicts > 0) ...[
          _AttentionCard(items: [
            if (d.conflicts > 0)
              _Attention('${d.conflicts} booking${_s(d.conflicts)} clash with changed hours or days off',
                  'Fix', () => widget.onOpenTab('Schedule')),
            if (d.pendingBookings > 0)
              _Attention('${d.pendingBookings} booking${_s(d.pendingBookings)} to answer',
                  'Open', () => widget.onOpenTab('Schedule')),
            if (d.unassignedClients > 0)
              _Attention('${d.unassignedClients} client${_s(d.unassignedClients)} without a trainer',
                  'Assign', () => widget.onOpenTab('Clients')),
            if (d.pendingRequests > 0)
              _Attention('${d.pendingRequests} request${_s(d.pendingRequests)} waiting for approval',
                  'Review', () => widget.onOpenTab('Clients')),
          ]),
          const SizedBox(height: 16),
        ],
        _MetricGrid(metrics: [
          _Metric('Clients', d.clients, Icons.people_alt_outlined,
              caption: '+${d.newClients30d} in 30 days'),
          _Metric('Trainers', d.trainers, Icons.sports_gymnastics,
              caption: '${d.managers} manager${_s(d.managers)}'),
          _Metric('Sessions', d.upcomingSessions7d, Icons.event_available_outlined,
              caption: 'next 7 days'),
          _Metric('Bookings', d.pendingBookings, Icons.pending_actions, caption: 'to answer'),
          _Metric('Requests', d.pendingRequests, Icons.how_to_reg_outlined, caption: 'to join'),
          _Metric('Invitations', d.pendingInvitations, Icons.mail_outline, caption: 'pending'),
        ]),
        const SizedBox(height: 20),
        _todayCard(true),
        const SizedBox(height: 20),
        FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FcHeading('Trainer load',
                  subtitle: 'Active clients per trainer',
                  actionLabel: 'Team',
                  onAction: () => widget.onOpenTab('Team')),
              if (d.trainerLoad.isEmpty)
                const Text('No trainers yet. Invite your first trainer from the Team tab.')
              else
                for (final t in d.trainerLoad) _LoadBar(load: t, max: _maxLoad(d)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FcHeading('Recent activity'),
              if (d.activity.isEmpty)
                const Text('Nothing yet.')
              else
                for (final a in d.activity)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Icon(Icons.circle, size: 8, color: FitCoachColors.accent),
                        ),
                        const SizedBox(width: 10),
                        Expanded(child: Text(a.text)),
                        const SizedBox(width: 8),
                        Text(relativeDay(a.at), style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        FcCard(
          key: const Key('open-progress-analytics'),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => GymProgressAnalyticsScreen(workspaceId: widget.workspaceId),
          )),
          child: const Row(
            children: [
              FcIconTile(Icons.insights_outlined, color: FitCoachColors.teal),
              SizedBox(width: 14),
              Expanded(child: Text('Client progression: training activity and goals across the gym')),
              Icon(Icons.chevron_right, color: FitCoachColors.textMuted),
            ],
          ),
        ),
      ];

  int _maxLoad(DashboardInfo d) =>
      d.trainerLoad.fold(1, (max, t) => t.clients > max ? t.clients : max);

  // ---------------------------------------------------------- trainer

  List<Widget> _trainer(DashboardInfo d) => [
        Text(
          d.workspaceType == 'gym'
              ? 'Trainer at ${d.workspaceName}'
              : d.workspaceName,
          style: const TextStyle(color: FitCoachColors.textSecondary),
        ),
        const SizedBox(height: 20),
        if (d.pendingRequests > 0 || d.pendingBookings > 0 || d.conflicts > 0 ||
            d.sessionsToRecord > 0 || d.draftSessions > 0) ...[
          _AttentionCard(items: [
            if (d.sessionsToRecord > 0)
              _Attention('${d.sessionsToRecord} past session${_s(d.sessionsToRecord)} to record',
                  'Record', () => widget.onOpenTab('Training')),
            if (d.draftSessions > 0)
              _Attention('${d.draftSessions} draft session${_s(d.draftSessions)} to finish',
                  'Open', () => widget.onOpenTab('Training')),
            if (d.conflicts > 0)
              _Attention('${d.conflicts} booking${_s(d.conflicts)} clash with your changed hours or days off',
                  'Fix', () => widget.onOpenTab('Schedule')),
            if (d.pendingBookings > 0)
              _Attention('${d.pendingBookings} booking${_s(d.pendingBookings)} to answer',
                  'Open', () => widget.onOpenTab('Schedule')),
            if (d.pendingRequests > 0)
              _Attention('${d.pendingRequests} client request${_s(d.pendingRequests)} to review',
                  'Review', () => widget.onOpenTab('Clients')),
          ]),
          const SizedBox(height: 16),
        ],
        _MetricGrid(metrics: [
          _Metric('My clients', d.clients, Icons.people_alt_outlined),
          _Metric('New', d.newClients30d, Icons.trending_up, caption: 'last 30 days'),
          _Metric('Sessions', d.upcomingSessions7d, Icons.event_available_outlined,
              caption: 'next 7 days'),
          _Metric('Bookings', d.pendingBookings, Icons.pending_actions, caption: 'to answer'),
        ]),
        const SizedBox(height: 20),
        _todayCard(false),
        const SizedBox(height: 20),
        FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FcHeading('Latest clients',
                  actionLabel: 'All clients', onAction: () => widget.onOpenTab('Clients')),
              if (d.recentClients.isEmpty)
                const Text('No clients yet. Share your code or invite clients by email.')
              else
                for (final c in d.recentClients)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: FitCoachColors.primaryContainer,
                      child: Text(c.name.isEmpty ? '?' : c.name[0].toUpperCase()),
                    ),
                    title: Text(c.name),
                    subtitle: Text('Joined ${relativeDay(c.since)}'),
                  ),
            ],
          ),
        ),
        if (d.trainerCode != null) ...[
          const SizedBox(height: 16),
          TrainerCodeCard(code: d.trainerCode!),
        ],
      ];

  static String _s(int n) => n == 1 ? '' : 's';
}

class _Metric {
  final String label;
  final int value;
  final IconData icon;
  final String? caption;
  const _Metric(this.label, this.value, this.icon, {this.caption});
}

class _MetricGrid extends StatelessWidget {
  final List<_Metric> metrics;
  const _MetricGrid({required this.metrics});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 640 ? 4 : 2;
          final width = (constraints.maxWidth - 12 * (columns - 1)) / columns;
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final m in metrics)
                SizedBox(
                  width: width,
                  child: FcCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(m.icon, color: FitCoachColors.accent, size: 22),
                        const SizedBox(height: 10),
                        Text('${m.value}',
                            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                                fontFeatures: const [FontFeature.tabularFigures()])),
                        Text(m.label, style: Theme.of(context).textTheme.titleSmall),
                        if (m.caption != null)
                          Text(m.caption!, style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      );
}

class _Attention {
  final String text;
  final String action;
  final VoidCallback onTap;
  const _Attention(this.text, this.action, this.onTap);
}

class _AttentionCard extends StatelessWidget {
  final List<_Attention> items;
  const _AttentionCard({required this.items});

  @override
  Widget build(BuildContext context) => FcCard(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Column(
          children: [
            for (final item in items)
              Row(
                children: [
                  const Icon(Icons.error_outline, color: FitCoachColors.warning, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(item.text)),
                  TextButton(onPressed: item.onTap, child: Text(item.action)),
                ],
              ),
          ],
        ),
      );
}

class _LoadBar extends StatelessWidget {
  final TrainerLoad load;
  final int max;
  const _LoadBar({required this.load, required this.max});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(load.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                if (load.pendingRequests > 0) ...[
                  StatusPill('${load.pendingRequests} pending', color: FitCoachColors.warning),
                  const SizedBox(width: 8),
                ],
                Text('${load.clients}',
                    style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: load.clients / max,
                minHeight: 8,
                backgroundColor: FitCoachColors.input,
                color: FitCoachColors.teal,
              ),
            ),
          ],
        ),
      );
}

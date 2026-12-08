import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../ui/components.dart';
import '../../ui/tutorial.dart';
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

  Widget _todayCard(bool showTrainer) => SectionCard(
        title: 'Today',
        subtitle: longDate(DateTime.now()),
        actionLabel: 'Open schedule',
        onAction: () => widget.onOpenTab('Schedule'),
        child: _today.isEmpty
            ? const InlineEmpty(icon: Icons.event_available_outlined, message: 'No sessions today.')
            : Column(
                children: [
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
    final pad = FcSpace.page(MediaQuery.sizeOf(context).width);
    return FutureBuilder<DashboardInfo>(
      future: _future,
      builder: (context, snapshot) {
        final done = snapshot.connectionState == ConnectionState.done;
        final d = done && !snapshot.hasError ? snapshot.data : null;
        final children = <Widget>[
          PageHeader(
            title: name.isEmpty ? 'Welcome back' : '${greeting()}, $name',
            description: d == null
                ? null
                : d.isBusiness
                    ? 'Here is ${d.workspaceName} today.'
                    : d.workspaceType == 'gym'
                        ? 'Trainer at ${d.workspaceName}'
                        : d.workspaceName,
          ),
        ];
        if (!done) {
          children.add(const PageSkeleton(stats: 4, rows: 4));
        } else if (snapshot.hasError) {
          children.add(PlatformMessage(error: true, 
            icon: Icons.cloud_off_outlined,
            title: 'Could not load your dashboard',
            body: snapshot.error.toString(),
            actionLabel: 'Try again',
            onAction: _reload,
          ));
        } else {
          children.addAll(d!.isBusiness ? _business(d) : _trainer(d));
        }
        return RefreshIndicator(
          onRefresh: () async {
            _reload();
            await _future.then((_) {}, onError: (_) {});
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(pad, FcSpace.xl, pad, FcSpace.xxl),
            children: children,
          ),
        );
      },
    );
  }

  // ------------------------------------------------------ gym business

  List<Widget> _business(DashboardInfo d) => [
        if (d.pendingRequests > 0 || d.unassignedClients > 0 || d.pendingBookings > 0 || d.conflicts > 0) ...[
          _AttentionCard(items: [
            if (d.conflicts > 0)
              _Attention('${d.conflicts} booking${_s(d.conflicts)} clash with changed hours or days off',
                  'Fix', () => widget.onOpenTab('Schedule'), urgent: true),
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
          const SizedBox(height: FcSpace.lg),
        ],
        StatGrid(children: [
          StatCard(
            label: 'Clients',
            value: '${d.clients}',
            icon: Icons.people_alt_outlined,
            caption: '+${d.newClients30d} in 30 days',
            captionColor: d.newClients30d > 0 ? FitCoachColors.success : null,
            onTap: () => widget.onOpenTab('Clients'),
          ),
          StatCard(
            label: 'Trainers',
            value: '${d.trainers}',
            icon: Icons.sports_gymnastics,
            caption: '${d.managers} manager${_s(d.managers)}',
            onTap: () => widget.onOpenTab('Team'),
          ),
          StatCard(
            label: 'Upcoming',
            value: '${d.upcomingSessions7d}',
            icon: Icons.event_available_outlined,
            caption: 'sessions in 7 days',
            onTap: () => widget.onOpenTab('Schedule'),
          ),
          StatCard(
            label: 'Bookings',
            value: '${d.pendingBookings}',
            icon: Icons.pending_actions,
            caption: 'to answer',
            captionColor: d.pendingBookings > 0 ? FitCoachColors.warning : null,
            onTap: () => widget.onOpenTab('Schedule'),
          ),
          StatCard(
            label: 'Join requests',
            value: '${d.pendingRequests}',
            icon: Icons.how_to_reg_outlined,
            caption: 'to review',
            captionColor: d.pendingRequests > 0 ? FitCoachColors.warning : null,
            onTap: () => widget.onOpenTab('Clients'),
          ),
          StatCard(
            label: 'Invitations',
            value: '${d.pendingInvitations}',
            icon: Icons.mail_outline,
            caption: 'pending',
            onTap: () => widget.onOpenTab('Team'),
          ),
        ]),
        const SizedBox(height: FcSpace.lg),
        SplitLayout(
          main: [
            _todayCard(true),
            SectionCard(
              title: 'Recent activity',
              child: d.activity.isEmpty
                  ? const InlineEmpty(icon: Icons.history, message: 'Nothing yet.')
                  : Column(
                      children: [
                        for (var i = 0; i < d.activity.length; i++)
                          _ActivityRow(item: d.activity[i], last: i == d.activity.length - 1),
                      ],
                    ),
            ),
          ],
          side: [
            SectionCard(
              title: 'Trainer load',
              subtitle: 'Active clients per trainer',
              actionLabel: 'Team',
              onAction: () => widget.onOpenTab('Team'),
              child: d.trainerLoad.isEmpty
                  ? const InlineEmpty(
                      icon: Icons.sports_gymnastics,
                      message: 'No trainers yet. Invite your first trainer from the Team page.')
                  : Column(children: [for (final t in d.trainerLoad) _LoadBar(load: t, max: _maxLoad(d))]),
            ),
            FcCard(
              key: const Key('open-progress-analytics'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => GymProgressAnalyticsScreen(workspaceId: widget.workspaceId),
              )),
              child: Row(
                children: [
                  const FcIconTile(Icons.insights_outlined, color: FitCoachColors.secondary),
                  const SizedBox(width: FcSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Client progression', style: Theme.of(context).textTheme.titleSmall),
                        Text('Training activity and goals across the gym',
                            style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: FitCoachColors.textMuted),
                ],
              ),
            ),
          ],
        ),
      ];

  int _maxLoad(DashboardInfo d) =>
      d.trainerLoad.fold(1, (max, t) => t.clients > max ? t.clients : max);

  // ---------------------------------------------------------- trainer

  List<Widget> _trainer(DashboardInfo d) => [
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
                  'Fix', () => widget.onOpenTab('Schedule'), urgent: true),
            if (d.pendingBookings > 0)
              _Attention('${d.pendingBookings} booking${_s(d.pendingBookings)} to answer',
                  'Open', () => widget.onOpenTab('Schedule')),
            if (d.pendingRequests > 0)
              _Attention('${d.pendingRequests} client request${_s(d.pendingRequests)} to review',
                  'Review', () => widget.onOpenTab('Clients')),
          ]),
          const SizedBox(height: FcSpace.lg),
        ],
        StatGrid(children: [
          StatCard(
            label: 'My clients',
            value: '${d.clients}',
            icon: Icons.people_alt_outlined,
            caption: '+${d.newClients30d} in 30 days',
            captionColor: d.newClients30d > 0 ? FitCoachColors.success : null,
            onTap: () => widget.onOpenTab('Clients'),
          ),
          StatCard(
            label: 'Upcoming',
            value: '${d.upcomingSessions7d}',
            icon: Icons.event_available_outlined,
            caption: 'sessions in 7 days',
            onTap: () => widget.onOpenTab('Schedule'),
          ),
          StatCard(
            label: 'Recorded',
            value: '${d.sessionsCompleted30d}',
            icon: Icons.task_alt,
            caption: 'sessions in 30 days',
            onTap: () => widget.onOpenTab('Training'),
          ),
          StatCard(
            label: 'Bookings',
            value: '${d.pendingBookings}',
            icon: Icons.pending_actions,
            caption: 'to answer',
            captionColor: d.pendingBookings > 0 ? FitCoachColors.warning : null,
            onTap: () => widget.onOpenTab('Schedule'),
          ),
        ]),
        const SizedBox(height: FcSpace.lg),
        SplitLayout(
          main: [_todayCard(false)],
          side: [
            SectionCard(
              title: 'Latest clients',
              actionLabel: 'All clients',
              onAction: () => widget.onOpenTab('Clients'),
              child: d.recentClients.isEmpty
                  ? const InlineEmpty(
                      icon: Icons.person_add_alt,
                      message: 'No clients yet. Share your code or invite clients by email.')
                  : Column(
                      children: [
                        for (final c in d.recentClients)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                InitialsAvatar(c.name, size: 36),
                                const SizedBox(width: FcSpace.md),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(c.name, style: Theme.of(context).textTheme.titleSmall),
                                      Text('Joined ${relativeDay(c.since)}',
                                          style: Theme.of(context).textTheme.bodySmall),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
            if (d.trainerCode != null) TutorialAnchor(id: 'trainer-code', child: TrainerCodeCard(code: d.trainerCode!)),
          ],
        ),
      ];

  static String _s(int n) => n == 1 ? '' : 's';
}

class _Attention {
  final String text;
  final String action;
  final VoidCallback onTap;
  final bool urgent;
  const _Attention(this.text, this.action, this.onTap, {this.urgent = false});
}

/// "Needs attention" list: what to do next, most urgent first.
class _AttentionCard extends StatelessWidget {
  final List<_Attention> items;
  const _AttentionCard({required this.items});

  @override
  Widget build(BuildContext context) => TutorialAnchor(
        id: 'attention',
        child: FcCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(FcSpace.lg, FcSpace.md, FcSpace.lg, FcSpace.xs),
              child: Row(children: [
                Text('Needs attention', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(width: FcSpace.sm),
                StatusBadge('${items.length}', color: FitCoachColors.warning),
              ]),
            ),
            for (var i = 0; i < items.length; i++)
              Container(
                padding: const EdgeInsets.fromLTRB(FcSpace.lg, 2, FcSpace.sm, 2),
                decoration: BoxDecoration(
                  border: i == 0 ? null : const Border(top: BorderSide(color: FitCoachColors.border)),
                ),
                child: Row(
                  children: [
                    Icon(items[i].urgent ? Icons.error_outline : Icons.radio_button_checked,
                        color: items[i].urgent ? FitCoachColors.danger : FitCoachColors.warning, size: 18),
                    const SizedBox(width: FcSpace.md),
                    Expanded(child: Text(items[i].text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: FitCoachColors.textPrimary))),
                    TextButton(onPressed: items[i].onTap, child: Text(items[i].action)),
                  ],
                ),
              ),
            const SizedBox(height: FcSpace.xs),
          ],
        ),
      ),
      );
}

class _ActivityRow extends StatelessWidget {
  final ActivityItem item;
  final bool last;
  const _ActivityRow({required this.item, required this.last});

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Column(
              children: [
                const SizedBox(height: 6),
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(color: FitCoachColors.primary, shape: BoxShape.circle),
                ),
                if (!last)
                  const Expanded(child: VerticalDivider(width: 8, thickness: 1, color: FitCoachColors.border)),
              ],
            ),
            const SizedBox(width: FcSpace.md),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: FcSpace.md),
                child: Text(item.text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: FitCoachColors.textPrimary)),
              ),
            ),
            const SizedBox(width: FcSpace.sm),
            Text(relativeDay(item.at), style: Theme.of(context).textTheme.bodySmall),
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
                Expanded(
                  child: Text(load.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: FitCoachColors.textPrimary)),
                ),
                if (load.pendingRequests > 0) ...[
                  StatusBadge('${load.pendingRequests} pending', color: FitCoachColors.warning),
                  const SizedBox(width: 8),
                ],
                Text('${load.clients}',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()])),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(FcRadius.pill),
              child: LinearProgressIndicator(
                value: load.clients / max,
                minHeight: 6,
                backgroundColor: FitCoachColors.surfaceMuted,
                color: FitCoachColors.primary,
              ),
            ),
          ],
        ),
      );
}

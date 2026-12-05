import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../screens/app_shell.dart';
import '../../widgets/fc_ui.dart';
import '../platform_controller.dart';
import '../platform_models.dart';
import 'billing_screens.dart';
import 'clients_screen.dart';
import 'client_booking_screens.dart';
import 'my_coaching_screen.dart';
import 'notifications_screen.dart';
import 'onboarding_screens.dart';
import 'platform_ui.dart';
import 'schedule_screen.dart';
import 'team_screen.dart';
import 'training_screens.dart';
import 'progress_screens.dart';
import 'workspace_dashboard_screen.dart';
import 'workspace_settings_screen.dart';

class _Tab {
  final String label;
  final IconData icon;
  final WidgetBuilder build;
  const _Tab(this.label, this.icon, this.build);
}

/// Home for trainers, gym owners and managers. Tabs depend on the role:
/// gym admins manage the team; trainers manage their own clients.
class BusinessShell extends ConsumerStatefulWidget {
  final String workspaceId;
  final HomeKind kind;

  const BusinessShell(
      {super.key, required this.workspaceId, required this.kind});

  @override
  ConsumerState<BusinessShell> createState() => _BusinessShellState();
}

class _BusinessShellState extends ConsumerState<BusinessShell> {
  int _index = 0;

  List<_Tab> _tabs(MeData me) {
    final roles = me.rolesIn(widget.workspaceId).map((m) => m.role).toSet();
    final isGymAdmin = widget.kind == HomeKind.gymAdmin;
    final trainerCode = me
        .rolesIn(widget.workspaceId)
        .where((m) => m.role == 'trainer')
        .firstOrNull
        ?.trainerCode;
    return [
      _Tab(
          'Dashboard',
          Icons.space_dashboard_outlined,
          (_) => WorkspaceDashboardScreen(
                workspaceId: widget.workspaceId,
                onOpenTab: (label) => _openTab(me, label),
              )),
      _Tab(
          'Schedule',
          Icons.calendar_month_outlined,
          (_) => ScheduleScreen(
                workspaceId: widget.workspaceId,
                isAdmin: isGymAdmin,
                ownTrainerMemberId: me
                    .rolesIn(widget.workspaceId)
                    .where((m) => m.role == 'trainer')
                    .firstOrNull
                    ?.memberId,
              )),
      _Tab(
          'Training',
          Icons.fitness_center,
          (_) => TrainingScreen(
                workspaceId: widget.workspaceId,
                isAdmin: isGymAdmin,
                isTrainer: roles.contains('trainer'),
              )),
      _Tab(
          'Clients',
          Icons.people_alt_outlined,
          (_) => ClientsScreen(
                workspaceId: widget.workspaceId,
                canAssign: isGymAdmin,
                isGym:
                    me.rolesIn(widget.workspaceId).firstOrNull?.isGym ?? false,
                trainerCode: trainerCode,
              )),
      if (isGymAdmin)
        _Tab(
            'Team',
            Icons.groups_outlined,
            (_) => TeamScreen(
                workspaceId: widget.workspaceId,
                isOwner: roles.contains('owner'))),
      _Tab('Workspace', Icons.tune,
          (_) => WorkspaceSettingsScreen(workspaceId: widget.workspaceId)),
    ];
  }

  void _openTab(MeData me, String label) {
    final index = _tabs(me).indexWhere((t) => t.label == label);
    if (index >= 0) setState(() => _index = index);
  }

  @override
  void didUpdateWidget(covariant BusinessShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workspaceId != widget.workspaceId ||
        oldWidget.kind != widget.kind) {
      _index = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(platformProvider).value!;
    final tabs = _tabs(me);
    final index = _index.clamp(0, tabs.length - 1);
    final workspace = me.rolesIn(widget.workspaceId).firstOrNull;
    final isOwner = me.rolesIn(widget.workspaceId).any((m) => m.role == 'owner');

    // A new workspace starts by choosing a plan (trial or payment). Read
    // errors never block the app: the server still enforces the plan.
    final entitlements = ref.watch(entitlementsProvider(widget.workspaceId)).value;
    if (isOwner && entitlements != null && !entitlements.hasPlan) {
      return PlanPickerScreen(
        key: ValueKey('plans-${widget.workspaceId}'),
        workspaceId: widget.workspaceId,
        drawer: PlatformDrawer(me: me, currentWorkspaceId: widget.workspaceId),
      );
    }

    return FcBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const FcBrandMark(size: 28),
              const SizedBox(width: 10),
              Flexible(
                child: Text(workspace?.workspaceName ?? 'FitCoach',
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
          actions: const [NotificationBell(), SizedBox(width: 8)],
        ),
        drawer: PlatformDrawer(me: me, currentWorkspaceId: widget.workspaceId),
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Column(
                children: [
                  WorkspaceBillingBanner(workspaceId: widget.workspaceId, isOwner: isOwner),
                  Expanded(
                    child: KeyedSubtree(
                      key: ValueKey('${widget.workspaceId}-${tabs[index].label}'),
                      child: tabs[index].build(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: tabs.length < 2
            ? null
            : NavigationBar(
                // Six tabs for gym admins: show only the selected label so none are cut off.
                labelBehavior: tabs.length > 5
                    ? NavigationDestinationLabelBehavior.onlyShowSelected
                    : NavigationDestinationLabelBehavior.alwaysShow,
                selectedIndex: index,
                onDestinationSelected: (i) => setState(() => _index = i),
                destinations: [
                  for (final tab in tabs)
                    NavigationDestination(
                        icon: Icon(tab.icon), label: tab.label),
                ],
              ),
      ),
    );
  }
}

/// Drawer shared by business and client homes: switch workspace, see
/// invitations, open personal training, sign out.
class PlatformDrawer extends ConsumerWidget {
  final MeData me;
  final String? currentWorkspaceId;
  final bool includePersonalTraining;

  const PlatformDrawer({
    super.key,
    required this.me,
    required this.currentWorkspaceId,
    this.includePersonalTraining = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) => NavigationDrawer(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const FcBrandMark(size: 52),
                const SizedBox(height: 16),
                Text(me.user.displayName,
                    style: Theme.of(context).textTheme.titleLarge),
                Text(me.user.email,
                    style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          ...platformDrawerItems(context, ref, me, currentWorkspaceId,
              includePersonalTraining: includePersonalTraining),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sign out'),
            onTap: () {
              Navigator.pop(context);
              confirmSignOut(context);
            },
          ),
        ],
      );
}

/// Drawer entries reused inside the existing client [AppShell].
List<Widget> platformDrawerItems(
  BuildContext context,
  WidgetRef ref,
  MeData me,
  String? currentWorkspaceId, {
  bool includePersonalTraining = false,
}) =>
    [
      if (me.workspaces.length > 1 ||
          (me.workspaces.isNotEmpty && currentWorkspaceId == null)) ...[
        const Padding(
          padding: EdgeInsets.fromLTRB(28, 8, 16, 8),
          child: Text('Workspaces',
              style: TextStyle(color: FitCoachColors.textMuted)),
        ),
        for (final w in me.workspaces)
          ListTile(
            leading: Icon(w.isGym
                ? Icons.store_mall_directory_outlined
                : Icons.person_pin_outlined),
            title: Text(w.workspaceName,
                maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(me
                .rolesIn(w.workspaceId)
                .map((m) => roleLabel(m.role))
                .join(', ')),
            selected: w.workspaceId == currentWorkspaceId,
            onTap: () {
              Navigator.pop(context);
              ref
                  .read(selectedWorkspaceProvider.notifier)
                  .select(w.workspaceId);
            },
          ),
      ],
      if (currentWorkspaceId != null &&
          me.rolesIn(currentWorkspaceId).any((m) =>
              m.role == 'owner' || (m.role == 'manager' && m.isGym)))
        ListTile(
          leading: const Icon(Icons.workspace_premium_outlined),
          title: const Text('Billing & subscription'),
          subtitle: const Text('Plan, payments and invoices'),
          onTap: () {
            Navigator.pop(context);
            Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => BillingScreen(workspaceId: currentWorkspaceId),
            ));
          },
        ),
      if (me.user.isPlatformAdmin)
        ListTile(
          leading: const Icon(Icons.admin_panel_settings_outlined),
          title: const Text('Platform admin'),
          subtitle: const Text('Plans, subscriptions and revenue'),
          onTap: () {
            Navigator.pop(context);
            Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const AdminBillingScreen(),
            ));
          },
        ),
      if (me.memberships.any((m) => m.role == 'client'))
        ListTile(
          leading: const Icon(Icons.fitness_center),
          title: const Text('My training'),
          subtitle: const Text('Sessions your trainer recorded'),
          onTap: () {
            Navigator.pop(context);
            Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const MyTrainingScreen(),
            ));
          },
        ),
      if (me.memberships.any((m) => m.role == 'client'))
        ListTile(
          leading: const Icon(Icons.insights_outlined),
          title: const Text('My progress'),
          subtitle: const Text('Measurements, goals and photos'),
          onTap: () {
            Navigator.pop(context);
            Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const MyProgressScreen(),
            ));
          },
        ),
      if (me.memberships.any((m) => m.role == 'client'))
        ListTile(
          leading: const Icon(Icons.event_available_outlined),
          title: const Text('My appointments'),
          subtitle: const Text('Book and manage appointments'),
          onTap: () {
            Navigator.pop(context);
            Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const MyAppointmentsScreen(),
            ));
          },
        ),
      ListTile(
        leading: const Icon(Icons.sports_gymnastics),
        title: const Text('My coaching'),
        subtitle: const Text('Your trainers and requests'),
        onTap: () {
          Navigator.pop(context);
          Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const MyCoachingScreen(),
          ));
        },
      ),
      ListTile(
        leading: Badge(
          isLabelVisible: me.pendingInvitations > 0,
          label: Text('${me.pendingInvitations}'),
          child: const Icon(Icons.mail_outline),
        ),
        title: const Text('Invitations'),
        onTap: () {
          Navigator.pop(context);
          Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const InvitationsScreen(),
          ));
        },
      ),
      if (includePersonalTraining)
        ListTile(
          leading: const Icon(Icons.fitness_center),
          title: const Text('My personal training'),
          subtitle: const Text('Your own AI coach and workouts'),
          onTap: () {
            Navigator.pop(context);
            Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (route) => AppShell(drawerExtras: [
                ListTile(
                  leading: const Icon(Icons.arrow_back),
                  title: const Text('Back to my workspace'),
                  onTap: () {
                    Navigator.pop(route); // close drawer
                    Navigator.pop(route); // leave personal training
                  },
                ),
              ]),
            ));
          },
        ),
    ];

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../screens/app_shell.dart';
import '../../ui/adaptive_shell.dart';
import '../../ui/tutorial.dart';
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
import 'role_tutorials.dart';
import 'workspace_dashboard_screen.dart';
import 'workspace_settings_screen.dart';

class _Tab {
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final String section;
  final WidgetBuilder build;
  const _Tab(this.label, this.icon, this.selectedIcon, this.section, this.build);
}

/// Home for trainers, gym owners and managers. Pages depend on the role:
/// gym admins manage the team; trainers manage their own clients; whoever
/// pays for the workspace sees billing; CoachRing staff see the platform area.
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
    final memberships = me.rolesIn(widget.workspaceId);
    final roles = memberships.map((m) => m.role).toSet();
    final isGymAdmin = widget.kind == HomeKind.gymAdmin;
    final isGym = memberships.firstOrNull?.isGym ?? false;
    final trainer = memberships.where((m) => m.role == 'trainer').firstOrNull;
    const workspace = 'Workspace';
    const business = 'Business';
    return [
      _Tab(
          'Dashboard',
          Icons.space_dashboard_outlined,
          Icons.space_dashboard,
          workspace,
          (_) => WorkspaceDashboardScreen(
                workspaceId: widget.workspaceId,
                onOpenTab: (label) => _openTab(me, label),
              )),
      _Tab(
          'Schedule',
          Icons.calendar_month_outlined,
          Icons.calendar_month,
          workspace,
          (_) => ScheduleScreen(
                workspaceId: widget.workspaceId,
                isAdmin: isGymAdmin,
                ownTrainerMemberId: trainer?.memberId,
              )),
      _Tab(
          'Clients',
          Icons.people_alt_outlined,
          Icons.people_alt,
          workspace,
          (_) => ClientsScreen(
                workspaceId: widget.workspaceId,
                canAssign: isGymAdmin,
                isGym: isGym,
                trainerCode: trainer?.trainerCode,
              )),
      _Tab(
          'Training',
          Icons.fitness_center_outlined,
          Icons.fitness_center,
          workspace,
          (_) => TrainingScreen(
                workspaceId: widget.workspaceId,
                isAdmin: isGymAdmin,
                isTrainer: roles.contains('trainer'),
              )),
      if (isGymAdmin)
        _Tab(
            'Team',
            Icons.groups_outlined,
            Icons.groups,
            workspace,
            (_) => TeamScreen(
                workspaceId: widget.workspaceId,
                isOwner: roles.contains('owner'))),
      if (roles.contains('owner') || (roles.contains('manager') && isGym))
        _Tab('Billing', Icons.workspace_premium_outlined, Icons.workspace_premium, business,
            (_) => BillingScreen(workspaceId: widget.workspaceId)),
      _Tab('Settings', Icons.settings_outlined, Icons.settings, business,
          (_) => WorkspaceSettingsScreen(workspaceId: widget.workspaceId)),
      if (me.user.isPlatformAdmin)
        _Tab('Platform admin', Icons.admin_panel_settings_outlined, Icons.admin_panel_settings, 'Platform',
            (_) => const AdminBillingScreen()),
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
    final memberships = me.rolesIn(widget.workspaceId);
    final isOwner = memberships.any((m) => m.role == 'owner');
    final tutorial = roleTutorial(
      businessTutorialRole(widget.kind, memberships.map((m) => m.role).toSet()),
      userId: me.user.id,
      workspaceName: memberships.firstOrNull?.workspaceName,
    );
    final account = platformAccount(context, ref, me, widget.workspaceId,
        includePersonalTraining: true, tutorial: tutorial);

    // A new workspace starts by choosing a plan (trial or payment). Read
    // errors never block the app: the server still enforces the plan.
    final entitlements = ref.watch(entitlementsProvider(widget.workspaceId)).value;
    if (isOwner && entitlements != null && !entitlements.hasPlan) {
      return PlanPickerScreen(
        key: ValueKey('plans-${widget.workspaceId}'),
        workspaceId: widget.workspaceId,
        accountMenu: AccountMenuButton(account: account),
      );
    }

    return TutorialLauncher(
      spec: tutorial,
      child: AdaptiveShell(
      destinations: [
        for (final tab in tabs)
          ShellDestination(label: tab.label, icon: tab.icon, selectedIcon: tab.selectedIcon, section: tab.section),
      ],
      selectedIndex: index,
      onSelect: (i) => setState(() => _index = i),
      account: account,
      actions: const [NotificationBell()],
      banner: WorkspaceBillingBanner(workspaceId: widget.workspaceId, isOwner: isOwner),
      body: KeyedSubtree(
        key: ValueKey('${widget.workspaceId}-${tabs[index].label}'),
        child: tabs[index].build(context),
      ),
      ),
    );
  }
}

/// The account menu shared by business and client homes: switch workspace,
/// invitations, coaching pages that are not in the navigation, sign out.
ShellAccount platformAccount(
  BuildContext context,
  WidgetRef ref,
  MeData me,
  String? currentWorkspaceId, {
  bool includePersonalTraining = false,
  bool clientPagesInNavigation = false,
  List<ShellMenuEntry> extra = const [],
  TutorialSpec? tutorial,
}) {
  void push(Widget Function() page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page()));
  final current = currentWorkspaceId == null ? null : me.rolesIn(currentWorkspaceId);
  final isClient = me.memberships.any((m) => m.role == 'client');
  return ShellAccount(
    name: me.user.displayName,
    email: me.user.email,
    workspaceName: current?.firstOrNull?.workspaceName,
    workspaceRole: current == null || current.isEmpty ? null : current.map((m) => roleLabel(m.role)).join(', '),
    onSignOut: () => confirmSignOut(context),
    workspaces: [
      if (me.workspaces.length > 1 || (me.workspaces.isNotEmpty && currentWorkspaceId == null))
        for (final w in me.workspaces)
          ShellMenuEntry(
            label: w.workspaceName,
            subtitle: me.rolesIn(w.workspaceId).map((m) => roleLabel(m.role)).join(', '),
            icon: w.isGym ? Icons.store_mall_directory_outlined : Icons.person_pin_outlined,
            selected: w.workspaceId == currentWorkspaceId,
            onTap: () => ref.read(selectedWorkspaceProvider.notifier).select(w.workspaceId),
          ),
    ],
    menu: [
      ...extra,
      if (isClient && !clientPagesInNavigation) ...[
        ShellMenuEntry(
          label: 'My appointments',
          subtitle: 'Book and manage appointments',
          icon: Icons.event_available_outlined,
          onTap: () => push(() => const MyAppointmentsScreen()),
        ),
        ShellMenuEntry(
          label: 'My training',
          subtitle: 'Sessions your trainer recorded',
          icon: Icons.fitness_center,
          onTap: () => push(() => const MyTrainingScreen()),
        ),
        ShellMenuEntry(
          label: 'My progress',
          subtitle: 'Measurements, goals and photos',
          icon: Icons.insights_outlined,
          onTap: () => push(() => const MyProgressScreen()),
        ),
      ],
      if (!clientPagesInNavigation)
        ShellMenuEntry(
          label: 'My coaching',
          subtitle: 'Your trainers and requests',
          icon: Icons.sports_gymnastics,
          onTap: () => push(() => const MyCoachingScreen()),
        ),
      ShellMenuEntry(
        label: 'Invitations',
        icon: Icons.mail_outline,
        badge: me.pendingInvitations,
        onTap: () => push(() => const InvitationsScreen()),
      ),
      if (includePersonalTraining)
        ShellMenuEntry(
          label: 'My personal training',
          subtitle: 'Your own AI coach and workouts',
          icon: Icons.directions_run,
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (route) => AppShell(menuExtras: [
              ShellMenuEntry(
                label: 'Back to my workspace',
                icon: Icons.arrow_back,
                emphasis: true,
                tag: current?.firstOrNull?.workspaceName,
                onTap: () => Navigator.pop(route),
              ),
            ]),
          )),
        ),
      if (tutorial != null) replayTutorialEntry(context, tutorial),
    ],
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/startup/startup_ready.dart';
import '../../screens/app_shell.dart';
import '../../screens/startup_screen.dart';
import '../../ui/adaptive_shell.dart';
import '../../ui/tutorial.dart';
import '../platform_controller.dart';
import '../platform_models.dart';
import 'business_shell.dart';
import 'client_booking_screens.dart';
import 'client_coaching_card.dart';
import 'my_coaching_screen.dart';
import 'notifications_screen.dart';
import 'onboarding_screens.dart';
import 'platform_ui.dart';
import 'progress_screens.dart';
import 'role_tutorials.dart';
import 'training_screens.dart';

/// Sends a signed-in, verified user to the right place for their role:
/// onboarding, workspace setup, a business dashboard or the client app.
class RoleGate extends StatefulWidget {
  const RoleGate({super.key});

  @override
  State<RoleGate> createState() => _RoleGateState();
}

class _RoleGateState extends State<RoleGate> {
  // The startup cover disables tickers behind it until the destination has
  // drawn, and Riverpod pauses `ref.watch` for widgets with tickers disabled.
  // Watching here would never see the account arrive, so the cover would wait
  // forever. Subscribing on the container is not tied to ticker state.
  ProviderContainer? _container;
  ProviderSubscription<AsyncValue<MeData>>? _accountSub;
  ProviderSubscription<String?>? _selectedSub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final container = ProviderScope.containerOf(context);
    if (identical(container, _container)) return;
    _close();
    _container = container;
    _accountSub = container.listen(platformProvider, (_, __) => _changed());
    _selectedSub = container.listen(selectedWorkspaceProvider, (_, __) => _changed());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _close() {
    _accountSub?.close();
    _selectedSub?.close();
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ref = _container!;
    final account = _accountSub!.read();
    final selected = _selectedSub!.read();

    return account.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      loading: () => const StartupScreen(status: 'Loading your account…'),
      error: (error, _) => StartupReady(
        child: PlatformPage(
          title: 'CoachRing',
          actions: [
            IconButton(
              tooltip: 'Sign out',
              onPressed: () => confirmSignOut(context),
              icon: const Icon(Icons.logout),
            ),
          ],
          children: [
            PlatformMessage(error: true, 
              icon: Icons.cloud_off_outlined,
              title: 'We couldn\'t load your account',
              body: '$error',
              actionLabel: 'Try again',
              onAction: () => ref.read(platformProvider.notifier).retry(),
              // Keeps the existing personal app usable while offline.
              secondaryLabel: 'Continue to my personal training',
              onSecondary: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const AppShell()),
              ),
            ),
          ],
        ),
      ),
      data: (me) {
        // A selected workspace the user has since lost falls back to home.
        final workspaceId = selected != null && me.rolesIn(selected).isNotEmpty
            ? selected
            : me.homeWorkspaceId;
        final kind = me.homeFor(workspaceId);
        return StartupReady(
          key: ValueKey('${kind.name}-$workspaceId'),
          child: switch (kind) {
            HomeKind.onboarding => const RoleSelectionScreen(),
            HomeKind.createWorkspace =>
              CreateWorkspaceScreen(accountType: me.user.accountType!),
            HomeKind.awaitingInvite => AwaitingInviteHome(userId: me.user.id),
            HomeKind.gymAdmin ||
            HomeKind.soloTrainer ||
            HomeKind.gymTrainer =>
              BusinessShell(workspaceId: workspaceId!, kind: kind),
            HomeKind.client => ClientHome(me: me, workspaceId: workspaceId),
          },
        );
      },
    );
  }
}

/// Clients keep the personal app; the platform adds the coaching pages
/// (appointments, sessions, progress, trainers) to the same navigation.
class ClientHome extends ConsumerWidget {
  final MeData me;
  final String? workspaceId;

  const ClientHome({super.key, required this.me, required this.workspaceId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tutorial = roleTutorial(TutorialRole.client, userId: me.user.id);
    return TutorialLauncher(
      spec: tutorial,
      child: AppShell(
        account: platformAccount(context, ref, me, workspaceId,
            clientPagesInNavigation: true, tutorial: tutorial),
        appBarActions: const [NotificationBell()],
        extraPages: [
          ShellPage(
            const ShellDestination(
                label: 'Appointments', icon: Icons.event_available_outlined, selectedIcon: Icons.event_available, section: 'Coaching'),
            (_) => const MyAppointmentsScreen(),
          ),
          ShellPage(
            const ShellDestination(
                label: 'Sessions', icon: Icons.assignment_outlined, selectedIcon: Icons.assignment, section: 'Coaching'),
            (_) => const MyTrainingScreen(),
          ),
          ShellPage(
            const ShellDestination(
                label: 'Body & goals', icon: Icons.insights_outlined, selectedIcon: Icons.insights, section: 'Coaching'),
            (_) => const MyProgressScreen(),
          ),
          ShellPage(
            const ShellDestination(
                label: 'My trainers', icon: Icons.sports_gymnastics, section: 'Coaching'),
            (_) => const MyCoachingScreen(),
          ),
        ],
        homeHeader: ClientCoachingCard(
          key: ValueKey(me.pendingInvitations),
          pendingInvitations: me.pendingInvitations,
        ),
      ),
    );
  }
}

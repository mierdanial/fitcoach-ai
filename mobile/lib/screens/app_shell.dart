import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_service.dart';
import '../core/startup/startup_ready.dart';
import '../core/theme/app_theme.dart';
import '../state/fitcoach_controller.dart';
import '../state/navigation_controller.dart';
import '../ui/adaptive_shell.dart';
import '../ui/components.dart';
import '../widgets/fc_ui.dart';
import 'home_screen.dart';
import 'profile_screen.dart';
import 'plan_screen.dart';
import 'workout_screen.dart';
import 'dashboard_screen.dart';
import 'coach_screen.dart';
import 'startup_screen.dart';

/// A page added to the personal app by the platform layer, e.g. a client's
/// appointments. Shown after the personal pages in the navigation.
class ShellPage {
  final ShellDestination destination;
  final WidgetBuilder build;
  const ShellPage(this.destination, this.build);
}

class AppShell extends ConsumerStatefulWidget {
  /// Extra account-menu entries (e.g. "Back to my workspace").
  final List<ShellMenuEntry> menuExtras;

  /// Optional section shown on Home under the greeting.
  final Widget? homeHeader;

  /// Extra top-bar buttons (e.g. notifications) from the platform layer.
  final List<Widget> appBarActions;

  /// Coaching pages for platform clients.
  final List<ShellPage> extraPages;

  /// Account menu supplied by the platform layer; the personal-only app
  /// builds its own from the signed-in Firebase user.
  final ShellAccount? account;

  const AppShell({
    super.key,
    this.menuExtras = const [],
    this.homeHeader,
    this.appBarActions = const [],
    this.extraPages = const [],
    this.account,
  });
  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  final _authService = AuthService();
  final _visited = <int>{0};
  List<Widget> get _screens => [
        HomeScreen(header: widget.homeHeader),
        const ProfileScreen(),
        const PlanScreen(),
        const WorkoutScreen(),
        const DashboardScreen(),
        const CoachScreen(),
      ];
  static const _training = 'My training';
  static const _pages = <int, ShellDestination>{
    0: ShellDestination(label: 'Home', icon: Icons.home_outlined, selectedIcon: Icons.home_rounded, section: _training),
    2: ShellDestination(label: 'Workouts', icon: Icons.fitness_center_outlined, selectedIcon: Icons.fitness_center, section: _training),
    5: ShellDestination(label: 'AI Coach', icon: Icons.auto_awesome_outlined, selectedIcon: Icons.auto_awesome, section: _training),
    4: ShellDestination(label: 'Progress', icon: Icons.bar_chart_rounded, section: _training),
    3: ShellDestination(label: 'Workout log', icon: Icons.add_circle_outline, selectedIcon: Icons.add_circle, section: _training),
    1: ShellDestination(label: 'Profile', icon: Icons.person_outline, selectedIcon: Icons.person, section: 'Account'),
  };

  /// Page index for each navigation position: the personal pages first,
  /// then the platform's coaching pages, then the profile.
  List<int> get _order => [
        0, 2, 5, 4, 3,
        for (var i = 0; i < widget.extraPages.length; i++) _screens.length + i,
        1,
      ];

  ShellDestination _destination(int page) =>
      page < _screens.length ? _pages[page]! : widget.extraPages[page - _screens.length].destination;

  void _navigate(int index, FitCoachState state) {
    final reason = index == 2 && !state.hasProfile
        ? 'Complete your profile to build a training plan.'
        : index == 5 && !state.hasPlan
            ? 'Generate your training plan to start coaching.'
            : null;
    if (reason != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(reason)));
      ref.read(navigationProvider.notifier).goTo(state.hasProfile ? 2 : 1);
      return;
    }
    ref.read(navigationProvider.notifier).goTo(index);
  }

  Future<void> _logout() async {
    final confirmed = await confirmAction(
      context,
      title: 'Sign out?',
      message: 'Are you sure you want to sign out of CoachRing?',
      confirmLabel: 'Sign out',
    );
    if (!confirmed) return;
    try {
      await _authService.logout();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Unable to sign out.\n$error')));
      }
    }
  }

  ShellAccount get _personalAccount {
    final user = _authService.currentUser;
    final email = user?.email ?? 'Signed in';
    final name = (user?.displayName?.trim().isNotEmpty ?? false)
        ? user!.displayName!.trim()
        : email.split('@').first;
    return ShellAccount(name: name, email: email, menu: widget.menuExtras, onSignOut: _logout);
  }

  @override
  Widget build(BuildContext context) {
    final asyncState = ref.watch(fitCoachProvider);
    final requested = ref.watch(navigationProvider);
    final pageCount = _screens.length + widget.extraPages.length;
    final screen = asyncState.when(
      loading: () => const StartupScreen(status: 'Loading your training…'),
      error: (error, _) => StartupReady(
        key: const ValueKey('training-load-error'),
        child: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const FcIconTile(Icons.cloud_off_outlined),
                  const SizedBox(height: 16),
                  Text(
                    'Unable to initialise CoachRing.\n$error',
                    textAlign: TextAlign.center,
                  ),
                  TextButton(
                    onPressed: () => ref.invalidate(fitCoachProvider),
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      data: (state) {
        final current = requested < 0 || requested >= pageCount
            ? 0
            : requested == 2 && !state.hasProfile
                ? 1
                : requested == 5 && !state.hasPlan
                    ? (state.hasProfile ? 2 : 1)
                    : requested;
        _visited.add(current);
        final order = _order;
        return StartupReady(
          key: const ValueKey('training-content'),
          child: AdaptiveShell(
            destinations: [for (final page in order) _destination(page)],
            selectedIndex: order.indexOf(current),
            onSelect: (i) => _navigate(order[i], state),
            account: widget.account ?? _personalAccount,
            actions: widget.appBarActions,
            banner: state.cloudSyncIncomplete
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(FcSpace.lg, FcSpace.md, FcSpace.lg, 0),
                    child: NoticeBanner(
                      icon: Icons.cloud_off_outlined,
                      color: FitCoachColors.warning,
                      title: 'Showing saved data. Cloud sync is taking longer.',
                      actionLabel: 'Retry sync',
                      onAction: () => ref.read(fitCoachProvider.notifier).retryCloudSync(),
                    ),
                  )
                : null,
            body: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1040),
                child: IndexedStack(
                  index: current,
                  children: [
                    for (var i = 0; i < pageCount; i++)
                      if (_visited.contains(i) &&
                          (i != 2 || state.hasProfile) &&
                          (i != 5 || state.hasPlan))
                        i < _screens.length
                            ? _screens[i]
                            : Builder(builder: widget.extraPages[i - _screens.length].build)
                      else
                        const SizedBox.shrink(),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
    return AnimatedSwitcher(
      // Data consumers require AsyncData. Drop outgoing data views as soon as
      // a reload/error removes that value; fading loading views out is safe.
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.center,
        children: [
          if (asyncState.hasValue) ...previous,
          if (current != null) current,
        ],
      ),
      duration: MediaQuery.disableAnimationsOf(context) ||
              !TickerMode.valuesOf(context).enabled
          ? Duration.zero
          : const Duration(milliseconds: 500),
      switchInCurve: Curves.easeInOutCubic,
      switchOutCurve: Curves.easeInOutCubic,
      child: screen,
    );
  }
}

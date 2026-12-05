import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_service.dart';
import '../core/startup/startup_ready.dart';
import '../core/theme/app_theme.dart';
import '../state/fitcoach_controller.dart';
import '../state/navigation_controller.dart';
import '../widgets/fc_ui.dart';
import 'home_screen.dart';
import 'profile_screen.dart';
import 'plan_screen.dart';
import 'workout_screen.dart';
import 'dashboard_screen.dart';
import 'coach_screen.dart';
import 'startup_screen.dart';

class AppShell extends ConsumerStatefulWidget {
  /// Extra drawer entries supplied by the platform layer (coaching,
  /// invitations, workspace switching). Empty for the personal-only app.
  final List<Widget> drawerExtras;

  /// Optional section shown on Home under the greeting.
  final Widget? homeHeader;

  /// Extra app-bar buttons (e.g. notifications) from the platform layer.
  final List<Widget> appBarActions;

  const AppShell({
    super.key,
    this.drawerExtras = const [],
    this.homeHeader,
    this.appBarActions = const [],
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
  static const _labels = [
    'Home',
    'Profile',
    'Training plans',
    'Workout log',
    'Progress',
    'AI Coach',
  ];
  static const _icons = [
    Icons.home_outlined,
    Icons.person_outline,
    Icons.fitness_center,
    Icons.add_circle_outline,
    Icons.bar_chart_rounded,
    Icons.auto_awesome,
  ];
  static const _bottomPages = [0, 2, 5, 4, 1];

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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'Are you sure you want to sign out of FitCoach AI?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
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

  @override
  Widget build(BuildContext context) {
    final asyncState = ref.watch(fitCoachProvider);
    final requested = ref.watch(navigationProvider);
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
                    'Unable to initialise FitCoach AI.\n$error',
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
        final current = requested < 0 || requested >= _screens.length
            ? 0
            : requested == 2 && !state.hasProfile
                ? 1
                : requested == 5 && !state.hasPlan
                    ? (state.hasProfile ? 2 : 1)
                    : requested;
        _visited.add(current);
        final user = _authService.currentUser;
        return StartupReady(
          key: const ValueKey('training-content'),
          child: FcBackground(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                title: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const FcBrandMark(size: 28),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        current == 0 ? 'FitCoach AI' : _labels[current],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                actions: [
                  ...widget.appBarActions,
                  IconButton(
                    tooltip: 'AI Coach',
                    onPressed: () => _navigate(5, state),
                    icon: const Icon(
                      Icons.auto_awesome,
                      color: FitCoachColors.accent,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
              drawer: NavigationDrawer(
                selectedIndex: current,
                onDestinationSelected: (index) {
                  Navigator.pop(context);
                  _navigate(index, state);
                },
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const FcBrandMark(size: 52),
                        const SizedBox(height: 20),
                        Text(
                          'Your stronger self.',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        Text(user?.email ?? 'Signed in'),
                        const SizedBox(height: 8),
                        Text(
                          user?.emailVerified == true
                              ? 'Email verified'
                              : 'Email not verified',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  for (var i = 0; i < _labels.length; i++)
                    NavigationDrawerDestination(
                      icon: Icon(_icons[i]),
                      label: Text(_labels[i]),
                    ),
                  if (widget.drawerExtras.isNotEmpty) ...[
                    const Divider(),
                    ...widget.drawerExtras,
                  ],
                  const Divider(),
                  ListTile(
                    leading: const Icon(Icons.logout),
                    title: const Text('Sign out'),
                    onTap: () {
                      Navigator.pop(context);
                      _logout();
                    },
                  ),
                ],
              ),
              body: Column(
                children: [
                  if (state.cloudSyncIncomplete)
                    MaterialBanner(
                      forceActionsBelow: true,
                      content: const Text(
                        'Showing saved data. Cloud sync is taking longer.',
                      ),
                      leading: const Icon(Icons.cloud_off_outlined),
                      actions: [
                        TextButton(
                          onPressed: () => ref
                              .read(fitCoachProvider.notifier)
                              .retryCloudSync(),
                          child: const Text('Retry sync'),
                        ),
                      ],
                    ),
                  Expanded(
                    child: SafeArea(
                      bottom: false,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 900),
                          child: IndexedStack(
                            index: current,
                            children: [
                              for (var i = 0; i < _screens.length; i++)
                                if (_visited.contains(i) &&
                                    (i != 2 || state.hasProfile) &&
                                    (i != 5 || state.hasPlan))
                                  _screens[i]
                                else
                                  const SizedBox.shrink(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              bottomNavigationBar: Container(
                decoration: const BoxDecoration(
                  gradient: FitCoachColors.cardGradient,
                  border: Border(top: BorderSide(color: FitCoachColors.border)),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: NavigationBar(
                  selectedIndex: _bottomPages.contains(current)
                      ? _bottomPages.indexOf(current)
                      : 1,
                  onDestinationSelected: (index) =>
                      _navigate(_bottomPages[index], state),
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.home_outlined),
                      selectedIcon: Icon(Icons.home_rounded),
                      label: 'Home',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.fitness_center),
                      label: 'Workouts',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.auto_awesome_outlined),
                      selectedIcon: Icon(Icons.auto_awesome),
                      label: 'Coach',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.bar_chart_rounded),
                      label: 'Progress',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.person_outline),
                      selectedIcon: Icon(Icons.person),
                      label: 'Profile',
                    ),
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

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_service.dart';
import '../state/fitcoach_controller.dart';

import 'home_screen.dart';
import 'profile_screen.dart';
import 'plan_screen.dart';
import 'workout_screen.dart';
import 'dashboard_screen.dart';
import 'coach_screen.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({
    super.key,
  });

  @override
  ConsumerState<AppShell> createState() =>
      _AppShellState();
}

class _AppShellState
    extends ConsumerState<AppShell> {
  int currentIndex = 0;

  final AuthService _authService =
      AuthService();

  final screens = const [
    HomeScreen(),
    ProfileScreen(),
    PlanScreen(),
    WorkoutScreen(),
    DashboardScreen(),
    CoachScreen(),
  ];

  Future<void> _logout() async {
    final shouldLogout =
        await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text(
            'Sign Out',
          ),
          content: const Text(
            'Are you sure you want to sign out of FitCoach AI?',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(
                  dialogContext,
                  false,
                );
              },
              child: const Text(
                'Cancel',
              ),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(
                  dialogContext,
                  true,
                );
              },
              child: const Text(
                'Sign Out',
              ),
            ),
          ],
        );
      },
    );

    if (shouldLogout != true) {
      return;
    }

    try {
      await _authService.logout();

      // No Navigator command is needed here.
      //
      // AuthGate is listening to Firebase
      // authentication state and will
      // automatically show LoginScreen.
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context)
          .showSnackBar(
        SnackBar(
          content: Text(
            'Unable to sign out.\n$error',
          ),
        ),
      );
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) {
    final appState = ref.watch(
      fitCoachProvider,
    );

    final firebaseUser =
        _authService.currentUser;

    return appState.when(
      loading: () =>
          const Scaffold(
        body: Center(
          child:
              CircularProgressIndicator(),
        ),
      ),

      error: (error, stack) =>
          Scaffold(
        body: Center(
          child: Padding(
            padding:
                const EdgeInsets.all(
              24,
            ),
            child: Text(
              'Unable to initialise FitCoach AI.\n$error',
              textAlign:
                  TextAlign.center,
            ),
          ),
        ),
      ),

      data: (state) {
        return Scaffold(
          appBar: AppBar(
            title: const Text(
              'FitCoach AI',
            ),
          ),

          drawer: NavigationDrawer(
            selectedIndex:
                currentIndex,

            onDestinationSelected:
                (index) {
              final allowed =
                  switch (index) {
                2 =>
                  state.hasProfile,
                4 =>
                  state.hasWorkouts,
                5 =>
                  state.hasPlan,
                _ => true,
              };

              if (!allowed) {
                Navigator.pop(
                  context,
                );

                ScaffoldMessenger
                    .of(context)
                    .showSnackBar(
                  SnackBar(
                    content: Text(
                      _lockedMessage(
                        index,
                      ),
                    ),
                  ),
                );

                return;
              }

              setState(() {
                currentIndex =
                    index;
              });

              Navigator.pop(
                context,
              );
            },

            children: [
              Padding(
                padding:
                    const EdgeInsets
                        .fromLTRB(
                  24,
                  28,
                  16,
                  12,
                ),
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment
                          .start,
                  children: [
                    const Row(
                      children: [
                        CircleAvatar(
                          child: Icon(
                            Icons
                                .fitness_center,
                          ),
                        ),
                        SizedBox(
                          width: 12,
                        ),
                        Expanded(
                          child: Text(
                            'FitCoach AI',
                            style:
                                TextStyle(
                              fontSize:
                                  20,
                              fontWeight:
                                  FontWeight
                                      .bold,
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(
                      height: 20,
                    ),

                    Text(
                      firebaseUser
                              ?.email ??
                          'Signed in',
                      style:
                          Theme.of(
                                context,
                              )
                              .textTheme
                              .bodyMedium,
                    ),

                    const SizedBox(
                      height: 6,
                    ),

                    Row(
                      children: [
                        Icon(
                          firebaseUser
                                      ?.emailVerified ==
                                  true
                              ? Icons
                                  .verified
                              : Icons
                                  .info_outline,
                          size: 16,
                        ),

                        const SizedBox(
                          width: 6,
                        ),

                        Text(
                          firebaseUser
                                      ?.emailVerified ==
                                  true
                              ? 'Email verified'
                              : 'Email not verified',
                          style:
                              Theme.of(
                                    context,
                                  )
                                  .textTheme
                                  .bodySmall,
                        ),
                      ],
                    ),

                    const SizedBox(
                      height: 16,
                    ),

                    Text(
                      'SPORT SCIENCE · LLM + RAG',
                      style:
                          Theme.of(
                                context,
                              )
                              .textTheme
                              .labelSmall,
                    ),
                  ],
                ),
              ),

              const Divider(),

              const NavigationDrawerDestination(
                icon: Icon(
                  Icons.home_outlined,
                ),
                selectedIcon:
                    Icon(
                  Icons.home,
                ),
                label: Text(
                  'Home',
                ),
              ),

              const NavigationDrawerDestination(
                icon: Icon(
                  Icons.person_outline,
                ),
                selectedIcon:
                    Icon(
                  Icons.person,
                ),
                label: Text(
                  'Profile',
                ),
              ),

              const NavigationDrawerDestination(
                icon: Icon(
                  Icons.bolt_outlined,
                ),
                selectedIcon:
                    Icon(
                  Icons.bolt,
                ),
                label: Text(
                  'Plan Generator',
                ),
              ),

              const NavigationDrawerDestination(
                icon: Icon(
                  Icons
                      .fitness_center,
                ),
                label: Text(
                  'Workout Log',
                ),
              ),

              const NavigationDrawerDestination(
                icon: Icon(
                  Icons
                      .analytics_outlined,
                ),
                selectedIcon:
                    Icon(
                  Icons.analytics,
                ),
                label: Text(
                  'Dashboard',
                ),
              ),

              const NavigationDrawerDestination(
                icon: Icon(
                  Icons
                      .smart_toy_outlined,
                ),
                selectedIcon:
                    Icon(
                  Icons.smart_toy,
                ),
                label: Text(
                  'AI Coach',
                ),
              ),

              const Divider(),

              ListTile(
                leading:
                    const Icon(
                  Icons.logout,
                ),
                title:
                    const Text(
                  'Sign Out',
                ),
                onTap: () {
                  Navigator.pop(
                    context,
                  );

                  _logout();
                },
              ),

              const SizedBox(
                height: 12,
              ),
            ],
          ),

          body: SafeArea(
            child:
                screens[
                    currentIndex],
          ),
        );
      },
    );
  }

  String _lockedMessage(
    int index,
  ) {
    return switch (index) {
      2 =>
        'Complete your profile first.',

      4 =>
        'Log a workout first.',

      5 =>
        'Generate your training plan first.',

      _ =>
        'This section is locked.',
    };
  }
}
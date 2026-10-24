import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/workout_analytics.dart';
import '../state/fitcoach_controller.dart';
import '../state/navigation_controller.dart';
import '../widgets/fc_card.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({
    super.key,
  });

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
  ) {
    final asyncState =
        ref.watch(fitCoachProvider);

    final state =
        asyncState.requireValue;

    final stats =
        calculateDashboardStats(
      state.workouts,
    );

    final hour =
        DateTime.now().hour;

    final greeting = hour < 12
        ? 'Good morning'
        : hour < 17
            ? 'Good afternoon'
            : 'Good evening';

    final name =
        state.profile?.name.trim();

    return ListView(
      padding: const EdgeInsets.all(20),

      children: [
        FcCard(
          child: Column(
            crossAxisAlignment:
                CrossAxisAlignment.start,

            children: [
              const Text(
                '● FITCOACH AI · SPORT SCIENCE POWERED',
                style: TextStyle(
                  color:
                      FitCoachColors.green,
                  fontSize: 11,
                  fontWeight:
                      FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),

              const SizedBox(height: 20),

              Text(
                name != null &&
                        name.isNotEmpty
                    ? '$greeting, $name! 👋'
                    : '$greeting! 👋',

                style: Theme.of(context)
                    .textTheme
                    .headlineMedium
                    ?.copyWith(
                      fontWeight:
                          FontWeight.w800,
                    ),
              ),

              const SizedBox(height: 12),

              const Text(
                'Personalised fitness coaching grounded in your profile, workout data and retrieved sport-science evidence.',
                style: TextStyle(
                  color:
                      FitCoachColors.textSecondary,
                  height: 1.6,
                ),
              ),

              const SizedBox(height: 24),

              _nextStep(
                context,
                ref,
                state.hasProfile,
                state.hasPlan,
                stats,
              ),
            ],
          ),
        ),

        const SizedBox(height: 18),

        Row(
          children: [
            Expanded(
              child: _Metric(
                title: 'STREAK',
                value:
                    '${stats.streak}',
                subtitle: 'days',
                color:
                    FitCoachColors.warning,
              ),
            ),

            const SizedBox(width: 10),

            Expanded(
              child: _Metric(
                title: 'SESSIONS',
                value:
                    '${stats.sessions}',
                subtitle:
                    '${stats.weeklySessions} this week',
                color:
                    FitCoachColors.green,
              ),
            ),

            const SizedBox(width: 10),

            Expanded(
              child: _Metric(
                title: 'VOLUME',
                value:
                    '${stats.volume.toStringAsFixed(0)}kg',
                subtitle: 'total',
                color:
                    FitCoachColors.lime,
              ),
            ),
          ],
        ),

        const SizedBox(height: 26),

        Text(
          'HOW FITCOACH AI WORKS',
          style: Theme.of(context)
              .textTheme
              .labelLarge
              ?.copyWith(
                color:
                    FitCoachColors.textMuted,
                letterSpacing: 1.2,
              ),
        ),

        const SizedBox(height: 12),

        _workflowStep(
          '01',
          '👤',
          'Build Profile',
          'Your stats, goals, equipment and limitations.',
          () => ref
              .read(
                navigationProvider.notifier,
              )
              .goTo(1),
        ),

        _workflowStep(
          '02',
          '📚',
          'RAG Retrieval',
          'FAISS retrieves relevant sport-science evidence.',
          null,
        ),

        _workflowStep(
          '03',
          '⚡',
          'Generate Plan',
          'The LLM builds your personalised training plan.',
          state.hasProfile
              ? () => ref
                  .read(
                    navigationProvider.notifier,
                  )
                  .goTo(2)
              : null,
        ),

        _workflowStep(
          '04',
          '📋',
          'Log Sessions',
          'Record strength, cardio, flexibility and recovery.',
          () => ref
              .read(
                navigationProvider.notifier,
              )
              .goTo(3),
        ),

        _workflowStep(
          '05',
          '🤖',
          'Ask AI Coach',
          'Receive contextual, RAG-grounded coaching.',
          state.hasPlan
              ? () => ref
                  .read(
                    navigationProvider.notifier,
                  )
                  .goTo(5)
              : null,
        ),
      ],
    );
  }

  Widget _nextStep(
    BuildContext context,
    WidgetRef ref,
    bool hasProfile,
    bool hasPlan,
    DashboardStats stats,
  ) {
    if (!hasProfile) {
      return _ActionBox(
        icon: '👤',
        text:
            'Start by setting up your profile.',
        button: 'Set Up Profile',
        onPressed: () {
          ref
              .read(
                navigationProvider.notifier,
              )
              .goTo(1);
        },
      );
    }

    if (!hasPlan) {
      return _ActionBox(
        icon: '⚡',
        text:
            'Profile complete. Generate your personalised plan next.',
        button: 'Generate Plan',
        onPressed: () {
          ref
              .read(
                navigationProvider.notifier,
              )
              .goTo(2);
        },
      );
    }

    return _ActionBox(
      icon: '💪',
      text:
          'You are on a ${stats.streak}-day streak. Keep logging your training.',
      button: 'Log Workout',
      onPressed: () {
        ref
            .read(
              navigationProvider.notifier,
            )
            .goTo(3);
      },
    );
  }

  Widget _workflowStep(
    String number,
    String icon,
    String title,
    String description,
    VoidCallback? action,
  ) {
    return Padding(
      padding:
          const EdgeInsets.only(
        bottom: 10,
      ),

      child: FcCard(
        child: Row(
          children: [
            Text(
              icon,
              style:
                  const TextStyle(
                fontSize: 28,
              ),
            ),

            const SizedBox(width: 16),

            Expanded(
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.start,

                children: [
                  Text(
                    '$number · $title',
                    style:
                        const TextStyle(
                      fontWeight:
                          FontWeight.w700,
                    ),
                  ),

                  const SizedBox(
                    height: 4,
                  ),

                  Text(
                    description,
                    style:
                        const TextStyle(
                      color:
                          FitCoachColors
                              .textMuted,
                    ),
                  ),
                ],
              ),
            ),

            if (action != null)
              IconButton(
                onPressed: action,
                icon: const Icon(
                  Icons.arrow_forward,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final Color color;

  const _Metric({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return FcCard(
      padding:
          const EdgeInsets.all(14),

      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.start,

        children: [
          Text(
            title,
            style:
                const TextStyle(
              fontSize: 9,
              color:
                  FitCoachColors.textMuted,
            ),
          ),

          const SizedBox(height: 8),

          Text(
            value,
            style: TextStyle(
              fontSize: 22,
              color: color,
              fontWeight:
                  FontWeight.w800,
            ),
          ),

          Text(
            subtitle,
            style:
                const TextStyle(
              fontSize: 10,
              color:
                  FitCoachColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionBox
    extends StatelessWidget {
  final String icon;
  final String text;
  final String button;
  final VoidCallback onPressed;

  const _ActionBox({
    required this.icon,
    required this.text,
    required this.button,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding:
          const EdgeInsets.all(16),

      decoration: BoxDecoration(
        color: FitCoachColors.green
            .withValues(alpha: 0.05),

        borderRadius:
            BorderRadius.circular(14),

        border: Border.all(
          color: FitCoachColors.green
              .withValues(alpha: 0.2),
        ),
      ),

      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.start,

        children: [
          Text('$icon  $text'),

          const SizedBox(height: 12),

          FilledButton(
            onPressed: onPressed,
            child: Text(button),
          ),
        ],
      ),
    );
  }
}
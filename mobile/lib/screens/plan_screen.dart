import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../state/fitcoach_controller.dart';
import '../state/navigation_controller.dart';
import '../widgets/fc_card.dart';

class PlanScreen
    extends ConsumerStatefulWidget {
  const PlanScreen({
    super.key,
  });

  @override
  ConsumerState<PlanScreen>
      createState() =>
          _PlanScreenState();
}

class _PlanScreenState
    extends ConsumerState<PlanScreen> {

  bool generating = false;

  @override
  Widget build(BuildContext context) {
    final state =
        ref.watch(fitCoachProvider)
            .requireValue;

    final profile =
        state.profile;

    if (profile == null) {
      return Center(
        child: Padding(
          padding:
              const EdgeInsets.all(30),

          child: Column(
            mainAxisSize:
                MainAxisSize.min,

            children: [
              const Text(
                '👤',
                style:
                    TextStyle(
                  fontSize: 48,
                ),
              ),

              const SizedBox(height: 12),

              const Text(
                'Profile Required',
                style:
                    TextStyle(
                  fontSize: 20,
                  fontWeight:
                      FontWeight.w700,
                ),
              ),

              const SizedBox(height: 16),

              FilledButton(
                onPressed: () {
                  ref
                      .read(
                        navigationProvider
                            .notifier,
                      )
                      .goTo(1);
                },

                child:
                    const Text(
                  'Set Up Profile',
                ),
              ),
            ],
          ),
        ),
      );
    }

    final plan =
        state.plan;

    return ListView(
      padding:
          const EdgeInsets.all(20),

      children: [
        Text(
          'Plan Generator',
          style: Theme.of(context)
              .textTheme
              .headlineMedium
              ?.copyWith(
                fontWeight:
                    FontWeight.w800,
              ),
        ),

        const SizedBox(height: 6),

        const Text(
          'LLM + RAG · Sport Science Grounded',
          style: TextStyle(
            color:
                FitCoachColors.green,
          ),
        ),

        const SizedBox(height: 20),

        FcCard(
          child: Column(
            crossAxisAlignment:
                CrossAxisAlignment.start,

            children: [
              Text(
                '${profile.name} · ${profile.level}',
                style:
                    const TextStyle(
                  fontWeight:
                      FontWeight.w700,
                ),
              ),

              const SizedBox(height: 6),

              Text(
                '${profile.days} days/week · ${profile.goals.join(', ')}',
              ),

              if (profile
                  .injuries
                  .isNotEmpty) ...[
                const SizedBox(
                  height: 8,
                ),

                Text(
                  '⚠ ${profile.injuries}',
                  style:
                      const TextStyle(
                    color:
                        FitCoachColors
                            .warning,
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 16),

        FilledButton.icon(
          onPressed:
              generating
                  ? null
                  : _generate,

          icon: generating
              ? const SizedBox(
                  width: 20,
                  height: 20,

                  child:
                      CircularProgressIndicator(
                    strokeWidth: 2,
                  ),
                )
              : const Icon(
                  Icons.bolt,
                ),

          label: Text(
            plan == null
                ? 'Generate My Personalised Plan'
                : 'Regenerate Plan',
          ),
        ),

        if (state
            .planSources
            .isNotEmpty) ...[
          const SizedBox(height: 18),

          ExpansionTile(
            title:
                const Text(
              '📚 RAG Evidence Retrieved',
            ),

            children: state
                .planSources
                .map(
                  (source) =>
                      ListTile(
                    title: Text(
                      source.source,
                    ),

                    subtitle:
                        Text(
                      source.text,
                      maxLines: 5,
                      overflow:
                          TextOverflow
                              .ellipsis,
                    ),

                    trailing:
                        Text(
                      source.score
                          .toStringAsFixed(
                            2,
                          ),
                    ),
                  ),
                )
                .toList(),
          ),
        ],

        if (plan != null) ...[
          const SizedBox(height: 20),

          _section(
            '🏋️ Weekly Workout Plan',
            Column(
              children:
                  plan.weeklyWorkoutPlan
                      .map(
                        (day) =>
                            ExpansionTile(
                          title:
                              Text(
                            day.day,
                          ),

                          subtitle:
                              Text(
                            day.focus,
                          ),

                          children:
                              day.exercises
                                  .map(
                                    (exercise) =>
                                        ListTile(
                                      title:
                                          Text(
                                        exercise
                                            .exercise,
                                      ),

                                      subtitle:
                                          Text(
                                        '${exercise.sets} × ${exercise.reps}\n'
                                        'Rest: ${exercise.rest}\n'
                                        '${exercise.coachingCue}',
                                      ),
                                    ),
                                  )
                                  .toList(),
                        ),
                      )
                      .toList(),
            ),
          ),

          _section(
            '📈 Progressive Overload',
            Column(
              children: plan
                  .progressiveOverloadStrategy
                  .map(
                    (item) =>
                        ListTile(
                      leading:
                          const Icon(
                        Icons
                            .trending_up,
                      ),
                      title:
                          Text(item),
                    ),
                  )
                  .toList(),
            ),
          ),

          _section(
            '🥗 Nutrition Guide',
            Text(
              plan.nutritionGuide,
            ),
          ),

          _section(
            '😴 Recovery Protocol',
            Text(
              plan.recoveryProtocol,
            ),
          ),

          _section(
            '🎯 12-Week Milestones',
            Column(
              children:
                  plan.milestones
                      .map(
                        (item) =>
                            ListTile(
                          title:
                              Text(
                            'Week ${item['week']}',
                          ),
                          subtitle:
                              Text(
                            '${item['target']}',
                          ),
                        ),
                      )
                      .toList(),
            ),
          ),

          _section(
            '💡 Coach Notes',
            Column(
              children: plan.coachNotes
                  .map(
                    (note) =>
                        ListTile(
                      leading:
                          const Icon(
                        Icons
                            .lightbulb_outline,
                      ),
                      title:
                          Text(note),
                    ),
                  )
                  .toList(),
            ),
          ),

          const SizedBox(height: 16),

          FilledButton.icon(
            onPressed: () {
              ref
                  .read(
                    navigationProvider
                        .notifier,
                  )
                  .goTo(3);
            },

            icon: const Icon(
              Icons.fitness_center,
            ),

            label:
                const Text(
              'Start Logging Workouts',
            ),
          ),
        ],
      ],
    );
  }

  Widget _section(
    String title,
    Widget content,
  ) {
    return Padding(
      padding:
          const EdgeInsets.only(
        bottom: 12,
      ),

      child: FcCard(
        child: ExpansionTile(
          tilePadding:
              EdgeInsets.zero,

          title: Text(
            title,
            style:
                const TextStyle(
              fontWeight:
                  FontWeight.w700,
            ),
          ),

          children: [
            Padding(
              padding:
                  const EdgeInsets.only(
                bottom: 12,
              ),
              child: content,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _generate() async {
    setState(() {
      generating = true;
    });

    try {
      await ref
          .read(
            fitCoachProvider.notifier,
          )
          .generatePlan();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(
          SnackBar(
            content:
                Text('$error'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          generating = false;
        });
      }
    }
  }
}
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/training_summary.dart';
import '../core/utils/workout_analytics.dart';
import '../state/fitcoach_controller.dart';
import '../state/navigation_controller.dart';
import '../widgets/activity_bars.dart';
import '../widgets/fc_card.dart';
import '../ui/tutorial.dart';
import '../widgets/fc_ui.dart';

class HomeScreen extends ConsumerWidget {
  /// Optional section under the greeting (e.g. the client's coaching card).
  final Widget? header;

  const HomeScreen({super.key, this.header});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(fitCoachProvider).requireValue;
    final stats = calculateDashboardStats(state.workouts);
    final week = TrainingSummary.from(state.workouts);
    final goal = state.profile?.days ?? 0;
    final progress = goal > 0 ? week.trainingDays / goal : 0.0;
    final name = state.profile?.name.trim().split(' ').first;
    final days = state.plan?.weeklyWorkoutPlan ?? [];
    final workout = days.isEmpty ? null : days.first;
    void go(int index) => ref.read(navigationProvider.notifier).goTo(index);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name == null || name.isEmpty
                        ? 'Your stronger self.'
                        : 'Hey $name',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    state.hasPlan
                        ? 'Your AI coach is ready for today.'
                        : 'A little progress, every day.',
                    style: const TextStyle(color: FitCoachColors.textSecondary),
                  ),
                  if (stats.streak > 1) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: FitCoachColors.warningTint,
                        borderRadius: BorderRadius.circular(FcRadius.pill),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.local_fire_department_rounded, size: 14, color: FitCoachColors.warningText),
                        const SizedBox(width: 4),
                        Text('${stats.streak} day streak',
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: FitCoachColors.warningText)),
                      ]),
                    ),
                  ],
                ],
              ),
            ),
            IconButton(
              tooltip: 'Edit profile',
              onPressed: () => go(1),
              icon: const FcIconTile(
                Icons.person_outline,
                color: FitCoachColors.highlight,
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        if (header != null) header!,
        FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FcHeading(
                'Weekly progress',
                subtitle: 'Training days · Monday to Sunday',
                actionLabel: 'Details',
                onAction: () => go(4),
              ),
              Row(
                children: [
                  FcProgressRing(
                    value: progress,
                    label: '${(progress.clamp(0, 1) * 100).round()}%',
                    caption: goal == 0 ? 'Set a goal' : 'of weekly goal',
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          goal == 0
                              ? '${week.trainingDays} days'
                              : '${week.trainingDays} / $goal days',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text(
                          goal == 0
                              ? 'Add your weekly goal in Profile'
                              : 'Training days completed',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 14),
                        ActivityBars(
                          values: week.buckets,
                          labels: week.labels,
                          height: 65,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        FcHeading(
          'Your training plan',
          onAction: state.hasProfile ? () => go(2) : null,
        ),
        TutorialAnchor(
          id: 'plan-card',
          child: FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                  child: Text(
                      workout?.focus ?? (state.hasProfile ? 'Made for your goals' : 'Start with you'),
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                if (workout != null) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: FitCoachColors.infoTint,
                      borderRadius: BorderRadius.circular(FcRadius.sm),
                    ),
                    child: Text('AI plan',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: FitCoachColors.infoText)),
                  ),
                ],
              ]),
              const SizedBox(height: 3),
              Text(
                  workout != null
                      ? '${workout.day} · ${workout.exercises.length} exercises · ${state.profile?.level ?? 'Personalised'}'
                      : 'Your experience. Your goals. Your plan.',
                  style: Theme.of(context).textTheme.bodySmall),
              if (workout != null && workout.exercises.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final (i, e) in workout.exercises.take(3).indexed) ...[
                  if (i > 0) const Divider(),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      Expanded(
                        child: Text(e.exercise,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyLarge),
                      ),
                      const SizedBox(width: 8),
                      Text('${e.sets} × ${e.reps}', style: Theme.of(context).textTheme.bodyMedium),
                    ]),
                  ),
                ],
                if (workout.exercises.length > 3)
                  Text('+${workout.exercises.length - 3} more', style: Theme.of(context).textTheme.bodySmall),
              ],
              const SizedBox(height: 12),
              FcPrimaryButton(
                  label: !state.hasProfile
                      ? 'Set up profile'
                      : !state.hasPlan
                          ? 'Create plan'
                          : 'View workout',
                  icon: state.hasPlan ? Icons.play_arrow_rounded : Icons.arrow_forward_rounded,
                  onPressed: () => go(state.hasProfile ? 2 : 1)),
            ],
          ),
        ),
        ),
        const SizedBox(height: 22),
        FcHeading('Quick stats', onAction: () => go(4)),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = (constraints.maxWidth - 20) / 3;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: width,
                  child: _Metric(
                    Icons.local_fire_department_rounded,
                    '${stats.streak}',
                    'Day streak',
                    FitCoachColors.accent,
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: width,
                  child: _Metric(
                    Icons.fitness_center,
                    '${state.workouts.length}',
                    'Activities',
                    FitCoachColors.highlight,
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: width,
                  child: _Metric(
                    Icons.timer_outlined,
                    '${week.minutes}',
                    'Min this week',
                    FitCoachColors.teal,
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        FcCard(
          onTap: () => go(
            state.hasPlan
                ? 5
                : state.hasProfile
                    ? 2
                    : 1,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FcIconTile(Icons.auto_awesome, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Your AI Coach',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: FitCoachColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      state.hasPlan
                          ? 'Ask about your plan, recovery or next step. Coaching grounded in your training and sport science.'
                          : 'Your goals. Your pace. Create a plan to unlock personalised coaching.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right,
                size: 20,
                color: FitCoachColors.accent,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: () => go(3),
          icon: const Icon(Icons.add),
          label: const Text('Log a workout'),
        ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final Color color;
  const _Metric(this.icon, this.value, this.label, this.color);
  @override
  Widget build(BuildContext context) => FcCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 23),
            const SizedBox(height: 12),
            FittedBox(
              child: Text(
                value,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                color: FitCoachColors.textSecondary,
              ),
            ),
          ],
        ),
      );
}

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/training_summary.dart';
import '../core/utils/workout_analytics.dart';
import '../state/fitcoach_controller.dart';
import '../state/navigation_controller.dart';
import '../widgets/activity_bars.dart';
import '../widgets/fc_card.dart';
import '../widgets/fc_ui.dart';
import '../widgets/progress_help_sheet.dart';
import '../widgets/progress_strength_card.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});
  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  bool generating = false;
  TrainingPeriod period = TrainingPeriod.week;

  void _go(int index) => ref.read(navigationProvider.notifier).goTo(index);

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fitCoachProvider).requireValue;
    final summary = TrainingSummary.from(state.workouts, period: period);
    final stats = calculateDashboardStats(state.workouts);
    final goal = state.profile?.days ?? 0;
    final periodName = switch (period) {
      TrainingPeriod.week => 'This week',
      TrainingPeriod.month => 'This month',
      TrainingPeriod.year => 'This year',
    };
    final dates = MaterialLocalizations.of(context);
    final lastDay =
        DateTime(summary.end.year, summary.end.month, summary.end.day - 1);
    final range = '${dates.formatShortMonthDay(summary.start)}'
        '${summary.start.year != lastDay.year ? ' ${summary.start.year}' : ''}'
        ' – ${dates.formatShortMonthDay(lastDay)} ${lastDay.year}';

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      children: [
        Text('Your progress',
            style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 6),
        const Text('See what you’ve logged and what to do next.'),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (_) => const FractionallySizedBox(
                heightFactor: 0.85,
                child: ProgressHelpSheet(),
              ),
            ),
            icon: const Icon(Icons.help_outline_rounded, size: 18),
            label: const Text('How this works'),
          ),
        ),
        const SizedBox(height: 8),
        SegmentedButton<TrainingPeriod>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: TrainingPeriod.week, label: Text('Week')),
            ButtonSegment(value: TrainingPeriod.month, label: Text('Month')),
            ButtonSegment(value: TrainingPeriod.year, label: Text('Year')),
          ],
          selected: {period},
          onSelectionChanged: (value) => setState(() => period = value.first),
          style: SegmentedButton.styleFrom(
            selectedBackgroundColor: FitCoachColors.primary,
            selectedForegroundColor: FitCoachColors.onPrimary,
            backgroundColor: FitCoachColors.surface,
          ),
        ),
        const SizedBox(height: 18),
        FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FcHeading('$periodName so far', subtitle: range),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                      child: _SummaryMetric(
                    key: const ValueKey('progress-training-days'),
                    value: '${summary.trainingDays}',
                    label: 'Days trained',
                    description: 'Days with a saved workout.',
                  )),
                  const SizedBox(width: 20),
                  Expanded(
                      child: _SummaryMetric(
                    key: const ValueKey('progress-activities'),
                    value: '${summary.entries.length}',
                    label: 'Activities logged',
                    description: 'Each saved exercise, run or stretch.',
                  )),
                ],
              ),
              const Divider(height: 28),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.timer_outlined,
                      color: FitCoachColors.textMuted, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Time logged',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      Text('Only durations you entered.',
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  )),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Text(
                    summary.minutes > 0
                        ? '${summary.minutes} min'
                        : 'Not tracked',
                    key: const ValueKey('progress-time'),
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: FitCoachColors.highlight),
                  )),
                ],
              ),
              if (period == TrainingPeriod.week && goal > 0) ...[
                const Divider(height: 28),
                const Text('Your weekly goal',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text(
                    '${summary.trainingDays} of $goal planned training days completed',
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 10),
                Semantics(
                  label:
                      '${summary.trainingDays} of $goal training days completed',
                  child: LinearProgressIndicator(
                    value: (summary.trainingDays / goal).clamp(0, 1),
                    minHeight: 7,
                    borderRadius: BorderRadius.circular(8),
                    color: summary.trainingDays >= goal
                        ? FitCoachColors.success
                        : FitCoachColors.primary,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (summary.entries.isEmpty) ...[
          const SizedBox(height: 14),
          Text(
            state.workouts.isEmpty
                ? 'Start with one activity. Save an exercise after your workout and your progress will appear here.'
                : 'No activities logged in this period. Choose Month or Year to find earlier logs.',
          ),
        ],
        const SizedBox(height: 16),
        FcPrimaryButton(
          label: 'Log a workout',
          icon: Icons.add_rounded,
          onPressed: () => _go(3),
        ),
        TextButton(
          onPressed: () => _go(state.hasProfile ? 2 : 1),
          child: Text(state.hasPlan
              ? 'Log an exercise from my plan'
              : state.hasProfile
                  ? 'Create a training plan'
                  : 'Set up my profile'),
        ),
        if (summary.entries.isNotEmpty) ...[
          const SizedBox(height: 10),
          FcCard(child: _activityChart(context, summary)),
          const SizedBox(height: 16),
          FcCard(
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FcHeading('What you trained',
                  subtitle: 'How your saved activities are split'),
              for (final category in summary.categories.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Column(children: [
                    Row(children: [
                      Expanded(
                          child: Text(
                              category.key == 'Flexibility'
                                  ? 'Stretching'
                                  : category.key,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600))),
                      const SizedBox(width: 8),
                      Text(
                          '${category.value} ${category.value == 1 ? 'activity' : 'activities'}',
                          style: Theme.of(context).textTheme.bodySmall),
                    ]),
                    const SizedBox(height: 9),
                    Semantics(
                      label:
                          '${category.key}: ${(category.value / summary.entries.length * 100).round()} percent of saved activities',
                      child: LinearProgressIndicator(
                        value: category.value / summary.entries.length,
                        minHeight: 7,
                        borderRadius: BorderRadius.circular(8),
                        color: switch (category.key) {
                          'Strength' => FitCoachColors.primary,
                          'Cardio' => FitCoachColors.teal,
                          'Flexibility' => FitCoachColors.silver,
                          _ => FitCoachColors.success,
                        },
                      ),
                    ),
                  ]),
                ),
            ],
          )),
        ],
        const SizedBox(height: 16),
        FcCard(
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FcHeading('Your heaviest weights',
                subtitle: 'Best saved weight for each exercise · all time'),
            if (stats.personalRecords.isEmpty)
              const Text('Your first weighted exercise will start this list.'),
            for (final record in stats.personalRecords.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(children: [
                  const FcIconTile(Icons.fitness_center, size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Text(record.key,
                          style: const TextStyle(fontWeight: FontWeight.w600))),
                  const SizedBox(width: 8),
                  Text('${record.value.toStringAsFixed(1)} kg',
                      style: const TextStyle(color: FitCoachColors.highlight)),
                ]),
              ),
          ],
        )),
        const SizedBox(height: 16),
        FcCard(
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FcHeading('Your next step',
                subtitle: 'Ask your coach to review all your saved workouts'),
            if (stats.sessions < 3)
              Text(
                  'Log ${3 - stats.sessions} more ${3 - stats.sessions == 1 ? 'activity' : 'activities'} to unlock a coach review.')
            else
              FcPrimaryButton(
                label: generating
                    ? 'Reviewing your training…'
                    : 'Review my progress',
                icon: Icons.auto_awesome,
                loading: generating,
                onPressed: _generateAdaptive,
              ),
            if (state.adaptiveReport != null) ...[
              const SizedBox(height: 20),
              _reportPart('How you’re doing',
                  state.adaptiveReport!['progress_analysis']),
              _reportPart('What to focus on',
                  state.adaptiveReport!['adaptive_recommendations']),
              _reportPart('Your next steps',
                  state.adaptiveReport!['next_week_targets']),
            ],
          ],
        )),
        if (state.workouts.isNotEmpty) ...[
          const SizedBox(height: 16),
          ProgressStrengthCard(summary: summary, allTime: stats),
        ],
      ],
    );
  }

  Widget _activityChart(BuildContext context, TrainingSummary summary) {
    final daysInMonth =
        DateTime(summary.start.year, summary.start.month + 1, 0).day;
    final labels = switch (period) {
      TrainingPeriod.week => ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
      TrainingPeriod.month => [
          '1–7',
          '8–14',
          '15–21',
          '22–28',
          if (daysInMonth > 28) '29–$daysInMonth'
        ],
      TrainingPeriod.year => [
          'Jan',
          'Feb',
          'Mar',
          'Apr',
          'May',
          'Jun',
          'Jul',
          'Aug',
          'Sep',
          'Oct',
          'Nov',
          'Dec'
        ],
    };
    // Two rows keep all month names readable on narrow screens. One shared
    // scale ensures equal counts produce equal bar heights in both rows.
    final peak = summary.buckets.fold<int>(1, math.max);
    final groups = period == TrainingPeriod.year ? [0, 6] : [0];
    final barHeight = 120 + MediaQuery.textScalerOf(context).scale(34);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const FcHeading('When you trained',
            subtitle: 'Each bar counts saved exercises and activities'),
        for (final start in groups) ...[
          ActivityBars(
            values: summary.buckets.sublist(start,
                period == TrainingPeriod.year ? start + 6 : labels.length),
            labels: labels.sublist(start,
                period == TrainingPeriod.year ? start + 6 : labels.length),
            height: barHeight,
            showValues: true,
            scaleMax: peak,
          ),
          const SizedBox(height: 12),
        ],
        Text(
            switch (period) {
              TrainingPeriod.week => 'Activities logged each day',
              TrainingPeriod.month => 'Grouped by dates within this month',
              TrainingPeriod.year => 'Activities logged each month',
            },
            style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Widget _reportPart(String title, dynamic value) {
    final text = value is List
        ? value.map((item) => '• $item').join('\n')
        : value?.toString() ?? '';
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: FitCoachColors.textPrimary)),
          const SizedBox(height: 6),
          Text(text),
        ],
      ),
    );
  }

  Future<void> _generateAdaptive() async {
    setState(() => generating = true);
    try {
      await ref.read(fitCoachProvider.notifier).generateAdaptiveReport();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => generating = false);
    }
  }
}

class _SummaryMetric extends StatelessWidget {
  final String value;
  final String label;
  final String description;
  const _SummaryMetric(
      {super.key,
      required this.value,
      required this.label,
      required this.description});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value,
              style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: FitCoachColors.textPrimary)),
          const SizedBox(height: 4),
          Text(label,
              style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: FitCoachColors.textPrimary)),
          const SizedBox(height: 5),
          Text(description, style: Theme.of(context).textTheme.bodySmall),
        ],
      );
}

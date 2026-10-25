import 'package:fl_chart/fl_chart.dart';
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

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});
  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  bool generating = false;
  TrainingPeriod period = TrainingPeriod.week;
  static const _categoryColors = [
    FitCoachColors.primary,
    FitCoachColors.sage,
    FitCoachColors.sand,
    FitCoachColors.textSecondary,
  ];
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fitCoachProvider).requireValue;
    final summary = TrainingSummary.from(state.workouts, period: period);
    final stats = calculateDashboardStats(state.workouts);
    final categories = summary.categories.entries.toList();
    final chronological = [...summary.entries]
      ..sort((a, b) => a.date.compareTo(b.date));
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      children: [
        Text(
          'See your progress.',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 6),
        const Text('Every workout adds up.'),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<TrainingPeriod>(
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
        ),
        const SizedBox(height: 18),
        FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FcHeading(
                'Workout summary',
                subtitle:
                    '${summary.start.day}/${summary.start.month}/${summary.start.year} – today',
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _stat('${summary.trainingDays}', 'Training days'),
                  _stat('${summary.minutes}', 'Min logged'),
                  _stat(summary.volume.toStringAsFixed(0), 'Volume · kg'),
                ],
              ),
              const SizedBox(height: 24),
              ActivityBars(
                values: summary.buckets,
                labels: summary.labels,
                height: 136,
              ),
              const SizedBox(height: 14),
              Text(
                '${summary.entries.length} workout entries in this period',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (summary.entries.isEmpty) ...[
                const SizedBox(height: 10),
                const Text(
                  'Your next workout starts the story. Log one to see it here.',
                ),
                TextButton(
                  onPressed: () =>
                      ref.read(navigationProvider.notifier).goTo(3),
                  child: const Text('Log a workout'),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FcHeading(
                'Training focus',
                subtitle: 'Share of logged entries',
              ),
              if (categories.isEmpty)
                const Text('Your activity breakdown will appear here.')
              else
                Row(
                  children: [
                    SizedBox(
                      width: 120,
                      height: 120,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          PieChart(
                            PieChartData(
                              centerSpaceRadius: 42,
                              sectionsSpace: 3,
                              sections: [
                                for (var i = 0; i < categories.length; i++)
                                  PieChartSectionData(
                                    value: categories[i].value.toDouble(),
                                    color: _categoryColors[
                                        i % _categoryColors.length],
                                    radius: 16,
                                    showTitle: false,
                                  ),
                              ],
                            ),
                          ),
                          Text(
                            '${summary.entries.length}',
                            style: const TextStyle(
                              fontSize: 25,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        children: [
                          for (var i = 0; i < categories.length; i++)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.circle,
                                    size: 9,
                                    color: _categoryColors[
                                        i % _categoryColors.length],
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      categories[i].key,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                  Text(
                                    '${(categories[i].value / summary.entries.length * 100).round()}%',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        if (chronological.isNotEmpty) ...[
          const SizedBox(height: 16),
          FcCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const FcHeading(
                  'Volume over time',
                  subtitle: 'Logged volume per entry · kg',
                ),
                SizedBox(
                  height: 160,
                  child: LineChart(
                    LineChartData(
                      minY: 0,
                      borderData: FlBorderData(show: false),
                      gridData: const FlGridData(show: false),
                      titlesData: const FlTitlesData(show: false),
                      lineBarsData: [
                        LineChartBarData(
                          spots: [
                            for (var i = 0; i < chronological.length; i++)
                              FlSpot(i.toDouble(), chronological[i].volume),
                          ],
                          color: FitCoachColors.peach,
                          barWidth: 3,
                          isCurved: false,
                          dotData: FlDotData(show: chronological.length < 10),
                          belowBarData: BarAreaData(
                            show: true,
                            color:
                                FitCoachColors.primary.withValues(alpha: 0.14),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FcHeading(
                'Personal records',
                subtitle: 'All-time highest logged weight',
              ),
              if (stats.personalRecords.isEmpty)
                const Text(
                  'Log a weighted exercise to record your first best.',
                ),
              for (final record in stats.personalRecords.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      const FcIconTile(Icons.fitness_center, size: 40),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          record.key,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${record.value.toStringAsFixed(1)} kg',
                        style: const TextStyle(color: FitCoachColors.peach),
                      ),
                    ],
                  ),
                ),
              if (state.workouts.isNotEmpty)
                Text(
                  'Most volume: ${stats.topExercise ?? '—'}\nAverage per entry: ${stats.averageVolume.toStringAsFixed(0)} kg',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FcHeading(
                'AI Coach insights',
                subtitle: 'A next step based on your training',
              ),
              if (stats.sessions < 3)
                Text(
                  'Log ${3 - stats.sessions} more workout entries to unlock adaptive analysis.',
                )
              else
                FcPrimaryButton(
                  label: generating
                      ? 'Reviewing your training…'
                      : 'Generate adaptive update',
                  icon: Icons.auto_awesome,
                  loading: generating,
                  onPressed: _generateAdaptive,
                ),
              if (state.adaptiveReport != null) ...[
                const SizedBox(height: 20),
                _reportPart(
                  'Progress analysis',
                  state.adaptiveReport!['progress_analysis'],
                ),
                _reportPart(
                  'Recommendations',
                  state.adaptiveReport!['adaptive_recommendations'],
                ),
                _reportPart(
                  'Next-week targets',
                  state.adaptiveReport!['next_week_targets'],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _stat(String value, String label) => Expanded(
        child: Column(
          children: [
            FittedBox(
              child: Text(
                value,
                style:
                    const TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 11, color: FitCoachColors.textMuted),
            ),
          ],
        ),
      );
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
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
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

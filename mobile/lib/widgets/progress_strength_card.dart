import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/training_summary.dart';
import '../core/utils/workout_analytics.dart';
import 'fc_card.dart';
import 'fc_ui.dart';

/// Keeps lifting totals available without crowding the first progress view.
class ProgressStrengthCard extends StatelessWidget {
  final TrainingSummary summary;
  final DashboardStats allTime;

  const ProgressStrengthCard({
    super.key,
    required this.summary,
    required this.allTime,
  });

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final lifting = summary.entries.where((entry) => entry.volume > 0).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    String kg(double value) => value == value.roundToDouble()
        ? localizations.formatDecimal(value.round())
        : value.toStringAsFixed(1);

    return FcCard(
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        key: const PageStorageKey('progress-strength-details'),
        tilePadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
        childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        shape: const Border(),
        collapsedShape: const Border(),
        title: const Text('Lifting details',
            style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: const Text('Total weight and lifting history'),
        children: [
          const Divider(height: 20),
          Align(
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const FcHeading('Total weight lifted',
                    subtitle: 'In the selected date range'),
                Text('${kg(summary.volume)} kg',
                    style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 8),
                const Text('Sets × reps × weight, added across your logs.'),
                const SizedBox(height: 5),
                Text('Example: 3 sets × 10 reps × 20 kg = 600 kg total.',
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 22),
                if (lifting.isEmpty)
                  const Text(
                      'Log a weighted exercise to see your lifting history here.')
                else ...[
                  const FcHeading('Lifting history',
                      subtitle:
                          'Each point is one saved lifting activity. Tap a point for details.'),
                  const Text('Total weight per activity · kg',
                      style: TextStyle(
                          fontSize: 12, color: FitCoachColors.textSecondary)),
                  const SizedBox(height: 14),
                  Semantics(
                    label:
                        'Lifting history. ${lifting.map((entry) => '${entry.exercise}, ${localizations.formatShortMonthDay(entry.date)}, ${kg(entry.volume)} kilograms total').join('. ')}',
                    child: SizedBox(
                      height: 190,
                      child: LineChart(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 200),
                        LineChartData(
                          minX: 0,
                          maxX: math.max(1, lifting.length - 1).toDouble(),
                          minY: 0,
                          maxY: lifting
                                  .map((entry) => entry.volume)
                                  .reduce(math.max) *
                              1.15,
                          borderData: FlBorderData(show: false),
                          gridData: FlGridData(
                            drawVerticalLine: false,
                            getDrawingHorizontalLine: (_) => const FlLine(
                              color: FitCoachColors.border,
                              strokeWidth: 0.5,
                            ),
                          ),
                          titlesData: FlTitlesData(
                            topTitles: const AxisTitles(),
                            rightTitles: const AxisTitles(),
                            leftTitles: AxisTitles(
                              sideTitles: SideTitles(
                                showTitles: true,
                                reservedSize: 50,
                                maxIncluded: false,
                                getTitlesWidget: (value, meta) => Text(
                                  localizations.formatDecimal(value.round()),
                                  style: const TextStyle(
                                      fontSize: 10,
                                      color: FitCoachColors.textMuted),
                                ),
                              ),
                            ),
                            bottomTitles: AxisTitles(
                              sideTitles: SideTitles(
                                showTitles: true,
                                reservedSize: 30,
                                interval: math
                                    .max(1, ((lifting.length - 1) / 2).ceil())
                                    .toDouble(),
                                getTitlesWidget: (value, meta) {
                                  final index = value.round();
                                  if (value != index ||
                                      index < 0 ||
                                      index >= lifting.length) {
                                    return const SizedBox.shrink();
                                  }
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: Text(
                                      localizations.formatShortMonthDay(
                                          lifting[index].date),
                                      style: const TextStyle(
                                          fontSize: 10,
                                          color: FitCoachColors.textMuted),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                          lineTouchData: LineTouchData(
                            touchTooltipData: LineTouchTooltipData(
                              fitInsideHorizontally: true,
                              fitInsideVertically: true,
                              maxContentWidth: 180,
                              getTooltipColor: (_) =>
                                  FitCoachColors.surfaceHover,
                              getTooltipItems: (spots) => spots.map((spot) {
                                final entry = lifting[spot.x.round()];
                                return LineTooltipItem(
                                  '${entry.exercise}\n${localizations.formatShortMonthDay(entry.date)}\n${kg(entry.volume)} kg total',
                                  const TextStyle(
                                      color: FitCoachColors.textPrimary,
                                      fontSize: 12),
                                );
                              }).toList(),
                            ),
                          ),
                          lineBarsData: [
                            LineChartBarData(
                              spots: [
                                for (var i = 0; i < lifting.length; i++)
                                  FlSpot(i.toDouble(), lifting[i].volume),
                              ],
                              color: FitCoachColors.primary,
                              barWidth: 3,
                              isCurved: false,
                              dotData: const FlDotData(show: true),
                              belowBarData: BarAreaData(
                                show: true,
                                color: FitCoachColors.primary
                                    .withValues(alpha: 0.08),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Text(
                      'Totals change with the exercise, sets and reps. Compare similar workouts when looking for changes.',
                      style: Theme.of(context).textTheme.bodySmall),
                ],
                if (allTime.volume > 0) ...[
                  const Divider(height: 28),
                  const FcHeading('Across all dates'),
                  Text(
                      'Most total weight logged: ${allTime.topExercise ?? '—'}'),
                  const SizedBox(height: 6),
                  Text(
                      'Average total per saved activity: ${kg(allTime.averageVolume)} kg'),
                  const SizedBox(height: 4),
                  Text('This average includes activities with no added weight.',
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

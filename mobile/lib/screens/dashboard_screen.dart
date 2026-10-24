import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/workout_analytics.dart';
import '../state/fitcoach_controller.dart';
import '../widgets/fc_card.dart';

class DashboardScreen
    extends ConsumerStatefulWidget {
  const DashboardScreen({
    super.key,
  });

  @override
  ConsumerState<DashboardScreen>
      createState() =>
          _DashboardScreenState();
}

class _DashboardScreenState
    extends ConsumerState<DashboardScreen> {

  bool generating = false;

  @override
  Widget build(BuildContext context) {
    final state =
        ref.watch(fitCoachProvider)
            .requireValue;

    final workouts =
        state.workouts;

    final stats =
        calculateDashboardStats(
      workouts,
    );

    if (workouts.isEmpty) {
      return const Center(
        child:
            Text(
          'Log a workout to unlock your dashboard.',
        ),
      );
    }

    return ListView(
      padding:
          const EdgeInsets.all(20),

      children: [
        Text(
          'Dashboard',
          style: Theme.of(context)
              .textTheme
              .headlineMedium
              ?.copyWith(
                fontWeight:
                    FontWeight.w800,
              ),
        ),

        const SizedBox(height: 18),

        Wrap(
          spacing: 10,
          runSpacing: 10,

          children: [
            _stat(
              'Sessions',
              '${stats.sessions}',
            ),

            _stat(
              'Volume',
              '${stats.volume.toStringAsFixed(0)} kg',
            ),

            _stat(
              'Avg / Session',
              '${stats.averageVolume.toStringAsFixed(0)} kg',
            ),

            _stat(
              'Best Exercise',
              stats.topExercise ??
                  '—',
            ),

            _stat(
              'PRs',
              '${stats.personalRecords.length}',
            ),
          ],
        ),

        const SizedBox(height: 24),

        FcCard(
          child: Column(
            crossAxisAlignment:
                CrossAxisAlignment.start,

            children: [
              const Text(
                'Volume Over Time',
                style:
                    TextStyle(
                  fontWeight:
                      FontWeight.w700,
                ),
              ),

              const SizedBox(height: 20),

              SizedBox(
                height: 220,

                child: LineChart(
                  LineChartData(
                    borderData:
                        FlBorderData(
                      show: false,
                    ),

                    gridData:
                        const FlGridData(
                      show: true,
                    ),

                    titlesData:
                        const FlTitlesData(
                      leftTitles:
                          AxisTitles(
                        sideTitles:
                            SideTitles(
                          showTitles:
                              true,
                          reservedSize:
                              45,
                        ),
                      ),

                      rightTitles:
                          AxisTitles(
                        sideTitles:
                            SideTitles(
                          showTitles:
                              false,
                        ),
                      ),

                      topTitles:
                          AxisTitles(
                        sideTitles:
                            SideTitles(
                          showTitles:
                              false,
                        ),
                      ),

                      bottomTitles:
                          AxisTitles(
                        sideTitles:
                            SideTitles(
                          showTitles:
                              false,
                        ),
                      ),
                    ),

                    lineBarsData: [
                      LineChartBarData(
                        isCurved: true,

                        barWidth: 3,

                        color:
                            FitCoachColors
                                .green,

                        spots: [
                          for (int i = 0;
                              i <
                                  workouts
                                      .length;
                              i++)
                            FlSpot(
                              i.toDouble(),
                              workouts[
                                      workouts
                                              .length -
                                          1 -
                                          i]
                                  .volume,
                            ),
                        ],

                        dotData:
                            const FlDotData(
                          show: false,
                        ),

                        belowBarData:
                            BarAreaData(
                          show: true,

                          color:
                              FitCoachColors
                                  .green
                                  .withValues(
                            alpha: 0.08,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        FcCard(
          child: Column(
            children: [
              const Text(
                'Training Split',
                style:
                    TextStyle(
                  fontWeight:
                      FontWeight.w700,
                ),
              ),

              const SizedBox(height: 20),

              SizedBox(
                height: 220,

                child: PieChart(
                  PieChartData(
                    centerSpaceRadius: 45,

                    sections:
                        stats.categories
                            .entries
                            .map(
                              (entry) =>
                                  PieChartSectionData(
                                title:
                                    '${entry.key}\n${entry.value}',

                                value:
                                    entry.value
                                        .toDouble(),

                                radius: 70,
                              ),
                            )
                            .toList(),
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 20),

        FcCard(
          child: Column(
            crossAxisAlignment:
                CrossAxisAlignment.start,

            children: [
              const Text(
                'AI Adaptive Recommendation',
                style:
                    TextStyle(
                  fontWeight:
                      FontWeight.w700,
                ),
              ),

              const SizedBox(height: 12),

              if (stats.sessions < 3)
                Text(
                  '🔒 Log ${3 - stats.sessions} more session${3 - stats.sessions == 1 ? '' : 's'} to unlock adaptive analysis.',
                )
              else
                FilledButton.icon(
                  onPressed:
                      generating
                          ? null
                          : _generateAdaptive,

                  icon: const Icon(
                    Icons.auto_awesome,
                  ),

                  label:
                      const Text(
                    'Generate Adaptive Update',
                  ),
                ),

              if (state
                      .adaptiveReport !=
                  null) ...[
                const SizedBox(
                  height: 16,
                ),

                _reportPart(
                  '📊 Progress Analysis',
                  state.adaptiveReport![
                          'progress_analysis']
                      ?.toString(),
                ),

                _reportPart(
                  '🎯 Adaptive Recommendations',
                  _formatList(
                    state.adaptiveReport![
                        'adaptive_recommendations'],
                  ),
                ),

                _reportPart(
                  '📅 Next Week Targets',
                  _formatList(
                    state.adaptiveReport![
                        'next_week_targets'],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _stat(
    String title,
    String value,
  ) {
    return SizedBox(
      width: 155,

      child: FcCard(
        child: Column(
          crossAxisAlignment:
              CrossAxisAlignment.start,

          children: [
            Text(
              title.toUpperCase(),

              style:
                  const TextStyle(
                fontSize: 9,
                color:
                    FitCoachColors
                        .textMuted,
              ),
            ),

            const SizedBox(height: 8),

            Text(
              value,

              style:
                  const TextStyle(
                fontSize: 18,
                fontWeight:
                    FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _reportPart(
    String title,
    String? text,
  ) {
    if (text == null ||
        text.isEmpty) {
      return const SizedBox();
    }

    return Padding(
      padding:
          const EdgeInsets.only(
        bottom: 14,
      ),

      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.start,

        children: [
          Text(
            title,

            style:
                const TextStyle(
              fontWeight:
                  FontWeight.w700,
            ),
          ),

          const SizedBox(height: 6),

          Text(text),
        ],
      ),
    );
  }

  String _formatList(
    dynamic value,
  ) {
    if (value is List) {
      return value
          .map(
            (item) => '• $item',
          )
          .join('\n');
    }

    return value?.toString() ??
        '';
  }

  Future<void>
      _generateAdaptive() async {
    setState(() {
      generating = true;
    });

    try {
      await ref
          .read(
            fitCoachProvider.notifier,
          )
          .generateAdaptiveReport();
    } finally {
      if (mounted) {
        setState(() {
          generating = false;
        });
      }
    }
  }
}
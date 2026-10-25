import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

class ActivityBars extends StatelessWidget {
  final List<int> values;
  final List<String> labels;
  final double height;
  final bool showValues;
  final int? scaleMax;
  const ActivityBars({
    super.key,
    required this.values,
    required this.labels,
    this.height = 80,
    this.showValues = false,
    this.scaleMax,
  });
  @override
  Widget build(BuildContext context) {
    final peak = math.max(1, scaleMax ?? values.fold<int>(1, math.max));
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < values.length; i++)
            Expanded(
              child: Semantics(
                label: '${labels[i]}: ${values[i]} activities logged',
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Column(
                    children: [
                      if (showValues) ...[
                        Text('${values[i]}',
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 6),
                      ],
                      Expanded(
                        child: LayoutBuilder(
                            builder: (context, constraints) => Align(
                                  alignment: Alignment.bottomCenter,
                                  child: Container(
                                    width: 26,
                                    height: math.max(
                                      3,
                                      constraints.maxHeight * values[i] / peak,
                                    ),
                                    decoration: BoxDecoration(
                                      gradient: values[i] == 0
                                          ? null
                                          : FitCoachColors.primaryGradient,
                                      color: values[i] == 0
                                          ? FitCoachColors.border
                                          : null,
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                  ),
                                )),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        labels[i],
                        style: const TextStyle(
                          fontSize: 10,
                          color: FitCoachColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

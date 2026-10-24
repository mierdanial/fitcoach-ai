import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

class ActivityBars extends StatelessWidget {
  final List<int> values;
  final List<String> labels;
  final double height;
  const ActivityBars({
    super.key,
    required this.values,
    required this.labels,
    this.height = 80,
  });
  @override
  Widget build(BuildContext context) {
    final peak = values.fold<int>(1, math.max);
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < values.length; i++)
            Expanded(
              child: Semantics(
                label: '${labels[i]}: ${values[i]} workout entries',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Column(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            width: 26,
                            height: math.max(
                              3,
                              (height - 22) * values[i] / peak,
                            ),
                            decoration: BoxDecoration(
                              gradient: values[i] == 0
                                  ? null
                                  : FitCoachColors.primaryGradient,
                              color:
                                  values[i] == 0 ? FitCoachColors.border : null,
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                        ),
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

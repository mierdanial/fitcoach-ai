import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

class FcCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;

  const FcCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,

      padding: padding,

      decoration: BoxDecoration(
        color: FitCoachColors.surface,

        borderRadius:
            BorderRadius.circular(16),

        border: Border.all(
          color: FitCoachColors.border,
        ),
      ),

      child: child,
    );
  }
}
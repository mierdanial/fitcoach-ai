import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

/// White surface with a hairline border: the one card style in the app.
class FcCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;
  const FcCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(FcSpace.lg),
    this.onTap,
    this.color,
    this.borderColor,
  });
  @override
  Widget build(BuildContext context) => Material(
        color: color ?? FitCoachColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FcRadius.lg),
          side: BorderSide(color: borderColor ?? FitCoachColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          hoverColor: FitCoachColors.surfaceMuted.withValues(alpha: 0.6),
          child: SizedBox(
            width: double.infinity,
            child: Padding(padding: padding, child: child),
          ),
        ),
      );
}

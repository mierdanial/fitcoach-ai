import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

class FcBackground extends StatelessWidget {
  final Widget child;
  const FcBackground({super.key, required this.child});
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: FitCoachColors.background,
        child: child,
      );
}

/// Section heading with an optional description and text action.
class FcHeading extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  const FcHeading(
    this.title, {
    super.key,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: FcSpace.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 15)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 13)),
                  ],
                ],
              ),
            ),
            if (onAction != null)
              TextButton(
                style: TextButton.styleFrom(
                    minimumSize: const Size(44, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                onPressed: onAction,
                child: Text(actionLabel ?? 'View all'),
              ),
          ],
        ),
      );
}

/// The one primary action of a view: solid blue, full width where placed,
/// with a loading state. [icon] is shown before the label when given.
class FcPrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  const FcPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
  });
  @override
  Widget build(BuildContext context) => FilledButton(
        onPressed: loading ? null : onPressed,
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 38),
          disabledBackgroundColor:
              loading ? FitCoachColors.primary.withValues(alpha: 0.7) : FitCoachColors.surfaceMuted,
          disabledForegroundColor: loading ? Colors.white : FitCoachColors.textDisabled,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (loading) ...[
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              ),
              const SizedBox(width: 10),
            ] else if (icon != null) ...[
              Icon(icon, size: 18),
              const SizedBox(width: 8),
            ],
            Flexible(child: Text(label, textAlign: TextAlign.center)),
          ],
        ),
      );
}

class FcIconTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  const FcIconTile(
    this.icon, {
    super.key,
    this.color = FitCoachColors.accent,
    this.size = 36,
  });
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: FitCoachColors.tintOf(color),
          borderRadius: BorderRadius.circular(size >= 40 ? FcRadius.lg : FcRadius.md),
        ),
        child: Icon(icon, color: color, size: size * 0.5),
      );
}

class FcBrandMark extends StatelessWidget {
  final double size;
  const FcBrandMark({super.key, this.size = 88});
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Image.asset(
          'assets/branding/coach_ring.png',
          width: size,
          height: size,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
        ),
      );
}

class FcProgressRing extends StatelessWidget {
  final double value;
  final String label;
  final String caption;
  final double size;
  const FcProgressRing({
    super.key,
    required this.value,
    required this.label,
    required this.caption,
    this.size = 92,
  });
  @override
  Widget build(BuildContext context) => Semantics(
        label: '$label $caption',
        child: ExcludeSemantics(
          child: SizedBox(
            width: size,
            height: size,
            child: CustomPaint(
              painter: _RingPainter(value.clamp(0, 1)),
              child: Center(
                child: Padding(
                    padding: const EdgeInsets.all(17),
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SizedBox(
                          width: size - 34,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FittedBox(
                                child: Text(
                                  label,
                                  style: Theme.of(context).textTheme.displaySmall,
                                ),
                              ),
                              Text(
                                caption,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
                              ),
                            ],
                          ),
                        ))),
              ),
            ),
          ),
        ),
      );
}

class _RingPainter extends CustomPainter {
  final double value;
  _RingPainter(this.value);
  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(7);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      paint..color = FitCoachColors.surfaceMuted,
    );
    if (value > 0) {
      paint.color = FitCoachColors.primary;
      canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * value, false, paint);
    }
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) => value != oldDelegate.value;
}

/// Bundled vector illustration with no asset or network dependency.
class FcDumbbell extends StatelessWidget {
  final double height;
  const FcDumbbell({super.key, this.height = 160});
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: SizedBox(
          height: height,
          width: height * 1.4,
          child: CustomPaint(painter: _DumbbellPainter()),
        ),
      );
}

class _DumbbellPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.width / 220, size.height / 160);
    canvas.drawOval(
      const Rect.fromLTWH(-92, 40, 184, 32),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.3)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
    );
    canvas.rotate(-0.35);
    void piece(Rect rect, List<Color> colors, double radius) {
      final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
      canvas.drawRRect(
        rrect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
          ).createShader(rect),
      );
      canvas.drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = FitCoachColors.highlight.withValues(alpha: 0.45),
      );
    }

    piece(
        const Rect.fromLTWH(-75, -10, 150, 20),
        [
          FitCoachColors.highlight,
          const Color(0xFF71839B),
          const Color(0xFF303B4D),
        ],
        7);
    for (final side in [-1, 1]) {
      piece(
          Rect.fromLTWH(side < 0 ? -79 : 37, -51, 42, 102),
          [
            FitCoachColors.highlight,
            const Color(0xFF5A6B83),
            const Color(0xFF252E3C),
            const Color(0xFF526F97),
          ],
          17);
      piece(
          Rect.fromLTWH(side < 0 ? -93 : 69, -39, 24, 78),
          [
            FitCoachColors.silver,
            const Color(0xFF4E5F75),
            const Color(0xFF738AA8),
          ],
          11);
      piece(
          Rect.fromLTWH(side < 0 ? -101 : 88, -12, 13, 24),
          [
            FitCoachColors.highlight,
            const Color(0xFF64768F),
          ],
          6);
    }
  }

  @override
  bool shouldRepaint(_DumbbellPainter oldDelegate) => false;
}

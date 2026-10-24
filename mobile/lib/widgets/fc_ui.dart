import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

class FcBackground extends StatelessWidget {
  final Widget child;
  const FcBackground({super.key, required this.child});
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(-0.9, -1.1),
            radius: 1.5,
            colors: [
              Color(0xFF203C86),
              Color(0xFF101E49),
              FitCoachColors.background,
            ],
            stops: [0, 0.38, 1],
          ),
        ),
        child: child,
      );
}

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
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  if (subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(subtitle!,
                        style: Theme.of(context).textTheme.bodySmall),
                  ],
                ],
              ),
            ),
            if (onAction != null)
              TextButton(
                style: TextButton.styleFrom(
                    minimumSize: const Size(48, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                onPressed: onAction,
                child: Text(actionLabel ?? 'View all'),
              ),
          ],
        ),
      );
}

class FcPrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData icon;
  final bool loading;
  const FcPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon = Icons.arrow_forward_rounded,
    this.loading = false,
  });
  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onPressed == null && !loading ? 0.5 : 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: FitCoachColors.primaryGradient,
            borderRadius: BorderRadius.circular(17),
            border:
                Border.all(color: FitCoachColors.cyan.withValues(alpha: 0.65)),
            boxShadow: [
              BoxShadow(
                color: FitCoachColors.blue.withValues(alpha: 0.22),
                blurRadius: 22,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: FilledButton(
            onPressed: loading ? null : onPressed,
            style: FilledButton.styleFrom(
              backgroundColor: Colors.transparent,
              disabledBackgroundColor: Colors.transparent,
              shadowColor: Colors.transparent,
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.white,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (loading) ...[
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Flexible(child: Text(label, textAlign: TextAlign.center)),
                if (!loading) ...[
                  const SizedBox(width: 12),
                  Icon(icon, size: 22)
                ],
              ],
            ),
          ),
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
    this.color = FitCoachColors.purple,
    this.size = 48,
  });
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              color.withValues(alpha: 0.3),
              color.withValues(alpha: 0.08)
            ],
          ),
          borderRadius: BorderRadius.circular(size * 0.3),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Icon(icon, color: color, size: size * 0.48),
      );
}

class FcBrandMark extends StatelessWidget {
  final double size;
  const FcBrandMark({super.key, this.size = 88});
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            gradient: FitCoachColors.primaryGradient,
            borderRadius: BorderRadius.circular(size * 0.3),
            border:
                Border.all(color: FitCoachColors.cyan.withValues(alpha: 0.7)),
            boxShadow: [
              BoxShadow(
                color: FitCoachColors.blue.withValues(alpha: 0.35),
                blurRadius: size * 0.5,
              ),
            ],
          ),
          child:
              Icon(Icons.bolt_rounded, color: Colors.white, size: size * 0.8),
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
    this.size = 112,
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
                                  style: const TextStyle(
                                    fontSize: 27,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Text(
                                caption,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: FitCoachColors.textSecondary,
                                ),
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
      ..strokeWidth = 11
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      paint..color = const Color(0xFF2C3D77),
    );
    if (value > 0) {
      paint.shader = const SweepGradient(
        colors: [
          FitCoachColors.cyan,
          FitCoachColors.blue,
          FitCoachColors.purple,
        ],
        transform: GradientRotation(-math.pi / 2),
      ).createShader(rect);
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
        ..color = FitCoachColors.purple.withValues(alpha: 0.22)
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
          ..color = FitCoachColors.cyan.withValues(alpha: 0.65),
      );
    }

    piece(
        const Rect.fromLTWH(-75, -10, 150, 20),
        [
          FitCoachColors.cyan,
          const Color(0xFF6775DF),
          const Color(0xFF222A73),
        ],
        7);
    for (final side in [-1, 1]) {
      piece(
          Rect.fromLTWH(side < 0 ? -79 : 37, -51, 42, 102),
          [
            FitCoachColors.cyan,
            const Color(0xFF4661E0),
            const Color(0xFF171C5E),
            FitCoachColors.purple,
          ],
          17);
      piece(
          Rect.fromLTWH(side < 0 ? -93 : 69, -39, 24, 78),
          [
            const Color(0xFF80AAFF),
            const Color(0xFF272B91),
            FitCoachColors.purple,
          ],
          11);
      piece(
          Rect.fromLTWH(side < 0 ? -101 : 88, -12, 13, 24),
          [
            FitCoachColors.cyan,
            const Color(0xFF3843AF),
          ],
          6);
    }
  }

  @override
  bool shouldRepaint(_DumbbellPainter oldDelegate) => false;
}

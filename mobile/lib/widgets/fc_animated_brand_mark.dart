import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

/// Animates the approved SVG's ring and coach dot without rotating its tile.
class FcAnimatedBrandMark extends StatefulWidget {
  final double size;
  final bool animate;

  const FcAnimatedBrandMark({super.key, this.size = 144, this.animate = true});

  @override
  State<FcAnimatedBrandMark> createState() => _FcAnimatedBrandMarkState();
}

class _FcAnimatedBrandMarkState extends State<FcAnimatedBrandMark>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _motion;
  bool _reduceMotion = false;
  bool _tickerEnabled = true;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    _motion = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _syncMotion();
  }

  @override
  void didUpdateWidget(FcAnimatedBrandMark oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncMotion();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncMotion();
  }

  void _syncMotion() {
    if (widget.animate && !_reduceMotion && _tickerEnabled && _foreground) {
      if (!_motion.isAnimating) _motion.repeat();
    } else {
      _motion.stop();
      if (_reduceMotion || !widget.animate) _motion.value = 0;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: RepaintBoundary(
          child: SizedBox.square(
            dimension: widget.size,
            child: CustomPaint(painter: _CoachRingPainter(_motion)),
          ),
        ),
      );
}

class _CoachRingPainter extends CustomPainter {
  final Animation<double> motion;

  _CoachRingPainter(this.motion) : super(repaint: motion);

  @override
  void paint(Canvas canvas, Size size) {
    // Coordinates match assets/branding/coach_ring.svg (528 × 528).
    canvas.save();
    canvas.scale(size.width / 528, size.height / 528);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 528, 528),
        const Radius.circular(120),
      ),
      Paint()..color = FitCoachColors.logoOrange,
    );

    final angle = motion.value * math.pi * 2;
    canvas.translate(264, 264);
    canvas.save();
    canvas.rotate(angle);
    canvas.drawArc(
      const Rect.fromLTWH(-132, -132, 264, 264),
      215 * math.pi / 180,
      -267 * math.pi / 180,
      false,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 58
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      const Offset(101.1179, -84.8480),
      34,
      Paint()..color = FitCoachColors.logoInk,
    );
    canvas.restore();

    // A small, gentle pulse keeps the central sparkle anchored in place.
    final pulse = 1 + 0.08 * math.sin(angle);
    canvas.scale(pulse);
    final sparkle = Path()
      ..moveTo(0, -42)
      ..cubicTo(0, -11, -11, 0, -42, 0)
      ..cubicTo(-11, 0, 0, 11, 0, 42)
      ..cubicTo(0, 11, 11, 0, 42, 0)
      ..cubicTo(11, 0, 0, -11, 0, -42)
      ..close();
    canvas.drawPath(sparkle, Paint()..color = Colors.white);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CoachRingPainter oldDelegate) =>
      oldDelegate.motion != motion;
}

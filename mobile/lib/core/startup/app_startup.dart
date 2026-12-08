import 'package:flutter/material.dart';

import '../../screens/startup_screen.dart';
import '../theme/app_theme.dart';
import 'startup_ready.dart';

/// Initializes services, then holds one cover until [StartupReady] reports that
/// the destination has rendered. The cover fades over the already-built app.
class AppStartup extends StatefulWidget {
  final Future<void> Function() initialize;
  final Widget child;

  const AppStartup({super.key, required this.initialize, required this.child});

  @override
  State<AppStartup> createState() => _AppStartupState();
}

class _AppStartupState extends State<AppStartup>
    with SingleTickerProviderStateMixin {
  late final AnimationController _transition;
  late final Animation<double> _coverOpacity;
  bool _initialized = false;
  bool _failed = false;
  bool _destinationReady = false;
  bool _revealing = false;
  bool _finished = false;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _transition = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _finished = true);
        }
      });
    _coverOpacity = ReverseAnimation(
      _transition.drive(CurveTween(curve: Curves.easeInOutCubic)),
    );
    _initialize();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _revealIfReady();
  }

  bool _onDestinationReady(StartupReadyNotification notification) {
    if (!_destinationReady) {
      _destinationReady = true;
      _revealIfReady();
    }
    return true;
  }

  void _revealIfReady() {
    if (!_initialized || !_destinationReady || _finished) {
      return;
    }
    if (_reduceMotion) {
      _transition.value = 1;
    } else if (!_revealing) {
      _revealing = true;
      _transition.forward();
    }
  }

  Future<void> _initialize() async {
    try {
      await widget.initialize();
      if (mounted) setState(() => _initialized = true);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _retry() {
    if (!_failed) return;
    setState(() => _failed = false);
    _initialize();
  }

  @override
  void dispose() {
    _transition.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: FitCoachColors.background,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_initialized)
              NotificationListener<StartupReadyNotification>(
                onNotification: _onDestinationReady,
                child: IgnorePointer(
                  key: const ValueKey('startup-destination'),
                  ignoring: !_finished,
                  child: ExcludeSemantics(
                    excluding: !_finished,
                    child: TickerMode(enabled: _finished, child: widget.child),
                  ),
                ),
              ),
            if (!_finished)
              FadeTransition(
                key: const ValueKey('startup-cover'),
                opacity: _coverOpacity,
                child: StartupScreen(
                  status: _failed
                      ? 'CoachRing couldn’t start. Please try again.'
                      : 'Getting your coach ready…',
                  onRetry: _failed ? _retry : null,
                ),
              ),
          ],
        ),
      );
}

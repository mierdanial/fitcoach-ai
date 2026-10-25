import 'dart:async';

import 'package:flutter/material.dart';

import '../../screens/startup_screen.dart';

/// Keeps startup visible while initialization gates Firebase consumers.
class AppStartup extends StatefulWidget {
  final Future<void> Function() initialize;
  final Widget child;

  const AppStartup({
    super.key,
    required this.initialize,
    required this.child,
  });

  @override
  State<AppStartup> createState() => _AppStartupState();
}

class _AppStartupState extends State<AppStartup> {
  Timer? _introTimer;
  bool _introStarted = false;
  bool _introFinished = false;
  bool _initialized = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _introTimer?.cancel();
      _introFinished = true;
    } else if (!_introStarted && !_introFinished) {
      _introStarted = true;
      // A brief first-launch introduction, concurrent with real initialization.
      _introTimer = Timer(const Duration(milliseconds: 1200), () {
        if (mounted) setState(() => _introFinished = true);
      });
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
    _introTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        child: _initialized && _introFinished
            ? widget.child
            : StartupScreen(
                status: _failed
                    ? 'FitCoach couldn’t start. Please try again.'
                    : 'Getting your coach ready…',
                onRetry: _failed ? _retry : null,
              ),
      );
}

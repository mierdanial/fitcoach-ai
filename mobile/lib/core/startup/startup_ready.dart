import 'package:flutter/widgets.dart';

/// Sent only after a usable destination has completed its first layout/frame.
class StartupReadyNotification extends Notification {
  const StartupReadyNotification();
}

/// Wrap the welcome, verification, app content or a recoverable error view.
/// Loading placeholders must not report readiness.
class StartupReady extends StatefulWidget {
  final Widget child;
  const StartupReady({super.key, required this.child});

  @override
  State<StartupReady> createState() => _StartupReadyState();
}

class _StartupReadyState extends State<StartupReady> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) const StartupReadyNotification().dispatch(context);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../widgets/fc_animated_brand_mark.dart';
import '../widgets/fc_ui.dart';

/// Shared by app initialization, session restoration and local data loading.
class StartupScreen extends StatelessWidget {
  final String status;
  final VoidCallback? onRetry;

  const StartupScreen({
    super.key,
    this.status = 'Getting your coach ready…',
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: FitCoachColors.background,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FcAnimatedBrandMark(animate: onRetry == null),
                    const SizedBox(height: 32),
                    Text.rich(
                      const TextSpan(children: [
                        TextSpan(text: 'FitCoach '),
                        TextSpan(
                          text: 'AI',
                          style: TextStyle(color: FitCoachColors.accent),
                        ),
                      ]),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Keep moving. Keep growing.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: FitCoachColors.textSecondary),
                    ),
                    const SizedBox(height: 36),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        status,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    if (onRetry != null) ...[
                      const SizedBox(height: 20),
                      FcPrimaryButton(
                        label: 'Try again',
                        icon: Icons.refresh_rounded,
                        onPressed: onRetry,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

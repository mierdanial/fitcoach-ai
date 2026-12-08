import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import 'fc_ui.dart';

/// Shared layout for the signed-out screens: brand row, title, subtitle,
/// the form (usually a card) and an optional footer pinned to the bottom.
class AuthFrame extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget child;
  final Widget? footer;
  final VoidCallback? onBack;
  final String backTooltip;

  /// Centres [child] vertically with no title block (used by verify email).
  final bool centered;

  const AuthFrame({
    super.key,
    required this.child,
    this.title = '',
    this.subtitle,
    this.footer,
    this.onBack,
    this.backTooltip = 'Back',
    this.centered = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: FitCoachColors.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxWidth: 440, minHeight: constraints.maxHeight - 24),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: 48,
                        child: Row(
                          children: [
                            if (onBack != null) ...[
                              IconButton(
                                tooltip: backTooltip,
                                onPressed: onBack,
                                icon: const Icon(Icons.arrow_back),
                              ),
                              const SizedBox(width: 4),
                            ],
                            const FcBrandMark(size: 28),
                            const SizedBox(width: 10),
                            Text('CoachRing',
                                style:
                                    theme.titleMedium?.copyWith(fontSize: 15)),
                          ],
                        ),
                      ),
                      if (centered) ...[
                        const Spacer(),
                        child,
                        const Spacer(),
                      ] else ...[
                        const SizedBox(height: 20),
                        if (title.isNotEmpty)
                          Text(title,
                              style:
                                  theme.headlineMedium?.copyWith(fontSize: 22)),
                        if (subtitle != null) ...[
                          const SizedBox(height: 4),
                          Text(subtitle!, style: theme.bodyMedium),
                        ],
                        const SizedBox(height: 18),
                        child,
                        const Spacer(),
                      ],
                      if (footer != null) ...[
                        const SizedBox(height: 16),
                        footer!,
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A form field with its label above it (and an optional link beside the label).
class AuthField extends StatelessWidget {
  final String label;
  final Widget child;
  final Widget? trailing;

  const AuthField(
      {super.key, required this.label, required this.child, this.trailing});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              children: [
                Expanded(
                  child: Text(label,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: FitCoachColors.textPrimary, fontSize: 12.5)),
                ),
                if (trailing != null) trailing!,
              ],
            ),
          ),
          child,
        ],
      );
}

/// "Question? Action" line used at the foot of the auth screens.
class AuthFooterLink extends StatelessWidget {
  final String prompt;
  final String action;
  final VoidCallback? onPressed;

  const AuthFooterLink(
      {super.key, required this.prompt, required this.action, this.onPressed});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
              child:
                  Text(prompt, style: Theme.of(context).textTheme.bodyMedium)),
          TextButton(onPressed: onPressed, child: Text(action)),
        ],
      );
}

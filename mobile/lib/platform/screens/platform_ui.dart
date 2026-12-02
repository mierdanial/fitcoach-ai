import 'package:flutter/material.dart';

import '../../auth/auth_service.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';

/// Page scaffold shared by the platform screens: brand background, centred
/// content and a readable maximum width on tablets and desktop.
class PlatformPage extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final List<Widget>? actions;
  final Widget? drawer;
  final bool showBack;

  const PlatformPage({
    super.key,
    required this.title,
    required this.children,
    this.actions,
    this.drawer,
    this.showBack = false,
  });

  @override
  Widget build(BuildContext context) => FcBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          drawer: drawer,
          appBar: AppBar(
            automaticallyImplyLeading: showBack || drawer != null,
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const FcBrandMark(size: 28),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            actions: actions,
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  children: children,
                ),
              ),
            ),
          ),
        ),
      );
}

/// Centred message with an icon and optional action, for empty and error states.
class PlatformMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  const PlatformMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  });

  @override
  Widget build(BuildContext context) => FcCard(
        padding: const EdgeInsets.all(22),
        child: Column(
          children: [
            FcIconTile(icon),
            const SizedBox(height: 14),
            Text(title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(body,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium),
            if (onAction != null) ...[
              const SizedBox(height: 18),
              FcPrimaryButton(label: actionLabel ?? 'Continue', onPressed: onAction),
            ],
            if (onSecondary != null) ...[
              const SizedBox(height: 8),
              TextButton(onPressed: onSecondary, child: Text(secondaryLabel ?? 'Cancel')),
            ],
          ],
        ),
      );
}

class StatusPill extends StatelessWidget {
  final String label;
  final Color color;

  const StatusPill(this.label, {super.key, this.color = FitCoachColors.accent});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Text(label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color)),
      );
}

void showMessage(BuildContext context, Object message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message.toString())));
}

Future<void> confirmSignOut(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Sign out?'),
      content: const Text('Are you sure you want to sign out of FitCoach AI?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Sign out')),
      ],
    ),
  );
  if (confirmed != true) return;
  try {
    await AuthService().logout();
  } catch (error) {
    if (context.mounted) showMessage(context, 'Unable to sign out. $error');
  }
}

/// Runs an async action with a busy flag and shows any error as a snackbar.
Future<bool> runGuarded(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } catch (error) {
    if (context.mounted) showMessage(context, error);
    return false;
  }
}

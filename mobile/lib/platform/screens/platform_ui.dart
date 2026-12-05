import 'package:flutter/material.dart';

import '../../auth/auth_service.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';
import '../platform_api.dart';
import 'billing_screens.dart' show showPlanIssueDialog;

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

/// Runs an async action and shows any error as a snackbar. When the plan is
/// the problem (a limit, a feature, an inactive subscription) it explains
/// that instead and offers owners a way to upgrade.
Future<bool> runGuarded(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } catch (error) {
    if (!context.mounted) return false;
    if (error is PlatformApiException && error.isPlanIssue) {
      await showPlanIssueDialog(context, error);
    } else {
      showMessage(context, error);
    }
    return false;
  }
}

/// Ask for a line or paragraph of text. Returns null if the user backs out.
/// The dialog owns its text controller, so it is never used after disposal
/// while the dialog animates closed.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  String hint = '',
  String label = '',
  String initial = '',
  String confirm = 'Confirm',
  int maxLength = 500,
  int maxLines = 3,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _TextPromptDialog(
        title: title,
        hint: hint,
        label: label,
        initial: initial,
        confirm: confirm,
        maxLength: maxLength,
        maxLines: maxLines,
      ),
    );

class _TextPromptDialog extends StatefulWidget {
  final String title, hint, label, initial, confirm;
  final int maxLength, maxLines;

  const _TextPromptDialog({
    required this.title,
    required this.hint,
    required this.label,
    required this.initial,
    required this.confirm,
    required this.maxLength,
    required this.maxLines,
  });

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _controller,
          autofocus: true,
          maxLength: widget.maxLength,
          maxLines: widget.maxLines,
          minLines: 1,
          decoration: InputDecoration(
            hintText: widget.hint.isEmpty ? null : widget.hint,
            labelText: widget.label.isEmpty ? null : widget.label,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back')),
          FilledButton(
            onPressed: () => Navigator.pop(context, _controller.text.trim()),
            child: Text(widget.confirm),
          ),
        ],
      );
}

import 'package:flutter/material.dart';

import '../../auth/auth_service.dart';
import '../../core/theme/app_theme.dart';
import '../../ui/adaptive_shell.dart';
import '../../ui/components.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';
import '../platform_api.dart';
import 'billing_screens.dart' show showPlanIssueDialog;

/// Page frame shared by the platform screens.
///
/// Inside an [AdaptiveShell] the shell already shows the title and the
/// navigation, so the page renders only its content (and its actions, right
/// aligned above it). Pushed on its own it gets an app bar and back button.
class PlatformPage extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final List<Widget>? actions;
  final bool showBack;
  final double maxWidth;

  const PlatformPage({
    super.key,
    required this.title,
    required this.children,
    this.actions,
    this.showBack = false,
    this.maxWidth = 760,
  });

  Widget _list(BuildContext context, {required bool embedded}) {
    final pad = FcSpace.page(MediaQuery.sizeOf(context).width);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth + pad * 2),
        child: ListView(
          padding: EdgeInsets.fromLTRB(pad, embedded ? FcSpace.xl : FcSpace.lg, pad, FcSpace.xxl),
          children: [
            if (embedded && actions != null && actions!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: FcSpace.lg),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: FcSpace.sm,
                  runSpacing: FcSpace.sm,
                  children: actions!,
                ),
              ),
            ...children,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (AppShellScope.embedded(context)) return _list(context, embedded: true);
    final root = !showBack && !(ModalRoute.of(context)?.canPop ?? false);
    return Scaffold(
      backgroundColor: FitCoachColors.background,
      appBar: AppBar(
        automaticallyImplyLeading: showBack || !root,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (root) ...[const FcBrandMark(size: 26), const SizedBox(width: 10)],
            Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: actions,
      ),
      body: SafeArea(child: _list(context, embedded: false)),
    );
  }
}

/// Message card for empty and error states. Empty states are centred with a
/// round icon and a primary action; [error] states sit in a red-bordered card
/// with the action as an outlined "Try again" button.
class PlatformMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final bool error;

  const PlatformMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
    this.error = false,
  });

  Widget _error(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return FcCard(
      borderColor: FitCoachColors.danger.withValues(alpha: 0.6),
      padding: const EdgeInsets.all(FcSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: FitCoachColors.danger),
              const SizedBox(width: FcSpace.md),
              Expanded(child: Text(title, style: theme.titleMedium)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 30, top: FcSpace.xs),
            child: Text(body, style: theme.bodyMedium),
          ),
          if (onAction != null || onSecondary != null)
            Padding(
              padding: const EdgeInsets.only(left: 30, top: FcSpace.lg),
              child: Wrap(
                spacing: FcSpace.sm,
                runSpacing: FcSpace.sm,
                children: [
                  if (onAction != null)
                    OutlinedButton(onPressed: onAction, child: Text(actionLabel ?? 'Try again')),
                  if (onSecondary != null)
                    TextButton(onPressed: onSecondary, child: Text(secondaryLabel ?? 'Cancel')),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => error
      ? _error(context)
      : FcCard(
        padding: const EdgeInsets.symmetric(horizontal: FcSpace.xl, vertical: FcSpace.xxl),
        child: Column(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: const BoxDecoration(color: FitCoachColors.surfaceMuted, shape: BoxShape.circle),
              child: Icon(icon, size: 24, color: FitCoachColors.textSecondary),
            ),
            const SizedBox(height: FcSpace.lg),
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
  Widget build(BuildContext context) => StatusBadge(label, color: color);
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
      content: const Text('Are you sure you want to sign out of CoachRing?'),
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

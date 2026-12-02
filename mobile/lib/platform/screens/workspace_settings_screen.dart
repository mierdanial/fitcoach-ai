import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';
import '../platform_controller.dart';
import '../platform_models.dart';
import 'platform_ui.dart';

/// Workspace details, the user's roles here, and the trainer's client code.
class WorkspaceSettingsScreen extends ConsumerStatefulWidget {
  final String workspaceId;

  const WorkspaceSettingsScreen({super.key, required this.workspaceId});

  @override
  ConsumerState<WorkspaceSettingsScreen> createState() => _WorkspaceSettingsScreenState();
}

class _WorkspaceSettingsScreenState extends ConsumerState<WorkspaceSettingsScreen> {
  Future<void> _rename(String current) async {
    final controller = TextEditingController(text: current);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename workspace'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 120,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('Save')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.length < 2 || name == current || !mounted) return;
    final ok = await runGuarded(context, () async {
      await ref.read(platformApiProvider).renameWorkspace(widget.workspaceId, name);
      await ref.read(platformProvider.notifier).refresh();
    });
    if (ok && mounted) showMessage(context, 'Workspace renamed.');
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(platformProvider).value;
    if (me == null) return const SizedBox.shrink();
    final roles = me.rolesIn(widget.workspaceId);
    if (roles.isEmpty) return const SizedBox.shrink();
    final workspace = roles.first;
    final isOwner = roles.any((m) => m.role == 'owner');
    final trainer = roles.where((m) => m.role == 'trainer').firstOrNull;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        const FcHeading('Workspace'),
        FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(workspace.workspaceName,
                        style: Theme.of(context).textTheme.titleLarge),
                  ),
                  if (isOwner)
                    IconButton(
                      tooltip: 'Rename workspace',
                      onPressed: () => _rename(workspace.workspaceName),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(workspace.isGym ? 'Gym workspace' : 'Independent trainer workspace',
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final m in roles) StatusPill(roleLabel(m.role))],
              ),
            ],
          ),
        ),
        if (trainer?.trainerCode != null) ...[
          const SizedBox(height: 16),
          TrainerCodeCard(code: trainer!.trainerCode!),
        ],
        const SizedBox(height: 16),
        FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Signed in as', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 4),
              Text(me.user.displayName, style: Theme.of(context).textTheme.titleSmall),
              Text(me.user.email),
            ],
          ),
        ),
      ],
    );
  }
}

/// Shows a trainer's code for clients to request a connection.
class TrainerCodeCard extends StatelessWidget {
  final String code;

  const TrainerCodeCard({super.key, required this.code});

  @override
  Widget build(BuildContext context) => FcCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Your client code', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Text('Clients enter this in FitCoach to request you as their trainer. '
                'You approve each request.',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SelectableText(
                    formatTrainerCode(code),
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          letterSpacing: 3,
                          color: FitCoachColors.highlight,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                ),
                IconButton(
                  tooltip: 'Copy code',
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: formatTrainerCode(code)));
                    if (context.mounted) showMessage(context, 'Code copied.');
                  },
                  icon: const Icon(Icons.copy_rounded),
                ),
              ],
            ),
          ],
        ),
      );
}

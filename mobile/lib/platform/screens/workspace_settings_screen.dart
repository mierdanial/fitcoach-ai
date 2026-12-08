import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../platform_controller.dart';
import '../platform_models.dart';
import 'availability_screen.dart';
import 'platform_ui.dart';
import '../../ui/components.dart';

/// Workspace details, the user's roles here, and the trainer's client code.
class WorkspaceSettingsScreen extends ConsumerStatefulWidget {
  final String workspaceId;

  const WorkspaceSettingsScreen({super.key, required this.workspaceId});

  @override
  ConsumerState<WorkspaceSettingsScreen> createState() => _WorkspaceSettingsScreenState();
}

class _WorkspaceSettingsScreenState extends ConsumerState<WorkspaceSettingsScreen> {
  Future<void> _rename(String current) async {
    final name = await promptText(context,
        title: 'Rename workspace', label: 'Name', initial: current, confirm: 'Save', maxLength: 120, maxLines: 1);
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

    final pad = FcSpace.page(MediaQuery.sizeOf(context).width);
    return ListView(
      padding: EdgeInsets.fromLTRB(pad, FcSpace.xl, pad, FcSpace.xxl),
      children: [
        const PageIntro(description: 'Workspace details, availability and preferences.'),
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
        if (trainer != null) ...[
          const SizedBox(height: 16),
          FcCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.edit_calendar_outlined),
              title: const Text('My availability'),
              subtitle: const Text('Working hours, session lengths and days off'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => AvailabilityScreen(
                    workspaceId: widget.workspaceId, trainerMemberId: trainer.memberId),
              )),
            ),
          ),
        ],
        if (isOwner) ...[
          const SizedBox(height: 16),
          _TimezoneCard(workspaceId: widget.workspaceId),
        ],
        if (isOwner && workspace.isGym) ...[
          const SizedBox(height: 16),
          _PrivateNotesCard(workspaceId: widget.workspaceId),
        ],
        if (workspace.isGym && roles.any((m) => m.role == 'owner' || m.role == 'manager')) ...[
          const SizedBox(height: 16),
          _BookingSettingCard(workspaceId: widget.workspaceId),
        ],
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
            Text('Clients enter this in CoachRing to request you as their trainer. '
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


/// Gym setting: clients book only their assigned trainer, or any trainer.
class _BookingSettingCard extends ConsumerStatefulWidget {
  final String workspaceId;
  const _BookingSettingCard({required this.workspaceId});

  @override
  ConsumerState<_BookingSettingCard> createState() => _BookingSettingCardState();
}

class _BookingSettingCardState extends ConsumerState<_BookingSettingCard> {
  bool? _value;

  @override
  void initState() {
    super.initState();
    ref.read(platformApiProvider).allowsAnyTrainer(widget.workspaceId).then((v) {
      if (mounted) setState(() => _value = v);
    }, onError: (_) {});
  }

  Future<void> _set(bool value) async {
    final before = _value;
    setState(() => _value = value);
    final ok = await runGuarded(
        context, () => ref.read(platformApiProvider).setBookingSetting(widget.workspaceId, value));
    if (!ok && mounted) setState(() => _value = before);
  }

  @override
  Widget build(BuildContext context) => FcCard(
        padding: EdgeInsets.zero,
        child: SwitchListTile(
          title: const Text('Clients can book any trainer'),
          subtitle: const Text('When off, clients only book with their assigned trainer.'),
          value: _value ?? false,
          onChanged: _value == null ? null : _set,
        ),
      );
}


/// Owner setting: the time zone working hours and bookings are shown in.
class _TimezoneCard extends ConsumerStatefulWidget {
  final String workspaceId;
  const _TimezoneCard({required this.workspaceId});

  @override
  ConsumerState<_TimezoneCard> createState() => _TimezoneCardState();
}

class _TimezoneCardState extends ConsumerState<_TimezoneCard> {
  static const _common = [
    'Asia/Kuala_Lumpur', 'Asia/Singapore', 'Asia/Jakarta', 'Asia/Bangkok', 'Asia/Manila',
    'Asia/Ho_Chi_Minh', 'Asia/Hong_Kong', 'Asia/Dubai', 'Australia/Sydney', 'Europe/London', 'UTC',
  ];
  String? _value;

  @override
  void initState() {
    super.initState();
    ref.read(platformApiProvider).workspaceTimezone(widget.workspaceId).then((v) {
      if (mounted) setState(() => _value = v);
    }, onError: (_) {});
  }

  Future<void> _set(String? zone) async {
    if (zone == null || zone == _value) return;
    final before = _value;
    setState(() => _value = zone);
    final ok = await runGuarded(context, () => ref.read(platformApiProvider).setWorkspaceTimezone(widget.workspaceId, zone));
    if (!mounted) return;
    if (ok) {
      showMessage(context, 'Time zone set to ${zone.replaceAll('_', ' ')}. Working hours keep their local times.');
    } else {
      setState(() => _value = before);
    }
  }

  @override
  Widget build(BuildContext context) => FcCard(
        child: _value == null
            ? const ListTile(title: Text('Time zone'), subtitle: Text('Loading…'))
            : DropdownButtonFormField<String>(
                key: const Key('timezone'),
                initialValue: _value,
                decoration: const InputDecoration(
                  labelText: 'Time zone',
                  helperText: 'Bookings and working hours use this time zone.',
                ),
                items: [
                  for (final z in {..._common, _value!})
                    DropdownMenuItem(value: z, child: Text(z.replaceAll('_', ' '))),
                ],
                onChanged: _set,
              ),
      );
}


/// Gym owner setting: may owners and managers read trainers' private notes?
class _PrivateNotesCard extends ConsumerStatefulWidget {
  final String workspaceId;
  const _PrivateNotesCard({required this.workspaceId});

  @override
  ConsumerState<_PrivateNotesCard> createState() => _PrivateNotesCardState();
}

class _PrivateNotesCardState extends ConsumerState<_PrivateNotesCard> {
  bool? _value;

  @override
  void initState() {
    super.initState();
    ref.read(platformApiProvider).adminsSeePrivateNotes(widget.workspaceId).then((v) {
      if (mounted) setState(() => _value = v);
    }, onError: (_) {});
  }

  Future<void> _set(bool value) async {
    final before = _value;
    setState(() => _value = value);
    final ok = await runGuarded(
        context, () => ref.read(platformApiProvider).setAdminsSeePrivateNotes(widget.workspaceId, value));
    if (!ok && mounted) setState(() => _value = before);
  }

  @override
  Widget build(BuildContext context) => FcCard(
        padding: EdgeInsets.zero,
        child: SwitchListTile(
          title: const Text('Managers can read private session notes'),
          subtitle: const Text('When off, only the trainer who wrote them can read them.'),
          value: _value ?? false,
          onChanged: _value == null ? null : _set,
        ),
      );
}

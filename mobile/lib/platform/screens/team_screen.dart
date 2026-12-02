import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';
import '../platform_controller.dart';
import '../platform_models.dart';
import 'platform_ui.dart';

/// Gym staff management: managers and trainers, staff invitations.
/// Visible to gym owners and managers; the server enforces who may do what.
class TeamScreen extends ConsumerStatefulWidget {
  final String workspaceId;
  final bool isOwner;

  const TeamScreen({super.key, required this.workspaceId, required this.isOwner});

  @override
  ConsumerState<TeamScreen> createState() => _TeamScreenState();
}

class _TeamData {
  final List<WorkspaceMemberInfo> staff;
  final List<InvitationInfo> invitations;
  const _TeamData(this.staff, this.invitations);
}

class _TeamScreenState extends ConsumerState<TeamScreen> {
  late Future<_TeamData> _future = _load();

  Future<_TeamData> _load() async {
    final api = ref.read(platformApiProvider);
    final results = await Future.wait([
      api.members(widget.workspaceId),
      api.workspaceInvitations(widget.workspaceId),
    ]);
    final members = results[0] as List<WorkspaceMemberInfo>;
    final invitations = results[1] as List<InvitationInfo>;
    return _TeamData(
      members.where((m) => m.role != 'client').toList(),
      invitations.where((i) => i.role != 'client').toList(),
    );
  }

  void _reload() => setState(() {
        _future = _load();
      });

  Future<void> _invite() async {
    final sent = await showDialog<bool>(
      context: context,
      builder: (_) => InviteDialog(
        workspaceId: widget.workspaceId,
        roles: [if (widget.isOwner) 'manager', 'trainer'],
        initialRole: 'trainer',
        title: 'Invite staff',
      ),
    );
    if (sent == true) _reload();
  }

  Future<void> _remove(WorkspaceMemberInfo member) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${member.displayName}?'),
        content: Text(member.role == 'trainer'
            ? 'They lose access to this gym. Their clients become unassigned so you can '
                'assign them to another trainer.'
            : 'They lose access to this gym.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ok = await runGuarded(context,
        () => ref.read(platformApiProvider).removeMember(widget.workspaceId, member.memberId));
    if (ok && mounted) {
      showMessage(context, '${member.displayName} was removed.');
      _reload();
    }
  }

  Future<void> _revoke(InvitationInfo invitation) async {
    final ok = await runGuarded(context,
        () => ref.read(platformApiProvider).revokeInvitation(widget.workspaceId, invitation.id));
    if (ok && mounted) _reload();
  }

  bool _canRemove(WorkspaceMemberInfo m) =>
      m.role == 'trainer' || (m.role == 'manager' && widget.isOwner);

  @override
  Widget build(BuildContext context) => FutureBuilder<_TeamData>(
        future: _future,
        builder: (context, snapshot) {
          final children = <Widget>[
            FcHeading('Team',
                subtitle: 'Managers and trainers at this gym.',
                actionLabel: 'Invite',
                onAction: _invite),
          ];
          if (snapshot.connectionState != ConnectionState.done) {
            children.add(const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ));
          } else if (snapshot.hasError) {
            children.add(PlatformMessage(
              icon: Icons.cloud_off_outlined,
              title: 'Could not load your team',
              body: snapshot.error.toString(),
              actionLabel: 'Try again',
              onAction: _reload,
            ));
          } else {
            final data = snapshot.data!;
            for (final role in ['owner', 'manager', 'trainer']) {
              final people = data.staff.where((m) => m.role == role).toList();
              if (people.isEmpty) continue;
              children.add(Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                child: Text('${roleLabel(role)}s (${people.length})',
                    style: Theme.of(context).textTheme.labelLarge),
              ));
              for (final m in people) {
                children.add(Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: FcCard(
                    padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: FitCoachColors.primaryContainer,
                          child: Text(m.displayName.isEmpty ? '?' : m.displayName[0].toUpperCase()),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(m.displayName, style: Theme.of(context).textTheme.titleSmall),
                              Text(m.email, style: Theme.of(context).textTheme.bodySmall),
                            ],
                          ),
                        ),
                        if (_canRemove(m))
                          IconButton(
                            tooltip: 'Remove ${m.displayName}',
                            onPressed: () => _remove(m),
                            icon: const Icon(Icons.person_remove_outlined),
                          ),
                      ],
                    ),
                  ),
                ));
              }
            }
            if (data.invitations.isNotEmpty) {
              children.add(Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                child: Text('Pending invitations (${data.invitations.length})',
                    style: Theme.of(context).textTheme.labelLarge),
              ));
              for (final i in data.invitations) {
                children.add(Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: FcCard(
                    padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                    child: Row(
                      children: [
                        const FcIconTile(Icons.mail_outline, size: 40),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(i.email, style: Theme.of(context).textTheme.titleSmall),
                              Text('${roleLabel(i.role)} · invited by ${i.invitedByName}',
                                  style: Theme.of(context).textTheme.bodySmall),
                            ],
                          ),
                        ),
                        TextButton(onPressed: () => _revoke(i), child: const Text('Revoke')),
                      ],
                    ),
                  ),
                ));
              }
            }
          }
          return RefreshIndicator(
            onRefresh: () async {
              _reload();
              await _future.catchError((_) => const _TeamData([], []));
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              children: children,
            ),
          );
        },
      );
}

/// Invite someone by email. The invitee sees it in the app after signing in
/// with that email. Returns true when an invitation was created.
class InviteDialog extends ConsumerStatefulWidget {
  final String workspaceId;
  final List<String> roles;
  final String initialRole;
  final String title;
  final String? trainerMemberId;
  final String? note;

  const InviteDialog({
    super.key,
    required this.workspaceId,
    required this.roles,
    required this.initialRole,
    required this.title,
    this.trainerMemberId,
    this.note,
  });

  @override
  ConsumerState<InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends ConsumerState<InviteDialog> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  late String _role = widget.initialRole;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(platformApiProvider).invite(widget.workspaceId,
          email: _email.text, role: _role, trainerMemberId: widget.trainerMemberId);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const Key('invite-email'),
                controller: _email,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email address'),
                validator: (value) =>
                    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((value ?? '').trim())
                        ? null
                        : 'Enter a valid email address.',
              ),
              if (widget.roles.length > 1) ...[
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: [
                    for (final role in widget.roles)
                      ButtonSegment(value: role, label: Text(roleLabel(role))),
                  ],
                  selected: {_role},
                  onSelectionChanged: (value) => setState(() => _role = value.first),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                widget.note ??
                    'They will see the invitation in FitCoach after signing in with this email.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: FitCoachColors.danger)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: _busy ? null : _send,
            child: Text(_busy ? 'Sending…' : 'Send invitation'),
          ),
        ],
      );
}

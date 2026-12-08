import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/fc_ui.dart';
import '../platform_controller.dart';
import '../platform_models.dart';
import 'platform_ui.dart';
import '../../ui/app_date.dart';
import '../../ui/components.dart';
import '../../ui/data_table.dart';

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
    final confirmed = await confirmAction(
      context,
      title: 'Remove ${member.displayName}?',
      message: member.role == 'trainer'
          ? 'They lose access to this gym. Their clients become unassigned so you can '
              'assign them to another trainer.'
          : 'They lose access to this gym.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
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

  Widget _person(WorkspaceMemberInfo m) => Row(
        children: [
          InitialsAvatar(m.displayName),
          const SizedBox(width: FcSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(m.displayName,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
                Text(m.email,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      );

  static Color _roleColor(String role) => switch (role) {
        'owner' => FitCoachColors.pending,
        'manager' => FitCoachColors.info,
        _ => FitCoachColors.secondary,
      };

  @override
  Widget build(BuildContext context) => FutureBuilder<_TeamData>(
        future: _future,
        builder: (context, snapshot) {
          final pad = FcSpace.page(MediaQuery.sizeOf(context).width);
          final theme = Theme.of(context).textTheme;
          final children = <Widget>[
            PageIntro(
              description: 'Managers and trainers at this gym.',
              actions: [
                FilledButton.icon(
                  onPressed: _invite,
                  icon: const Icon(Icons.person_add_alt, size: 18),
                  label: const Text('Invite'),
                ),
              ],
            ),
          ];
          if (snapshot.connectionState != ConnectionState.done) {
            children.add(const PageSkeleton(rows: 4));
          } else if (snapshot.hasError) {
            children.add(PlatformMessage(error: true, 
              icon: Icons.cloud_off_outlined,
              title: 'Could not load your team',
              body: snapshot.error.toString(),
              actionLabel: 'Try again',
              onAction: _reload,
            ));
          } else {
            final data = snapshot.data!;
            const order = ['owner', 'manager', 'trainer'];
            final staff = [...data.staff]..sort((a, b) {
                final byRole = order.indexOf(a.role).compareTo(order.indexOf(b.role));
                return byRole != 0 ? byRole : a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
              });
            children.add(AppDataTable<WorkspaceMemberInfo>(
              items: staff,
              searchText: staff.length > 8 ? (m) => '${m.displayName} ${m.email}' : null,
              searchHint: 'Search by name or email',
              filters: [
                for (final role in order.skip(1))
                  if (staff.any((m) => m.role == role)) AppFilter('${roleLabel(role)}s', (m) => m.role == role),
              ],
              trailing: (m) => _canRemove(m)
                  ? IconButton(
                      tooltip: 'Remove ${m.displayName}',
                      onPressed: () => _remove(m),
                      icon: const Icon(Icons.person_remove_outlined, color: FitCoachColors.textMuted),
                    )
                  : const SizedBox.shrink(),
              columns: [
                AppColumn(label: 'Name', flex: 5, cell: _person, sortBy: (m) => m.displayName.toLowerCase()),
                AppColumn(
                  label: 'Role',
                  flex: 2,
                  cell: (m) => StatusBadge(roleLabel(m.role), color: _roleColor(m.role)),
                  sortBy: (m) => order.indexOf(m.role),
                ),
                AppColumn(
                  label: 'Joined',
                  flex: 2,
                  cell: (m) => Text(AppDate.date(m.joinedAt), style: theme.bodyMedium),
                  sortBy: (m) => m.joinedAt,
                ),
              ],
              phoneRow: (m) => Row(children: [
                Expanded(child: _person(m)),
                const SizedBox(width: FcSpace.sm),
                StatusBadge(roleLabel(m.role), color: _roleColor(m.role)),
              ]),
            ));
            if (data.invitations.isNotEmpty) {
              children.add(const SizedBox(height: FcSpace.lg));
              children.add(SectionCard(
                title: 'Pending invitations (${data.invitations.length})',
                padding: const EdgeInsets.fromLTRB(FcSpace.lg, 0, FcSpace.sm, FcSpace.xs),
                child: Column(children: [
                  for (var n = 0; n < data.invitations.length; n++)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: FcSpace.sm),
                      decoration: BoxDecoration(
                        border: n == 0 ? null : const Border(top: BorderSide(color: FitCoachColors.border)),
                      ),
                      child: Row(
                        children: [
                          const FcIconTile(Icons.mail_outline, size: 36),
                          const SizedBox(width: FcSpace.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(data.invitations[n].email, style: theme.titleSmall),
                                Text(
                                    '${roleLabel(data.invitations[n].role)} · invited by ${data.invitations[n].invitedByName}',
                                    style: theme.bodySmall),
                              ],
                            ),
                          ),
                          TextButton(onPressed: () => _revoke(data.invitations[n]), child: const Text('Revoke')),
                        ],
                      ),
                    ),
                ]),
              ));
            }
          }
          return RefreshIndicator(
            onRefresh: () async {
              _reload();
              await _future.catchError((_) => const _TeamData([], []));
            },
            child: ListView(
              padding: EdgeInsets.fromLTRB(pad, FcSpace.xl, pad, FcSpace.xxl),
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
                  showSelectedIcon: false,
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
                    'They will see the invitation in CoachRing after signing in with this email.',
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

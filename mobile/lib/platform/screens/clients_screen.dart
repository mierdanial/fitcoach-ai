import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../platform_controller.dart';
import '../platform_models.dart';
import 'platform_ui.dart';
import 'progress_screens.dart';
import 'team_screen.dart';
import 'workspace_settings_screen.dart';
import '../../ui/app_date.dart';
import '../../ui/components.dart';
import '../../ui/data_table.dart';

/// Clients and connection requests for a workspace.
///
/// Trainers see their own clients and requests; gym owners and managers see
/// everyone and can assign or reassign trainers. The server applies the same
/// rules, so this screen only hides actions the user cannot take.
class ClientsScreen extends ConsumerStatefulWidget {
  final String workspaceId;
  final bool canAssign;
  final bool isGym;
  final String? trainerCode;

  const ClientsScreen({
    super.key,
    required this.workspaceId,
    required this.canAssign,
    required this.isGym,
    this.trainerCode,
  });

  @override
  ConsumerState<ClientsScreen> createState() => _ClientsScreenState();
}

class _ClientsData {
  final List<ClientInfo> clients;
  final List<ConnectionRequestInfo> requests;
  final List<WorkspaceMemberInfo> trainers;
  const _ClientsData(this.clients, this.requests, this.trainers);
}

class _ClientsScreenState extends ConsumerState<ClientsScreen> {
  late Future<_ClientsData> _future = _load();
  String? _busyRequest;

  Future<_ClientsData> _load() async {
    final api = ref.read(platformApiProvider);
    final results = await Future.wait<Object>([
      api.clients(widget.workspaceId),
      api.workspaceRequests(widget.workspaceId),
      if (widget.canAssign) api.members(widget.workspaceId, role: 'trainer'),
    ]);
    return _ClientsData(
      results[0] as List<ClientInfo>,
      results[1] as List<ConnectionRequestInfo>,
      widget.canAssign ? results[2] as List<WorkspaceMemberInfo> : const [],
    );
  }

  void _reload() => setState(() {
        _future = _load();
      });

  Future<void> _decide(ConnectionRequestInfo request, bool approve) async {
    setState(() => _busyRequest = request.id);
    final ok = await runGuarded(
      context,
      () => ref
          .read(platformApiProvider)
          .decideRequest(widget.workspaceId, request.id, approve: approve),
    );
    if (!mounted) return;
    setState(() => _busyRequest = null);
    if (ok) {
      showMessage(
          context,
          approve
              ? '${request.clientName} is now your client.'
              : 'Request declined.');
      _reload();
    }
  }

  Future<void> _invite() async {
    final sent = await showDialog<bool>(
      context: context,
      builder: (_) => InviteDialog(
        workspaceId: widget.workspaceId,
        roles: const ['client'],
        initialRole: 'client',
        title: 'Invite a client',
        note: widget.canAssign
            ? 'They join unassigned; choose their trainer once they accept.'
            : 'They become your client when they accept in CoachRing.',
      ),
    );
    if (sent == true && mounted) showMessage(context, 'Invitation sent.');
  }

  Future<void> _assign(
      ClientInfo client, List<WorkspaceMemberInfo> trainers) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Text('Trainer for ${client.displayName}',
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            for (final t in trainers)
              ListTile(
                leading: Icon(
                  t.memberId == client.trainerMemberId
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: FitCoachColors.accent,
                ),
                title: Text(t.displayName),
                subtitle: Text(t.email),
                selected: t.memberId == client.trainerMemberId,
                onTap: () => Navigator.pop(context, t.memberId),
              ),
            if (client.trainerMemberId != null)
              ListTile(
                leading: const Icon(Icons.person_off_outlined),
                title: const Text('Unassign'),
                onTap: () => Navigator.pop(context, ''),
              ),
          ],
        ),
      ),
    );
    if (choice == null || choice == client.trainerMemberId || !mounted) return;
    final ok = await runGuarded(
      context,
      () => ref.read(platformApiProvider).setClientTrainer(
          widget.workspaceId, client.memberId, choice.isEmpty ? null : choice),
    );
    if (ok && mounted) _reload();
  }

  Widget _requestRow(ConnectionRequestInfo r, {required bool first}) {
    final theme = Theme.of(context).textTheme;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(r.clientName, style: theme.titleSmall),
        Text(r.clientEmail, style: theme.bodySmall),
        if (widget.canAssign) Text('Requested trainer: ${r.trainerName}', style: theme.bodySmall),
        if (r.message.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('"${r.message}"', style: theme.bodyMedium?.copyWith(fontStyle: FontStyle.italic)),
        ],
      ],
    );
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OutlinedButton(
          onPressed: _busyRequest == null ? () => _decide(r, false) : null,
          child: const Text('Decline'),
        ),
        const SizedBox(width: FcSpace.sm),
        FilledButton.icon(
          onPressed: _busyRequest == null ? () => _decide(r, true) : null,
          icon: _busyRequest == r.id
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.check, size: 18),
          label: const Text('Approve'),
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: FcSpace.md),
      decoration: BoxDecoration(
        border: first ? null : const Border(top: BorderSide(color: FitCoachColors.border)),
      ),
      child: LayoutBuilder(
        builder: (context, c) => c.maxWidth < 520
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    InitialsAvatar(r.clientName),
                    const SizedBox(width: FcSpace.md),
                    Expanded(child: details),
                  ]),
                  const SizedBox(height: FcSpace.md),
                  Align(alignment: Alignment.centerRight, child: buttons),
                ],
              )
            : Row(children: [
                InitialsAvatar(r.clientName),
                const SizedBox(width: FcSpace.md),
                Expanded(child: details),
                const SizedBox(width: FcSpace.md),
                buttons,
              ]),
      ),
    );
  }

  Widget _clientMenu(ClientInfo c, List<WorkspaceMemberInfo> trainers) =>
      PopupMenuButton<String>(
        tooltip: 'Actions for ${c.displayName}',
        icon: const Icon(Icons.more_vert, color: FitCoachColors.textMuted),
        onSelected: (action) => switch (action) {
          'progress' => _openProgress(c),
          'assign' => _assign(c, trainers),
          'release' => _release(c),
          _ => _remove(c),
        },
        itemBuilder: (_) => [
          if (_coaches(c))
            const PopupMenuItem(value: 'progress', child: Text('View progress')),
          if (widget.canAssign && trainers.isNotEmpty)
            const PopupMenuItem(value: 'assign', child: Text('Change trainer')),
          if (widget.isGym && !widget.canAssign)
            const PopupMenuItem(
                value: 'release', child: Text('Release client')),
          if (widget.canAssign || !widget.isGym)
            PopupMenuItem(
              value: 'remove',
              child: Text(widget.isGym ? 'Remove from gym' : 'Remove client'),
            ),
        ],
      );

  /// Progress is private to the client and their own trainer, so gym
  /// owners and managers only get it for clients they coach themselves.
  bool _coaches(ClientInfo c) {
    if (!widget.canAssign) return true; // trainers only see their own clients
    return c.trainerMemberId != null && _myMemberIds.contains(c.trainerMemberId);
  }

  Set<String> _myMemberIds = const {};

  Future<void> _openProgress(ClientInfo c) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ClientProgressScreen(
          workspaceId: widget.workspaceId,
          clientMemberId: c.memberId,
          clientName: c.displayName,
          isTrainer: true,
        ),
      ));

  Future<bool> _confirm(String title, String body, String action) =>
      confirmAction(context, title: title, message: body, confirmLabel: action, destructive: true);

  Future<void> _release(ClientInfo c) async {
    final confirmed = await _confirm(
      'Release ${c.displayName}?',
      'You will stop coaching them. They stay at the gym without a trainer until a '
          'manager assigns someone new.',
      'Release',
    );
    if (!confirmed || !mounted) return;
    final ok = await runGuarded(
        context,
        () => ref
            .read(platformApiProvider)
            .releaseClient(widget.workspaceId, c.memberId));
    if (ok && mounted) {
      showMessage(context, '${c.displayName} was released to the gym.');
      _reload();
    }
  }

  Future<void> _remove(ClientInfo c) async {
    final confirmed = await _confirm(
      widget.isGym
          ? 'Remove ${c.displayName} from the gym?'
          : 'Remove ${c.displayName}?',
      widget.isGym
          ? 'They lose access to this gym and their trainer. They can only return through '
              'a new invitation or an approved request.'
          : 'They will no longer be your client. They can only return through a new '
              'invitation or an approved request.',
      'Remove',
    );
    if (!confirmed || !mounted) return;
    final ok = await runGuarded(
        context,
        () => ref
            .read(platformApiProvider)
            .removeMember(widget.workspaceId, c.memberId));
    if (ok && mounted) {
      showMessage(context, '${c.displayName} was removed.');
      _reload();
    }
  }

  VoidCallback? _tapClient(ClientInfo c, List<WorkspaceMemberInfo> trainers) => !widget.canAssign
      ? () => _openProgress(c)
      : trainers.isNotEmpty
          ? () => _assign(c, trainers)
          : null;

  Widget _trainerBadge(ClientInfo c) => StatusBadge(
        c.trainerName ?? 'No trainer yet',
        color: c.trainerName == null ? FitCoachColors.warning : FitCoachColors.secondary,
      );

  Widget _nameCell(ClientInfo c) => Row(
        children: [
          InitialsAvatar(c.displayName),
          const SizedBox(width: FcSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(c.displayName,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
                Text(c.email,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      );

  Widget _clientTable(_ClientsData data) => AppDataTable<ClientInfo>(
        items: data.clients,
        searchText: (c) => '${c.displayName} ${c.email} ${c.trainerName ?? ''}',
        searchHint: widget.canAssign ? 'Search by client, email or trainer' : 'Search by name or email',
        emptyMessage: 'No clients match your search.',
        filters: widget.canAssign
            ? [
                AppFilter('Without trainer', (c) => c.trainerMemberId == null),
                AppFilter('With trainer', (c) => c.trainerMemberId != null),
              ]
            : const [],
        onTap: (c) => _tapClient(c, data.trainers)?.call(),
        trailing: (c) => _clientMenu(c, data.trainers),
        columns: [
          AppColumn(label: 'Client', flex: 5, cell: _nameCell, sortBy: (c) => c.displayName.toLowerCase()),
          if (widget.canAssign)
            AppColumn(
              label: 'Trainer',
              flex: 3,
              cell: _trainerBadge,
              sortBy: (c) => (c.trainerName ?? '').toLowerCase(),
            ),
          AppColumn(
            label: 'Joined',
            flex: 2,
            cell: (c) => Text(AppDate.date(c.joinedAt), style: Theme.of(context).textTheme.bodyMedium),
            sortBy: (c) => c.joinedAt,
          ),
        ],
        phoneRow: (c) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _nameCell(c),
            if (widget.canAssign)
              Padding(padding: const EdgeInsets.only(left: 48, top: 6), child: _trainerBadge(c)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    _myMemberIds = ref
            .watch(platformProvider)
            .value
            ?.rolesIn(widget.workspaceId)
            .map((m) => m.memberId)
            .toSet() ??
        const <String>{};
    return _buildList(context);
  }

  Widget _buildList(BuildContext context) => FutureBuilder<_ClientsData>(
        future: _future,
        builder: (context, snapshot) {
          final pad = FcSpace.page(MediaQuery.sizeOf(context).width);
          final children = <Widget>[
            PageIntro(
              description: widget.canAssign
                  ? 'Everyone training at this gym. Tap a client to choose their trainer.'
                  : 'People you coach. Tap a client to see their progress.',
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
            children.add(const PageSkeleton(rows: 5));
          } else if (snapshot.hasError) {
            children.add(PlatformMessage(error: true, 
              icon: Icons.cloud_off_outlined,
              title: 'Could not load clients',
              body: snapshot.error.toString(),
              actionLabel: 'Try again',
              onAction: _reload,
            ));
          } else {
            final data = snapshot.data!;
            if (data.requests.isNotEmpty) {
              children.add(SectionCard(
                title: 'Requests waiting for approval (${data.requests.length})',
                padding: const EdgeInsets.fromLTRB(FcSpace.lg, 0, FcSpace.lg, FcSpace.xs),
                child: Column(children: [
                  for (var i = 0; i < data.requests.length; i++) _requestRow(data.requests[i], first: i == 0),
                ]),
              ));
              children.add(const SizedBox(height: FcSpace.lg));
            }
            if (data.clients.isEmpty) {
              children.add(PlatformMessage(
                icon: Icons.person_add_alt,
                title: 'No clients yet',
                body: widget.trainerCode != null
                    ? 'Invite clients by email, or share your client code below so they can '
                        'request you.'
                    : 'Invite clients by email. They can also request a trainer with the '
                        'trainer\'s code.',
              ));
            } else {
              final total = data.clients.length;
              final unassigned = data.clients.where((c) => c.trainerMemberId == null).length;
              final count = '$total client${total == 1 ? '' : 's'}';
              children.add(_section(
                  widget.canAssign && unassigned > 0 ? '$count · $unassigned without a trainer' : count));
              children.add(_clientTable(data));
            }
            if (widget.trainerCode != null) {
              children.add(const SizedBox(height: FcSpace.lg));
              children.add(TrainerCodeCard(code: widget.trainerCode!));
            }
          }
          return RefreshIndicator(
            onRefresh: () async {
              _reload();
              await _future.then((_) {}, onError: (_) {});
            },
            child: ListView(
              padding: EdgeInsets.fromLTRB(pad, FcSpace.xl, pad, FcSpace.xxl),
              children: children,
            ),
          );
        },
      );

  Widget _section(String text) => Padding(
        padding: const EdgeInsets.only(bottom: FcSpace.sm),
        child: Text(text, style: Theme.of(context).textTheme.labelLarge),
      );
}

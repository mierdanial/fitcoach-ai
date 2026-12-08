import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';
import '../platform_controller.dart';
import '../platform_models.dart';
import 'platform_ui.dart';
import '../../ui/app_date.dart';
import '../../ui/components.dart';

// ------------------------------------------------------- role selection

class RoleSelectionScreen extends ConsumerStatefulWidget {
  const RoleSelectionScreen({super.key});

  @override
  ConsumerState<RoleSelectionScreen> createState() => _RoleSelectionScreenState();
}

class _RoleSelectionScreenState extends ConsumerState<RoleSelectionScreen> {
  AccountType? _busy;

  static const _options = [
    (AccountType.personalTrainer, Icons.sports_gymnastics, 'I\'m an independent personal trainer',
        'Run your own coaching business: clients, sessions and progress in one place.'),
    (AccountType.gymOwner, Icons.store_mall_directory_outlined, 'I own or run a gym',
        'Create your gym, invite trainers and managers, and see your whole business.'),
    (AccountType.gymStaff, Icons.badge_outlined, 'I work at a gym',
        'Trainers and managers: join the gym that invited you.'),
    (AccountType.client, Icons.person_outline, 'I\'m training for myself',
        'Use your AI coach, and connect with a trainer when you\'re ready.'),
  ];

  Future<void> _choose(AccountType type) async {
    setState(() => _busy = type);
    await runGuarded(context,
        () => ref.read(platformProvider.notifier).setAccountType(type));
    if (mounted) setState(() => _busy = null);
  }

  @override
  Widget build(BuildContext context) => PlatformPage(
        title: 'Welcome',
        actions: [
          IconButton(
            tooltip: 'Sign out',
            onPressed: () => confirmSignOut(context),
            icon: const Icon(Icons.logout),
          ),
        ],
        children: [
          const FcHeading('How will you use CoachRing?',
              subtitle: 'Choose the option that fits you. Trainers and gyms get a business '
                  'workspace; you can still use the AI coach for your own training.'),
          for (final (type, icon, title, body) in _options) ...[
            FcCard(
              onTap: _busy == null ? () => _choose(type) : null,
              child: Row(
                children: [
                  FcIconTile(icon),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: Theme.of(context).textTheme.titleSmall),
                        const SizedBox(height: 4),
                        Text(body, style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_busy == type)
                    const SizedBox(
                        width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  else
                    const Icon(Icons.chevron_right, color: FitCoachColors.textMuted),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
      );
}

// --------------------------------------------------- create workspace

class CreateWorkspaceScreen extends ConsumerStatefulWidget {
  final AccountType accountType;

  const CreateWorkspaceScreen({super.key, required this.accountType});

  @override
  ConsumerState<CreateWorkspaceScreen> createState() => _CreateWorkspaceScreenState();
}

class _CreateWorkspaceScreenState extends ConsumerState<CreateWorkspaceScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  bool _busy = false;

  bool get _isGym => widget.accountType == AccountType.gymOwner;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    await runGuarded(
      context,
      () => ref.read(platformProvider.notifier).createWorkspace(
            type: _isGym ? 'gym' : 'solo',
            name: _name.text.trim(),
          ),
    );
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _changeType() async {
    await runGuarded(
        context, () => ref.read(platformProvider.notifier).setAccountType(AccountType.client));
  }

  @override
  Widget build(BuildContext context) => PlatformPage(
        title: _isGym ? 'Create your gym' : 'Create your workspace',
        actions: [
          IconButton(
            tooltip: 'Sign out',
            onPressed: () => confirmSignOut(context),
            icon: const Icon(Icons.logout),
          ),
        ],
        children: [
          FcHeading(
            _isGym ? 'Set up your gym' : 'Set up your coaching business',
            subtitle: _isGym
                ? 'You\'ll be the owner. Next, invite your managers and trainers.'
                : 'This is your private workspace. Clients you invite only see their own data.',
          ),
          FcCard(
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    key: const Key('workspace-name'),
                    controller: _name,
                    maxLength: 120,
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _create(),
                    decoration: InputDecoration(
                      labelText: _isGym ? 'Gym name' : 'Business name',
                      hintText: _isGym ? 'e.g. Iron House Bangsar' : 'e.g. Sam Strength Coaching',
                    ),
                    validator: (value) => (value ?? '').trim().length < 2
                        ? 'Enter at least 2 characters.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  FcPrimaryButton(
                    label: _isGym ? 'Create gym' : 'Create workspace',
                    loading: _busy,
                    onPressed: _create,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: _busy ? null : _changeType,
            child: const Text('I chose the wrong option'),
          ),
        ],
      );
}

// ------------------------------------------------------- invitations

/// Pending invitations for the signed-in email. Used as the home screen for
/// gym staff who have not joined yet, and from the menu for everyone else.
class InvitationsScreen extends ConsumerStatefulWidget {
  final bool asHome;

  const InvitationsScreen({super.key, this.asHome = false});

  @override
  ConsumerState<InvitationsScreen> createState() => _InvitationsScreenState();
}

class _InvitationsScreenState extends ConsumerState<InvitationsScreen> {
  late Future<List<InvitationInfo>> _future = _load();
  String? _busyId;

  Future<List<InvitationInfo>> _load() => ref.read(platformApiProvider).myInvitations();

  void _reload() => setState(() {
        _future = _load();
      });

  Future<void> _respond(InvitationInfo invitation, bool accept) async {
    setState(() => _busyId = invitation.id);
    final controller = ref.read(platformProvider.notifier);
    final ok = await runGuarded(
      context,
      () => accept
          ? controller.acceptInvitation(invitation.id)
          : controller.declineInvitation(invitation.id),
    );
    if (!mounted) return;
    setState(() => _busyId = null);
    if (ok) {
      showMessage(context,
          accept ? 'You joined ${invitation.workspaceName}.' : 'Invitation declined.');
      if (!widget.asHome && accept && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      } else {
        _reload();
      }
    }
  }

  static Color _roleColor(String role) => switch (role) {
        'manager' => FitCoachColors.info,
        'trainer' => FitCoachColors.secondary,
        'client' => FitCoachColors.primary,
        _ => FitCoachColors.pending,
      };

  String _describe(InvitationInfo i) {
    final role = roleLabel(i.role).toLowerCase();
    final trainer = i.trainerName == null ? '' : ' with ${i.trainerName}';
    return '${i.invitedByName} invited you to join as a $role$trainer.';
  }

  @override
  Widget build(BuildContext context) => PlatformPage(
        title: 'Invitations',
        showBack: !widget.asHome,
        actions: [
          IconButton(tooltip: 'Refresh', onPressed: _reload, icon: const Icon(Icons.refresh)),
          if (widget.asHome)
            IconButton(
              tooltip: 'Sign out',
              onPressed: () => confirmSignOut(context),
              icon: const Icon(Icons.logout),
            ),
        ],
        children: [
          if (widget.asHome)
            const FcHeading('Join your gym',
                subtitle: 'Ask your gym owner or manager to invite the email you signed in '
                    'with. Their invitation will appear here.'),
          FutureBuilder<List<InvitationInfo>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const PageSkeleton(rows: 3);
              }
              if (snapshot.hasError) {
                return PlatformMessage(error: true, 
                  icon: Icons.cloud_off_outlined,
                  title: 'Could not load invitations',
                  body: snapshot.error.toString(),
                  actionLabel: 'Try again',
                  onAction: _reload,
                );
              }
              final invitations = snapshot.data!;
              if (invitations.isEmpty) {
                return PlatformMessage(
                  icon: Icons.mark_email_unread_outlined,
                  title: 'No invitations yet',
                  body: widget.asHome
                      ? 'Nothing has arrived for this email yet. Tap refresh once your gym '
                          'has sent it.'
                      : 'You have no pending invitations.',
                  secondaryLabel: widget.asHome ? 'I chose the wrong option' : null,
                  onSecondary: widget.asHome
                      ? () => runGuarded(
                          context,
                          () => ref
                              .read(platformProvider.notifier)
                              .setAccountType(AccountType.client))
                      : null,
                );
              }
              return Column(
                children: [
                  for (final invitation in invitations) ...[
                    FcCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              InitialsAvatar(invitation.workspaceName, size: 36),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(invitation.workspaceName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context).textTheme.titleMedium),
                                    Text('Expires ${AppDate.date(invitation.expiresAt)}',
                                        style: Theme.of(context).textTheme.bodySmall),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              StatusBadge(roleLabel(invitation.role), color: _roleColor(invitation.role)),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(_describe(invitation), style: Theme.of(context).textTheme.bodyLarge),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: _busyId == null
                                      ? () => _respond(invitation, false)
                                      : null,
                                  child: const Text('Decline'),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: FcPrimaryButton(
                                  label: 'Accept',
                                  loading: _busyId == invitation.id,
                                  onPressed: _busyId == null
                                      ? () => _respond(invitation, true)
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              );
            },
          ),
        ],
      );
}

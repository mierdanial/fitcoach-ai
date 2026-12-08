import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';
import '../platform_controller.dart';
import '../platform_models.dart';
import 'platform_ui.dart';
import '../../ui/components.dart';

/// Client view of their trainers, plus requesting a trainer by code.
class MyCoachingScreen extends ConsumerStatefulWidget {
  const MyCoachingScreen({super.key});

  @override
  ConsumerState<MyCoachingScreen> createState() => _MyCoachingScreenState();
}

class _CoachingData {
  final List<CoachingInfo> trainers;
  final List<ConnectionRequestInfo> requests;
  const _CoachingData(this.trainers, this.requests);
}

class _MyCoachingScreenState extends ConsumerState<MyCoachingScreen> {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController();
  final _message = TextEditingController();
  late Future<_CoachingData> _future = _load();
  bool _sending = false;

  Future<_CoachingData> _load() async {
    final api = ref.read(platformApiProvider);
    final results = await Future.wait<Object>(
        [api.myCoaching(), api.myConnectionRequests()]);
    return _CoachingData(
      results[0] as List<CoachingInfo>,
      results[1] as List<ConnectionRequestInfo>,
    );
  }

  void _reload() => setState(() {
        _future = _load();
      });

  @override
  void dispose() {
    _code.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _sending = true);
    final ok = await runGuarded(
      context,
      () => ref
          .read(platformApiProvider)
          .requestConnection(_code.text, message: _message.text),
    );
    if (!mounted) return;
    setState(() => _sending = false);
    if (ok) {
      _code.clear();
      _message.clear();
      showMessage(
          context, 'Request sent. Your trainer will approve it in CoachRing.');
      _reload();
    }
  }

  Future<void> _leave(CoachingInfo coaching) async {
    final who = coaching.trainerName ?? coaching.workspaceName;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Leave $who?'),
        content: Text(coaching.workspaceType == 'gym'
            ? 'You will leave ${coaching.workspaceName} and your trainer there will no '
                'longer see your details. Your own workouts and AI coach stay with you.'
            : '$who will no longer be your trainer or see your details. Your own '
                'workouts and AI coach stay with you.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Stay')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Leave')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ok = await runGuarded(context, () async {
      await ref.read(platformApiProvider).leaveWorkspace(coaching.workspaceId);
      await ref.read(platformProvider.notifier).refresh();
    });
    if (ok && mounted) {
      showMessage(context, 'You left ${coaching.workspaceName}.');
      _reload();
    }
  }

  Future<void> _cancel(ConnectionRequestInfo request) async {
    final ok = await runGuarded(
        context,
        () =>
            ref.read(platformApiProvider).cancelConnectionRequest(request.id));
    if (ok && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => PlatformPage(
        title: 'My coaching',
        showBack: true,
        actions: [
          IconButton(
              tooltip: 'Refresh',
              onPressed: _reload,
              icon: const Icon(Icons.refresh)),
        ],
        children: [
          FutureBuilder<_CoachingData>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const PageSkeleton(rows: 3);
              }
              if (snapshot.hasError) {
                return PlatformMessage(error: true, 
                  icon: Icons.cloud_off_outlined,
                  title: 'Could not load your coaching',
                  body: snapshot.error.toString(),
                  actionLabel: 'Try again',
                  onAction: _reload,
                );
              }
              final data = snapshot.data!;
              final pending =
                  data.requests.where((r) => r.status == 'pending').toList();
              final recent = data.requests
                  .where((r) => r.status != 'pending')
                  .take(3)
                  .toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const FcHeading('Your trainers'),
                  if (data.trainers.isEmpty)
                    const PlatformMessage(
                      icon: Icons.sports_gymnastics,
                      title: 'No trainer yet',
                      body:
                          'Enter your trainer\'s code below, or accept an invitation from '
                          'your trainer or gym.',
                    ),
                  for (final t in data.trainers) ...[
                    FcCard(
                      child: Row(
                        children: [
                          InitialsAvatar(t.trainerName ?? t.workspaceName, size: 40),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(t.trainerName ?? 'Trainer to be assigned',
                                    style: Theme.of(context).textTheme.titleMedium),
                                if (t.trainerEmail != null)
                                  Text(t.trainerEmail!, style: Theme.of(context).textTheme.bodyMedium),
                                Text(t.workspaceName,
                                    style: Theme.of(context).textTheme.bodySmall),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () => _leave(t),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: FitCoachColors.dangerText,
                              side: const BorderSide(color: FitCoachColors.dangerTint),
                              visualDensity: VisualDensity.compact,
                            ),
                            child: const Text('Leave'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (pending.isNotEmpty || recent.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    const FcHeading('Your requests'),
                    for (final r in [...pending, ...recent]) ...[
                      FcCard(
                        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(r.trainerName,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall),
                                  Text(r.workspaceName,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall),
                                  const SizedBox(height: 6),
                                  StatusPill(
                                    requestStatusLabel(r.status),
                                    color: switch (r.status) {
                                      'approved' => FitCoachColors.success,
                                      'declined' => FitCoachColors.danger,
                                      'pending' => FitCoachColors.warning,
                                      _ => FitCoachColors.textMuted,
                                    },
                                  ),
                                ],
                              ),
                            ),
                            if (r.status == 'pending')
                              TextButton(
                                  onPressed: () => _cancel(r),
                                  child: const Text('Cancel')),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          const FcHeading('Connect with a trainer',
              subtitle: 'Ask your trainer for their 8-character client code.'),
          FcCard(
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    key: const Key('trainer-code'),
                    controller: _code,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                        labelText: 'Trainer code', hintText: 'e.g. ABCD-2345'),
                    validator: (value) {
                      final cleaned = (value ?? '')
                          .toUpperCase()
                          .replaceAll(RegExp(r'[^A-Z0-9]'), '');
                      return cleaned.length == 8
                          ? null
                          : 'Codes have 8 letters and numbers.';
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _message,
                    maxLength: 500,
                    maxLines: 3,
                    minLines: 1,
                    decoration: const InputDecoration(
                        labelText: 'Message (optional)',
                        hintText: 'Your goals, or how they know you'),
                  ),
                  const SizedBox(height: 8),
                  FcPrimaryButton(
                    label: 'Send request',
                    icon: Icons.send_rounded,
                    loading: _sending,
                    onPressed: _send,
                  ),
                ],
              ),
            ),
          ),
        ],
      );
}

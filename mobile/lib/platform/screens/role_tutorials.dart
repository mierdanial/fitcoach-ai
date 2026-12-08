import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../ui/adaptive_shell.dart';
import '../../ui/tutorial.dart';
import '../../widgets/fc_ui.dart';
import '../platform_models.dart';
import 'onboarding_screens.dart';

/// Who a tutorial is for. Each role has its own welcome cards and tour.
enum TutorialRole { gymOwner, gymManager, gymTrainer, soloTrainer, client }

/// The tutorial for a business home, from its kind and the user's roles there.
TutorialRole businessTutorialRole(HomeKind kind, Set<String> roles) => switch (kind) {
      HomeKind.gymAdmin => roles.contains('owner') ? TutorialRole.gymOwner : TutorialRole.gymManager,
      HomeKind.gymTrainer => TutorialRole.gymTrainer,
      _ => TutorialRole.soloTrainer,
    };

String _yourGym(String? name) => name == null || name.isEmpty ? 'your gym' : name;

/// Welcome cards and coach marks for [role]. Shown once per user and role;
/// "Replay tutorial" in the account menu shows it again.
TutorialSpec roleTutorial(TutorialRole role, {required String userId, String? workspaceName}) {
  final key = 'tour:$userId:${role.name}';
  final gym = _yourGym(workspaceName);
  return switch (role) {
    TutorialRole.gymOwner => TutorialSpec(
        key: key,
        cards: [
          TutorialCard(Icons.storefront_outlined, 'Run your gym in one place',
              'See clients, trainers, bookings and billing for $gym.'),
          const TutorialCard(Icons.badge_outlined, 'Build your team', 'Invite managers and trainers by email from Team.'),
          const TutorialCard(Icons.how_to_reg_outlined, 'Match clients with trainers',
              "Approve join requests and choose each client's trainer."),
          const TutorialCard(Icons.notifications_active_outlined, 'Stay on top of the day',
              'Bookings, conflicts and requests show up under Needs attention.'),
        ],
        steps: const [
          TutorialStep(['attention', 'nav-Dashboard'], 'Start here each day',
              'Bookings to answer, clashes and requests show up on your dashboard.'),
          TutorialStep(['nav-Clients'], 'Your clients', 'Invite clients and choose their trainer.'),
          TutorialStep(['nav-more', 'nav-Team'], 'Team, billing and settings', 'Team, Billing and Settings live here.'),
          TutorialStep(['account'], 'Your account', 'Switch workspaces, see invitations or open your own training.'),
        ],
        doneBody: 'Your workspace is ready to use.',
      ),
    TutorialRole.gymManager => TutorialSpec(
        key: key,
        cards: [
          TutorialCard(Icons.manage_accounts_outlined, 'Help run $gym',
              'You can manage clients, trainers and the schedule.'),
          const TutorialCard(Icons.event_note_outlined, 'Answer bookings fast',
              'Accept, decline or move sessions from Schedule.'),
          const TutorialCard(Icons.trending_up, 'See how clients progress',
              'Training records and client progression for the whole gym.'),
        ],
        steps: const [
          TutorialStep(['attention', 'nav-Dashboard'], 'Start here each day',
              'Review pending bookings, clashes and client requests.'),
          TutorialStep(['nav-Schedule'], 'Schedule', 'Accept, decline or move sessions.'),
          TutorialStep(['nav-Clients'], 'Clients', 'Invite clients and assign trainers.'),
          TutorialStep(['nav-more', 'nav-Team'], 'Team and settings', 'Team and Settings live here.'),
        ],
        doneBody: 'Your workspace is ready to use.',
      ),
    TutorialRole.gymTrainer => TutorialSpec(
        key: key,
        cards: [
          TutorialCard(Icons.groups_outlined, 'Your clients, your sessions',
              'Everything you need to coach at $gym.'),
          const TutorialCard(Icons.schedule, 'Set your hours',
              'Add working hours and days off so clients can book you.'),
          const TutorialCard(Icons.fitness_center, 'Record training set by set',
              'Log exercises, reps and weight after each session.'),
          const TutorialCard(Icons.insights_outlined, 'Track progress', 'Measurements, goals and photos for each client.'),
        ],
        steps: const [
          TutorialStep(['trainer-code'], 'Share your code', 'Share this code so clients can request you.'),
          TutorialStep(['nav-Schedule'], 'Your availability', 'Clients only see times inside your hours.'),
          TutorialStep(['nav-Training'], 'Training', 'Record what your clients did after each session.'),
          TutorialStep(['nav-Clients'], 'Clients', 'Tap a client to see their progress.'),
        ],
        doneBody: 'You are ready to coach.',
      ),
    TutorialRole.soloTrainer => TutorialSpec(
        key: key,
        cards: const [
          TutorialCard(Icons.work_outline, 'Your coaching business',
              'Clients, bookings, training and progress in one app.'),
          TutorialCard(Icons.person_add_alt, 'Bring your clients', 'Invite them by email or share your client code.'),
          TutorialCard(Icons.event_available_outlined, 'Let clients book you',
              'Set your hours and session lengths; you approve each booking.'),
          TutorialCard(Icons.credit_card, 'Your plan', 'Start a free trial; clients never pay for CoachRing.'),
        ],
        steps: const [
          TutorialStep(['trainer-code'], 'Share your client code',
              'Send this code to clients so they can connect with your business.'),
          TutorialStep(['nav-Schedule'], 'Schedule', 'Answer booking requests here.'),
          TutorialStep(['nav-Training'], 'Training', 'Log sessions and sets for each client.'),
          TutorialStep(['nav-more', 'nav-Billing'], 'Billing and settings', 'Billing and Settings live here.'),
        ],
        doneBody: 'Your business is ready to use.',
      ),
    TutorialRole.client => TutorialSpec(
        key: key,
        cards: const [
          TutorialCard(Icons.auto_awesome, 'A plan made for you',
              'Fill in your profile and your AI coach builds your training plan.'),
          TutorialCard(Icons.edit_note, 'Log every workout', 'Strength, cardio, flexibility and recovery in a few taps.'),
          TutorialCard(Icons.chat_bubble_outline, 'Ask your coach',
              'Questions about training and recovery, answered from your own data.'),
          TutorialCard(Icons.handshake_outlined, 'Train with a real trainer',
              'Connect with a trainer code, book sessions and track body progress.'),
        ],
        steps: const [
          TutorialStep(['plan-card', 'nav-Home'], "Today's workout", "Today's workout is here."),
          TutorialStep(['nav-AI Coach'], 'AI Coach', 'Chat with your coach anytime.'),
          TutorialStep(['nav-Progress'], 'Progress', 'See your week, month and year.'),
          TutorialStep(['nav-more'], 'More', 'Appointments, sessions, body & goals and your trainers.'),
        ],
        doneBody: 'Your training is ready to go.',
      ),
  };
}

/// Account-menu entry that plays the tutorial again.
ShellMenuEntry replayTutorialEntry(BuildContext context, TutorialSpec spec) => ShellMenuEntry(
      label: 'Replay tutorial',
      icon: Icons.school_outlined,
      onTap: () => runTutorial(context, spec),
    );

// ============================================================ staff waiting

/// Home for gym staff who have not been invited yet. The first time, a short
/// welcome explains what to do; then the invitations list.
class AwaitingInviteHome extends ConsumerStatefulWidget {
  final String userId;
  const AwaitingInviteHome({super.key, required this.userId});

  @override
  ConsumerState<AwaitingInviteHome> createState() => _AwaitingInviteHomeState();
}

class _AwaitingInviteHomeState extends ConsumerState<AwaitingInviteHome> {
  late final Future<bool> _seen = ref.read(tutorialStoreProvider).seen(_key);
  bool _dismissed = false;

  String get _key => 'welcome:${widget.userId}:awaiting_invite';

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
        future: _seen,
        builder: (context, snapshot) {
          if (!snapshot.hasData && !snapshot.hasError) {
            return const ColoredBox(color: FitCoachColors.background);
          }
          if (_dismissed || snapshot.data != false) return const InvitationsScreen(asHome: true);
          return StaffWaitingWelcome(onOk: () {
            ref.read(tutorialStoreProvider).markSeen(_key);
            setState(() => _dismissed = true);
          });
        },
      );
}

class StaffWaitingWelcome extends StatelessWidget {
  final VoidCallback onOk;
  const StaffWaitingWelcome({super.key, required this.onOk});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: FitCoachColors.surface,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, FcSpace.lg, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                const FcBrandMark(size: 28),
                const SizedBox(width: FcSpace.sm),
                Text('CoachRing', style: text.titleMedium),
              ]),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 88,
                          height: 88,
                          decoration: const BoxDecoration(color: FitCoachColors.primaryTint, shape: BoxShape.circle),
                          child: const Icon(Icons.mail_outline, size: 36, color: FitCoachColors.primary),
                        ),
                        const SizedBox(height: 20),
                        Text('Waiting for your gym',
                            textAlign: TextAlign.center,
                            style: text.headlineSmall?.copyWith(fontSize: 22, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 10),
                        Text(
                          'Ask your gym owner or manager to invite the email you signed in with. '
                          'It will appear on the next screen.',
                          textAlign: TextAlign.center,
                          style: text.bodyMedium?.copyWith(color: FitCoachColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: 46,
                child: FcPrimaryButton(key: const ValueKey('staff-welcome-ok'), label: 'OK', onPressed: onOk),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/planned_workout.dart';
import '../state/fitcoach_controller.dart';
import '../state/navigation_controller.dart';
import '../widgets/fc_card.dart';
import '../widgets/fc_ui.dart';
import '../widgets/plan_exercise_log_sheet.dart';

class PlanScreen extends ConsumerStatefulWidget {
  const PlanScreen({super.key});
  @override
  ConsumerState<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends ConsumerState<PlanScreen>
    with WidgetsBindingObserver {
  bool generating = false;
  bool loggingExercise = false;
  String? generationError;
  int selectedDay = 0;
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Refresh "today" after returning to a previously open plan on another day.
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fitCoachProvider).requireValue;
    final profile = state.profile;
    if (profile == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const FcIconTile(Icons.person_outline),
              const SizedBox(height: 16),
              const Text('Your plan starts with your profile.'),
              const SizedBox(height: 16),
              FcPrimaryButton(
                label: 'Set up profile',
                onPressed: () => ref.read(navigationProvider.notifier).goTo(1),
              ),
            ],
          ),
        ),
      );
    }
    final plan = state.plan;
    final days = plan?.weeklyWorkoutPlan ?? [];
    final dayIndex = days.isEmpty ? 0 : selectedDay.clamp(0, days.length - 1);
    final day = days.isEmpty ? null : days[dayIndex];
    final planned = [
      if (day != null)
        for (var i = 0; i < day.exercises.length; i++)
          PlannedWorkout(day: day, dayIndex: dayIndex, exerciseIndex: i),
    ];
    final today = DateTime.now();
    final logged =
        planned.map((item) => item.isLoggedOn(state.workouts, today)).toList();
    final completed = logged.where((value) => value).length;
    final nextExercise = logged.indexOf(false);
    return ListView(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        if (generationError != null) ...[
          FcCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Could not create your plan',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(generationError!),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: generating ? null : _generate,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Try again'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (days.isNotEmpty) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < days.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(days[i].day),
                      selected: dayIndex == i,
                      onSelected: (_) => setState(() => selectedDay = i),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(child: FcDumbbell(height: 160)),
              Text(
                day?.focus ?? 'A plan built\naround you.',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Chip(label: Text(profile.level)),
                  Chip(label: Text('${profile.days} days / week')),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                profile.goals.isEmpty
                    ? 'Training tailored to your profile.'
                    : profile.goals.join(' · '),
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.fitness_center,
                    size: 18,
                    color: FitCoachColors.accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      profile.equipment.isEmpty
                          ? 'No equipment specified'
                          : profile.equipment.join(', '),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
              if (profile.injuries.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  profile.injuries,
                  style: const TextStyle(color: FitCoachColors.warning),
                ),
              ],
              const SizedBox(height: 20),
              if (planned.isNotEmpty) ...[
                Text('$completed of ${planned.length} exercises logged today'),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: completed / planned.length,
                  color: FitCoachColors.success,
                  backgroundColor: FitCoachColors.border,
                  borderRadius: BorderRadius.circular(4),
                  semanticsLabel:
                      '$completed of ${planned.length} exercises logged today',
                ),
                const SizedBox(height: 16),
              ],
              FcPrimaryButton(
                label: plan == null
                    ? (generating ? 'Building your plan…' : 'Generate my plan')
                    : (nextExercise >= 0
                        ? 'Log next exercise'
                        : 'Open workout log'),
                loading: plan == null && generating,
                icon: plan == null
                    ? Icons.auto_awesome
                    : Icons.play_arrow_rounded,
                onPressed: loggingExercise || generating
                    ? null
                    : plan == null
                        ? _generate
                        : nextExercise >= 0
                            ? () => _logExercise(planned[nextExercise])
                            : () =>
                                ref.read(navigationProvider.notifier).goTo(3),
              ),
              if (planned.isNotEmpty && nextExercise >= 0)
                Center(
                  child: TextButton(
                    onPressed: () =>
                        ref.read(navigationProvider.notifier).goTo(3),
                    child: const Text('Open workout log'),
                  ),
                ),
            ],
          ),
        ),
        if (day != null) ...[
          const SizedBox(height: 24),
          FcHeading(
            'Exercises',
            subtitle: '${day.exercises.length} exercises · ${day.day}',
          ),
          if (day.exercises.isEmpty)
            const FcCard(
              child: Text('Recovery day. Follow your recovery protocol below.'),
            ),
          for (var i = 0; i < planned.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _exerciseCard(planned[i], logged[i]),
            ),
        ],
        if (plan != null) ...[
          const SizedBox(height: 16),
          _section(
            'Progressive overload',
            Icons.trending_up,
            _bullets(plan.progressiveOverloadStrategy),
          ),
          _section(
            'Nutrition guide',
            Icons.restaurant_outlined,
            Text(plan.nutritionGuide),
          ),
          _section(
            'Recovery protocol',
            Icons.nights_stay_outlined,
            Text(plan.recoveryProtocol),
          ),
          _section(
            '12-week milestones',
            Icons.flag_outlined,
            Column(
              children: [
                for (final item in plan.milestones)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Week ${item['week']}'),
                    subtitle: Text('${item['target']}'),
                  ),
              ],
            ),
          ),
          _section(
            'Coach notes',
            Icons.auto_awesome,
            _bullets(plan.coachNotes),
          ),
        ],
        if (state.planSources.isNotEmpty)
          _section(
            'Sport-science evidence',
            Icons.menu_book_outlined,
            Column(
              children: [
                for (final source in state.planSources)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      source.source,
                      style: const TextStyle(fontSize: 13),
                    ),
                    subtitle: Text(
                      source.text,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Text(
                      source.score.toStringAsFixed(2),
                      style: const TextStyle(color: FitCoachColors.highlight),
                    ),
                  ),
              ],
            ),
          ),
        if (plan != null) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: generating || loggingExercise ? null : _generate,
            icon: generating
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            label: Text(
              generating ? 'Rebuilding your plan…' : 'Regenerate plan',
            ),
          ),
        ],
      ],
    );
  }

  Widget _exerciseCard(PlannedWorkout planned, bool logged) {
    final exercise = planned.exercise;
    return FcCard(
      key: ValueKey(
          'plan-exercise-${planned.dayIndex}-${planned.exerciseIndex}'),
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExpansionTile(
            key: ValueKey(planned.key),
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 16),
            leading: FcIconTile(
                logged ? Icons.check_rounded : Icons.fitness_center,
                size: 42),
            title: Text(exercise.exercise,
                style:
                    const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
            subtitle: Text('${exercise.sets} sets × ${exercise.reps}',
                style: Theme.of(context).textTheme.bodySmall),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Rest: ${exercise.rest}',
                        style:
                            const TextStyle(color: FitCoachColors.highlight)),
                    if (exercise.coachingCue.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(exercise.coachingCue),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (logged)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.check_circle,
                      color: FitCoachColors.success, size: 20),
                  SizedBox(width: 8),
                  Text('Logged today',
                      style: TextStyle(
                          color: FitCoachColors.success,
                          fontWeight: FontWeight.w600)),
                ],
              ),
            )
          else
            OutlinedButton.icon(
              key: ValueKey(
                  'log-plan-exercise-${planned.dayIndex}-${planned.exerciseIndex}'),
              onPressed: loggingExercise || generating
                  ? null
                  : () => _logExercise(planned),
              icon: const Icon(Icons.add_task_rounded, size: 18),
              label: const Text('Log exercise'),
            ),
        ],
      ),
    );
  }

  Future<void> _logExercise(PlannedWorkout planned) async {
    if (loggingExercise || generating) return;
    final current = ref.read(fitCoachProvider).requireValue;
    if (planned.isLoggedOn(current.workouts, DateTime.now())) return;
    setState(() => loggingExercise = true);
    try {
      final saved = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        isDismissible: false,
        enableDrag: false,
        backgroundColor: FitCoachColors.surface,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: (_) => PlanExerciseLogSheet(
          planned: planned,
          onSave: (workout) async {
            final latest = ref.read(fitCoachProvider).requireValue;
            if (!identical(latest.plan, current.plan)) {
              throw StateError('The active plan changed.');
            }
            if (planned.isLoggedOn(latest.workouts, workout.date)) return;
            await ref.read(fitCoachProvider.notifier).addWorkout(workout);
          },
        ),
      );
      if (saved == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('${planned.exercise.exercise} logged for today.'),
        ));
      }
    } finally {
      if (mounted) setState(() => loggingExercise = false);
    }
  }

  Widget _bullets(List<String> values) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final value in values)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text('• $value'),
            ),
        ],
      );
  Widget _section(String title, IconData icon, Widget content) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: FcCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            leading: Icon(icon, color: FitCoachColors.accent, size: 22),
            title: Text(
              title,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Align(alignment: Alignment.centerLeft, child: content),
              ),
            ],
          ),
        ),
      );
  Future<void> _generate() async {
    if (generating) return;
    setState(() {
      generating = true;
      generationError = null;
    });
    try {
      await ref.read(fitCoachProvider.notifier).generatePlan();
    } catch (error) {
      if (mounted) {
        setState(() => generationError = '$error');
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            0,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Could not create your plan. See the details above.'),
        ));
      }
    } finally {
      if (mounted) setState(() => generating = false);
    }
  }
}

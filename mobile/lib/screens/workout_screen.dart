import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/workout_analytics.dart';
import '../models/workout_entry.dart';
import '../state/fitcoach_controller.dart';
import '../widgets/fc_card.dart';
import '../widgets/fc_ui.dart';
import '../core/theme/app_theme.dart';

class WorkoutScreen extends ConsumerWidget {
  const WorkoutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(fitCoachProvider).requireValue;

    final overload = calculateOverload(state.workouts);

    return DefaultTabController(
      length: 5,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Row(
              children: [
                const FcIconTile(Icons.fitness_center, size: 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Make it count.',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        '${state.workouts.length} activities saved in your workout history',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Strength'),
              Tab(text: 'Cardio'),
              Tab(text: 'Flexibility'),
              Tab(text: 'Recovery'),
              Tab(text: 'History'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _StrengthForm(ref),
                _CardioForm(ref),
                _TimedForm(
                  ref: ref,
                  category: 'Flexibility',
                  title: 'Flexibility Session',
                  hint: 'Full body stretch',
                ),
                _TimedForm(
                  ref: ref,
                  category: 'Recovery',
                  title: 'Recovery Activity',
                  hint: 'Active recovery walk',
                ),
                Column(
                  children: [
                    if (overload.isNotEmpty)
                      SizedBox(
                        height: 110,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.all(12),
                          children: [
                            for (final result in overload)
                              Padding(
                                padding: const EdgeInsets.only(right: 10),
                                child: SizedBox(
                                  width: 230,
                                  child: FcCard(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          result.exercise,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          '${result.status} · ${result.difference >= 0 ? '+' : ''}${result.difference.toStringAsFixed(0)} kg',
                                          style: const TextStyle(
                                            color: FitCoachColors.highlight,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: _WorkoutHistory(
                        workouts: state.workouts,
                        onDelete: (id) => ref
                            .read(fitCoachProvider.notifier)
                            .deleteWorkout(id),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StrengthForm extends StatefulWidget {
  final WidgetRef ref;

  const _StrengthForm(this.ref);

  @override
  State<_StrengthForm> createState() => _StrengthFormState();
}

class _StrengthFormState extends State<_StrengthForm> {
  final exercise = TextEditingController();

  final notes = TextEditingController();

  int sets = 3;
  int reps = 10;
  double weight = 0;

  static const quick = [
    'Bench Press',
    'Squat',
    'Deadlift',
    'Overhead Press',
    'Pull-ups',
    'Rows',
    'Lunges',
    'Dips',
  ];

  @override
  void dispose() {
    exercise.dispose();
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
        Wrap(
          spacing: 6,
          children: quick
              .map(
                (item) => ActionChip(
                  label: Text(item),
                  onPressed: () {
                    exercise.text = item;
                  },
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: exercise,
          decoration: const InputDecoration(labelText: 'Exercise Name'),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                initialValue: '3',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Sets'),
                onChanged: (value) {
                  sets = int.tryParse(value) ?? 3;
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextFormField(
                initialValue: '10',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Reps'),
                onChanged: (value) {
                  reps = int.tryParse(value) ?? 10;
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextFormField(
                initialValue: '0',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Weight kg'),
                onChanged: (value) {
                  weight = double.tryParse(value) ?? 0;
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: notes,
          decoration: const InputDecoration(labelText: 'Notes'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () async {
            if (exercise.text.trim().isEmpty) {
              return;
            }

            await widget.ref.read(fitCoachProvider.notifier).addWorkout(
                  WorkoutEntry(
                    date: DateTime.now(),
                    exercise: exercise.text.trim(),
                    category: 'Strength',
                    sets: sets,
                    reps: reps,
                    weight: weight,
                    volume: sets * reps * weight,
                    notes: notes.text.trim(),
                  ),
                );

            if (!mounted) return;
            exercise.clear();
            notes.clear();
          },
          child: const Text('Log Strength Session'),
        ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CardioForm extends StatefulWidget {
  final WidgetRef ref;

  const _CardioForm(this.ref);

  @override
  State<_CardioForm> createState() => _CardioFormState();
}

class _CardioFormState extends State<_CardioForm> {
  final exercise = TextEditingController(text: 'Running');

  final notes = TextEditingController();

  int duration = 30;
  double distance = 0;

  @override
  void dispose() {
    exercise.dispose();
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
        TextField(
          controller: exercise,
          decoration: const InputDecoration(labelText: 'Cardio Activity'),
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: '30',
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Duration (min)'),
          onChanged: (value) {
            duration = int.tryParse(value) ?? 0;
          },
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: '0',
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Distance (km)'),
          onChanged: (value) {
            distance = double.tryParse(value) ?? 0;
          },
        ),
        const SizedBox(height: 12),
        TextField(
          controller: notes,
          decoration: const InputDecoration(labelText: 'Pace / Notes'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () async {
            await widget.ref.read(fitCoachProvider.notifier).addWorkout(
                  WorkoutEntry(
                    date: DateTime.now(),
                    exercise: exercise.text,
                    category: 'Cardio',
                    duration: duration,
                    distance: distance,
                    notes: notes.text,
                  ),
                );
          },
          child: const Text('Log Cardio Session'),
        ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TimedForm extends StatefulWidget {
  final WidgetRef ref;
  final String category;
  final String title;
  final String hint;

  const _TimedForm({
    required this.ref,
    required this.category,
    required this.title,
    required this.hint,
  });

  @override
  State<_TimedForm> createState() => _TimedFormState();
}

class _TimedFormState extends State<_TimedForm> {
  final activity = TextEditingController();

  final notes = TextEditingController();

  int duration = 20;

  @override
  void dispose() {
    activity.dispose();
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
        TextField(
          controller: activity,
          decoration: InputDecoration(
            labelText: widget.title,
            hintText: widget.hint,
          ),
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: '20',
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Duration (min)'),
          onChanged: (value) {
            duration = int.tryParse(value) ?? 0;
          },
        ),
        const SizedBox(height: 12),
        TextField(
          controller: notes,
          decoration: const InputDecoration(labelText: 'Notes'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () async {
            if (activity.text.trim().isEmpty) {
              return;
            }

            await widget.ref.read(fitCoachProvider.notifier).addWorkout(
                  WorkoutEntry(
                    date: DateTime.now(),
                    exercise: activity.text.trim(),
                    category: widget.category,
                    duration: duration,
                    notes: notes.text,
                  ),
                );
          },
          child: Text('Log ${widget.category}'),
        ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WorkoutHistory extends StatelessWidget {
  final List<WorkoutEntry> workouts;
  final Future<void> Function(int id) onDelete;

  const _WorkoutHistory({required this.workouts, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    if (workouts.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FcIconTile(Icons.history, size: 64),
              SizedBox(height: 18),
              Text('Your training story starts here.'),
              SizedBox(height: 6),
              Text(
                'Log your first workout in one of the activity tabs.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      itemCount: workouts.length,
      itemBuilder: (context, index) {
        final workout = workouts[index];

        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: FcCard(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: ListTile(
              leading: FcIconTile(
                  switch (workout.category) {
                    'Strength' => Icons.fitness_center,
                    'Cardio' => Icons.directions_run,
                    'Flexibility' => Icons.self_improvement,
                    _ => Icons.nights_stay_outlined,
                  },
                  size: 38),
              title: Text(workout.exercise),
              subtitle: Text(
                workout.category == 'Strength'
                    ? '${workout.sets}×${workout.reps} @ ${workout.weight}kg · ${workout.volume.toStringAsFixed(0)}kg volume'
                    : '${workout.duration} min'
                        '${workout.distance > 0 ? ' · ${workout.distance}km' : ''}',
              ),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed:
                    workout.id == null ? null : () => onDelete(workout.id!),
              ),
            ),
          ),
        );
      },
    );
  }
}

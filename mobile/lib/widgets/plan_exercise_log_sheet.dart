import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/planned_workout.dart';
import '../models/workout_entry.dart';
import 'fc_ui.dart';

class PlanExerciseLogSheet extends StatefulWidget {
  const PlanExerciseLogSheet({
    super.key,
    required this.planned,
    required this.onSave,
  });

  final PlannedWorkout planned;
  final Future<void> Function(WorkoutEntry) onSave;

  @override
  State<PlanExerciseLogSheet> createState() => _PlanExerciseLogSheetState();
}

class _PlanExerciseLogSheetState extends State<PlanExerciseLogSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _sets;
  late final TextEditingController _reps;
  late final TextEditingController _minutes;
  final _weight = TextEditingController();
  late bool _timed;
  String? _timedCategory;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _sets = TextEditingController(
        text: widget.planned.suggestedSets?.toString() ?? '');
    _reps = TextEditingController(
        text: widget.planned.suggestedReps?.toString() ?? '');
    _minutes = TextEditingController(
        text: widget.planned.suggestedMinutes?.toString() ?? '');
    _timed = widget.planned.isTimed;
  }

  @override
  void dispose() {
    _sets.dispose();
    _reps.dispose();
    _minutes.dispose();
    _weight.dispose();
    super.dispose();
  }

  String? _positiveInteger(String? text) {
    final value = int.tryParse(text?.trim() ?? '');
    return value != null && value > 0 ? null : 'Enter a whole number above 0.';
  }

  String? _validWeight(String? text) {
    final value = double.tryParse((text ?? '').trim().replaceAll(',', '.'));
    return value != null && value.isFinite && value >= 0
        ? null
        : 'Enter a weight of 0 kg or more.';
  }

  @override
  Widget build(BuildContext context) {
    final exercise = widget.planned.exercise;
    return PopScope(
      canPop: !_saving,
      child: SafeArea(
        top: false,
        child: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                          child: Text('Log exercise',
                              style: Theme.of(context).textTheme.titleLarge)),
                      IconButton(
                        tooltip: 'Cancel exercise log',
                        onPressed: _saving
                            ? null
                            : () => Navigator.of(context).pop(false),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  Text(exercise.exercise,
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  Text(
                      '${widget.planned.day.day} · ${exercise.sets} sets × ${exercise.reps}',
                      style: const TextStyle(color: FitCoachColors.highlight)),
                  const SizedBox(height: 8),
                  const Text(
                      'Confirm what you completed. This saves one exercise to today’s workout log.'),
                  const SizedBox(height: 20),
                  TextFormField(
                    key: const ValueKey('plan-log-sets'),
                    controller: _sets,
                    enabled: !_saving,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                        labelText: 'Completed sets',
                        helperText: 'Plan: ${exercise.sets} sets'),
                    validator: _positiveInteger,
                  ),
                  const SizedBox(height: 14),
                  if (!_timed) ...[
                    TextFormField(
                      key: const ValueKey('plan-log-reps'),
                      controller: _reps,
                      enabled: !_saving,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Reps per set',
                        helperText:
                            'Plan: ${exercise.reps}. Confirm your completed reps.',
                        helperMaxLines: 2,
                      ),
                      validator: _positiveInteger,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      key: const ValueKey('plan-log-weight'),
                      controller: _weight,
                      enabled: !_saving,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'Weight (kg)',
                          helperText:
                              'Use 0 for bodyweight or no added weight.'),
                      validator: _validWeight,
                    ),
                  ] else ...[
                    DropdownButtonFormField<String>(
                      key: const ValueKey('plan-log-category'),
                      initialValue: _timedCategory,
                      isExpanded: true,
                      decoration:
                          const InputDecoration(labelText: 'Activity type'),
                      items: const [
                        'Strength',
                        'Cardio',
                        'Flexibility',
                        'Recovery'
                      ]
                          .map((value) => DropdownMenuItem(
                              value: value, child: Text(value)))
                          .toList(),
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _timedCategory = value),
                      validator: (value) =>
                          value == null ? 'Choose the activity type.' : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      key: const ValueKey('plan-log-minutes'),
                      controller: _minutes,
                      enabled: !_saving,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Total duration (min)',
                        helperText:
                            'Completed time across all sets, in whole minutes.',
                        helperMaxLines: 2,
                      ),
                      validator: _positiveInteger,
                    ),
                  ],
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: _saving
                          ? null
                          : () => setState(() => _timed = !_timed),
                      child: Text(_timed
                          ? 'Log repetitions instead'
                          : 'Log duration instead'),
                    ),
                  ),
                  if (_error != null) ...[
                    Text(_error!,
                        style: const TextStyle(color: FitCoachColors.danger)),
                    const SizedBox(height: 12),
                  ],
                  const SizedBox(height: 8),
                  FcPrimaryButton(
                    key: const ValueKey('save-plan-exercise'),
                    label: _saving ? 'Saving exercise…' : 'Save exercise',
                    loading: _saving,
                    icon: Icons.check_rounded,
                    onPressed: _saving ? null : _save,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final sets = int.parse(_sets.text.trim());
    final reps = _timed ? 0 : int.parse(_reps.text.trim());
    final weight =
        _timed ? 0.0 : double.parse(_weight.text.trim().replaceAll(',', '.'));
    final volume = sets.toDouble() * reps * weight;
    if (!volume.isFinite) {
      setState(() => _error =
          'The workout values are too large. Check them and try again.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(WorkoutEntry(
        date: DateTime.now(),
        exercise: widget.planned.exercise.exercise,
        category: _timed ? _timedCategory! : 'Strength',
        sets: sets,
        reps: reps,
        weight: weight,
        volume: volume,
        duration: _timed ? int.parse(_minutes.text.trim()) : 0,
        notes: widget.planned.notes,
        planExerciseKey: widget.planned.key,
      ));
      if (mounted) {
        // Re-enable route popping after the write succeeds.
        setState(() => _saving = false);
        Navigator.of(context).pop(true);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error =
              'Could not save this exercise. Your entries are still here. Try again.';
        });
      }
    }
  }
}

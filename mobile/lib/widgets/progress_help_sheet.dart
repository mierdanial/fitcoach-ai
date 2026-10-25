import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import 'fc_ui.dart';

class ProgressHelpSheet extends StatelessWidget {
  const ProgressHelpSheet({super.key});

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                  child: Text('How to track your progress',
                      style: Theme.of(context).textTheme.titleLarge),
                ),
                IconButton(
                  tooltip: 'Close help',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ]),
              const SizedBox(height: 16),
              _explain(context, '1. Pick a workout',
                  'Open Workouts and choose a day from your plan. Complete an exercise.'),
              _explain(context, '2. Save what you did',
                  'Tap Log exercise. Check your sets and reps, enter the weight, then tap Save exercise. You can also use Log a workout to save a run, stretch or other activity.'),
              _explain(context, '3. Check this page',
                  'Your saved activities appear here automatically. Choose Week, Month or Year to change the dates shown.'),
              const Divider(height: 28),
              Text('What the numbers mean',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 16),
              _explain(context, 'Days trained',
                  'One date with a saved workout counts as one training day.'),
              _explain(context, 'Activities logged',
                  'Each saved exercise or activity counts once. Bench press and squats on the same day = 2 activities and 1 training day.'),
              _explain(context, 'Time logged',
                  'Only the minutes you entered are added up. Logging sets and reps does not automatically track time.'),
              _explain(context, 'Your heaviest weights',
                  'The highest weight you saved for each exercise, across all dates. This is the weight entered in the log.'),
              _explain(context, 'Sets, reps and total weight',
                  'A rep is one repetition of a movement. A set is a group of reps. For example, 3 sets of 10 reps at 20 kg adds up to 600 kg of total weight lifted.'),
              _explain(context, 'Coach review',
                  'Save at least 3 activities to unlock a review. Your coach uses your full training history to suggest what to focus on next.'),
              FcPrimaryButton(
                label: 'Got it',
                icon: Icons.check_rounded,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      );

  Widget _explain(BuildContext context, String title, String description) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: FitCoachColors.textPrimary)),
            const SizedBox(height: 5),
            Text(description, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      );
}

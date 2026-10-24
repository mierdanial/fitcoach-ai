import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/user_profile.dart';
import '../state/fitcoach_controller.dart';
import '../state/navigation_controller.dart';
import '../widgets/fc_card.dart';

class ProfileScreen
    extends ConsumerStatefulWidget {
  const ProfileScreen({
    super.key,
  });

  @override
  ConsumerState<ProfileScreen>
      createState() =>
          _ProfileScreenState();
}

class _ProfileScreenState
    extends ConsumerState<ProfileScreen> {

  final formKey =
      GlobalKey<FormState>();

  final name =
      TextEditingController();

  final age =
      TextEditingController(
        text: '22',
      );

  final weight =
      TextEditingController(
        text: '70',
      );

  final height =
      TextEditingController(
        text: '170',
      );

  final target =
      TextEditingController();

  final injuries =
      TextEditingController();

  bool hydrated = false;

  String gender = 'Male';
  String level = 'Beginner';

  int days = 4;

  final goals = <String>{};
  final equipment = <String>{};
  final diets = <String>{};

  static const goalOptions = [
    'Lose weight',
    'Build muscle',
    'Improve endurance',
    'Increase flexibility',
    'Athletic performance',
    'General health',
    'Stress relief',
  ];

  static const equipmentOptions = [
    'No equipment',
    'Dumbbells',
    'Barbell & plates',
    'Resistance bands',
    'Kettlebells',
    'Pull-up bar',
    'Full gym access',
    'Treadmill',
  ];

  static const dietOptions = [
    'No restrictions',
    'Vegetarian',
    'Vegan',
    'Keto',
    'Halal',
    'Gluten-free',
  ];

  @override
  void dispose() {
    name.dispose();
    age.dispose();
    weight.dispose();
    height.dispose();
    target.dispose();
    injuries.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state =
        ref.watch(fitCoachProvider)
            .requireValue;

    if (!hydrated) {
      final profile =
          state.profile;

      if (profile != null) {
        name.text = profile.name;
        age.text =
            profile.age.toString();
        weight.text =
            profile.weight.toString();
        height.text =
            profile.height.toString();

        target.text =
            profile.target;

        injuries.text =
            profile.injuries;

        gender =
            profile.gender;

        level =
            profile.level;

        days =
            profile.days;

        goals.addAll(
          profile.goals,
        );

        equipment.addAll(
          profile.equipment,
        );

        diets.addAll(
          profile.diet,
        );
      }

      hydrated = true;
    }

    final bmi =
        _currentBmi();

    return Form(
      key: formKey,

      child: ListView(
        padding:
            const EdgeInsets.all(20),

        children: [
          Text(
            'Your Profile',
            style: Theme.of(context)
                .textTheme
                .headlineMedium
                ?.copyWith(
                  fontWeight:
                      FontWeight.w800,
                ),
          ),

          const SizedBox(height: 8),

          const Text(
            'Everything here shapes your personalised plan.',
          ),

          const SizedBox(height: 22),

          FcCard(
            child: Column(
              children: [
                TextFormField(
                  controller: name,

                  decoration:
                      const InputDecoration(
                    labelText: 'Name',
                  ),

                  validator: (value) {
                    if (value == null ||
                        value
                            .trim()
                            .isEmpty) {
                      return 'Enter your name.';
                    }

                    return null;
                  },
                ),

                const SizedBox(height: 12),

                TextFormField(
                  controller: age,

                  keyboardType:
                      TextInputType.number,

                  decoration:
                      const InputDecoration(
                    labelText: 'Age',
                  ),
                ),

                const SizedBox(height: 12),

                TextFormField(
                  controller: weight,

                  keyboardType:
                      TextInputType.number,

                  onChanged: (_) =>
                      setState(() {}),

                  decoration:
                      const InputDecoration(
                    labelText:
                        'Weight (kg)',
                  ),
                ),

                const SizedBox(height: 12),

                TextFormField(
                  controller: height,

                  keyboardType:
                      TextInputType.number,

                  onChanged: (_) =>
                      setState(() {}),

                  decoration:
                      const InputDecoration(
                    labelText:
                        'Height (cm)',
                  ),
                ),

                const SizedBox(height: 14),

                Row(
                  children: [
                    const Text('BMI'),

                    const Spacer(),

                    Text(
                      bmi.toStringAsFixed(1),

                      style:
                          const TextStyle(
                        fontSize: 22,
                        fontWeight:
                            FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          FcCard(
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,

              children: [
                DropdownButtonFormField<String>(
                  initialValue: gender,

                  decoration:
                      const InputDecoration(
                    labelText: 'Gender',
                  ),

                  items: const [
                    'Male',
                    'Female',
                    'Non-binary',
                    'Prefer not to say',
                  ]
                      .map(
                        (item) =>
                            DropdownMenuItem(
                          value: item,
                          child: Text(item),
                        ),
                      )
                      .toList(),

                  onChanged: (value) {
                    setState(() {
                      gender =
                          value!;
                    });
                  },
                ),

                const SizedBox(height: 12),

                DropdownButtonFormField<String>(
                  initialValue: level,

                  decoration:
                      const InputDecoration(
                    labelText:
                        'Fitness Level',
                  ),

                  items: const [
                    'Beginner',
                    'Intermediate',
                    'Advanced',
                    'Athlete',
                  ]
                      .map(
                        (item) =>
                            DropdownMenuItem(
                          value: item,
                          child: Text(item),
                        ),
                      )
                      .toList(),

                  onChanged: (value) {
                    setState(() {
                      level =
                          value!;
                    });
                  },
                ),

                const SizedBox(height: 20),

                Text(
                  'Training Days / Week: $days',
                ),

                Slider(
                  min: 2,
                  max: 6,
                  divisions: 4,

                  value:
                      days.toDouble(),

                  label:
                      '$days days',

                  onChanged: (value) {
                    setState(() {
                      days =
                          value.round();
                    });
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          _multiSelect(
            'Fitness Goals',
            goalOptions,
            goals,
          ),

          const SizedBox(height: 18),

          TextFormField(
            controller: target,

            decoration:
                const InputDecoration(
              labelText:
                  'Specific Target',
              hintText:
                  'e.g. Run 5 km non-stop',
            ),
          ),

          const SizedBox(height: 18),

          _multiSelect(
            'Available Equipment',
            equipmentOptions,
            equipment,
          ),

          const SizedBox(height: 18),

          _multiSelect(
            'Dietary Preferences',
            dietOptions,
            diets,
          ),

          const SizedBox(height: 18),

          TextFormField(
            controller: injuries,

            minLines: 3,
            maxLines: 5,

            decoration:
                const InputDecoration(
              labelText:
                  'Injuries / Limitations',
            ),
          ),

          const SizedBox(height: 24),

          FilledButton.icon(
            icon:
                const Icon(Icons.save),

            label:
                const Text(
              'Save Profile',
            ),

            onPressed: _saveProfile,
          ),

          const SizedBox(height: 28),

          OutlinedButton.icon(
            icon: const Icon(
              Icons.delete_outline,
            ),

            label:
                const Text(
              'Reset Profile & Plan',
            ),

            onPressed:
                state.profile == null
                    ? null
                    : _confirmReset,
          ),
        ],
      ),
    );
  }

  Widget _multiSelect(
    String title,
    List<String> options,
    Set<String> selected,
  ) {
    return FcCard(
      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.start,

        children: [
          Text(
            title,
            style:
                const TextStyle(
              fontWeight:
                  FontWeight.w700,
            ),
          ),

          const SizedBox(height: 12),

          Wrap(
            spacing: 7,
            runSpacing: 7,

            children: options
                .map(
                  (item) =>
                      FilterChip(
                    label:
                        Text(item),

                    selected:
                        selected.contains(
                      item,
                    ),

                    onSelected:
                        (enabled) {
                      setState(() {
                        if (enabled) {
                          selected.add(
                            item,
                          );
                        } else {
                          selected.remove(
                            item,
                          );
                        }
                      });
                    },
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  double _currentBmi() {
    final w =
        double.tryParse(
              weight.text,
            ) ??
            0;

    final h =
        double.tryParse(
              height.text,
            ) ??
            0;

    if (w <= 0 || h <= 0) {
      return 0;
    }

    return UserProfile.calculateBmi(
      w,
      h,
    );
  }

  Future<void> _saveProfile() async {
    if (!formKey.currentState!
        .validate()) {
      return;
    }

    final profile =
        UserProfile(
      name: name.text.trim(),

      age:
          int.tryParse(age.text) ??
              22,

      gender: gender,

      weight:
          double.tryParse(
                weight.text,
              ) ??
              70,

      height:
          double.tryParse(
                height.text,
              ) ??
              170,

      bmi: _currentBmi(),

      level: level,
      days: days,

      goals:
          goals.toList(),

      target:
          target.text.trim(),

      equipment:
          equipment.toList(),

      diet:
          diets.toList(),

      injuries:
          injuries.text.trim(),
    );

    await ref
        .read(
          fitCoachProvider.notifier,
        )
        .saveProfile(profile);

    if (!mounted) return;

    ScaffoldMessenger.of(context)
        .showSnackBar(
      const SnackBar(
        content:
            Text(
          'Profile saved successfully.',
        ),
      ),
    );

    ref
        .read(
          navigationProvider.notifier,
        )
        .goTo(2);
  }

  Future<void> _confirmReset() async {
    final confirmed =
        await showDialog<bool>(
      context: context,

      builder: (context) =>
          AlertDialog(
        title:
            const Text(
          'Reset profile?',
        ),

        content:
            const Text(
          'Your profile and training plan will be deleted. Workout logs will be kept.',
        ),

        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(
              context,
              false,
            ),
            child:
                const Text('Cancel'),
          ),

          FilledButton(
            onPressed: () =>
                Navigator.pop(
              context,
              true,
            ),
            child:
                const Text('Reset'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await ref
          .read(
            fitCoachProvider.notifier,
          )
          .resetProfile();

      setState(() {
        hydrated = false;
      });
    }
  }
}
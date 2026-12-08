import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fitcoach_ai/core/theme/app_theme.dart';
import 'package:fitcoach_ai/models/user_profile.dart';
import 'package:fitcoach_ai/models/training_plan.dart';
import 'package:fitcoach_ai/models/workout_entry.dart';
import 'package:fitcoach_ai/models/rag_source.dart';
import 'package:fitcoach_ai/state/fitcoach_controller.dart';
import 'package:fitcoach_ai/widgets/fc_ui.dart';
import 'package:fitcoach_ai/ui/tutorial.dart';

Future<void> initialiseTestFirebase() async {
  setupFirebaseCoreMocks();
  await Firebase.initializeApp();
}

const profile = UserProfile(
  name: 'Alex',
  age: 25,
  gender: 'Male',
  weight: 70,
  height: 175,
  bmi: 22.9,
  level: 'Intermediate',
  days: 4,
  goals: ['Build muscle'],
  target: '',
  equipment: ['Dumbbells'],
  diet: ['No restrictions'],
  injuries: '',
);
final plan = TrainingPlan(
  weeklyWorkoutPlan: [
    WorkoutDay(
      day: 'Day 1',
      focus: 'Upper Body Strength',
      exercises: [
        WorkoutExercise(
          exercise: 'Bench Press',
          sets: '4',
          reps: '10',
          rest: '90 seconds',
          coachingCue: 'Keep a controlled tempo.',
        ),
        WorkoutExercise(
          exercise: 'Bent Over Row',
          sets: '3',
          reps: '12',
          rest: '60 seconds',
          coachingCue: 'Keep your back neutral.',
        ),
      ],
    ),
    WorkoutDay(
      day: 'Day 2',
      focus: 'Lower Body Strength',
      exercises: [
        WorkoutExercise(
          exercise: 'Squat',
          sets: '3',
          reps: '10',
          rest: '90 seconds',
          coachingCue: 'Move through a comfortable range.',
        ),
      ],
    ),
  ],
  progressiveOverloadStrategy: ['Progress gradually.'],
  nutritionGuide: 'Your nutrition guide.',
  recoveryProtocol: 'Your recovery protocol.',
  milestones: [
    {'week': 4, 'target': 'Consistency'},
  ],
  coachNotes: ['Keep logging your workouts.'],
);
FitCoachState populatedState() {
  final now = DateTime.now();
  final monday = DateTime(now.year, now.month, now.day - now.weekday + 1);
  return FitCoachState(
    profile: profile,
    plan: plan,
    workouts: [
      WorkoutEntry(
        id: 1,
        date: monday,
        exercise: 'Bench Press',
        category: 'Strength',
        sets: 4,
        reps: 10,
        weight: 40,
        volume: 1600,
      ),
      WorkoutEntry(
        id: 2,
        date: monday,
        exercise: 'Bent Over Row',
        category: 'Strength',
        sets: 3,
        reps: 12,
        weight: 20,
        volume: 720,
      ),
      WorkoutEntry(
        id: 3,
        date: DateTime(now.year, now.month, now.day),
        exercise: 'Running',
        category: 'Cardio',
        duration: 30,
        distance: 5,
      ),
    ],
    coachSources: [
      RagSource(
        source: 'Training guide',
        chunkId: 'test-1',
        text: 'A source excerpt for testing.',
        score: 0.8,
      ),
    ],
    chatHistory: [
      {'role': 'user', 'content': 'How is my progress?'},
      {
        'role': 'assistant',
        'content':
            'You have logged your training. **Consistency** is a useful focus.',
      },
    ],
  );
}

class TestCoachController extends FitCoachController {
  final FitCoachState initial;
  TestCoachController(this.initial);
  int generated = 0;
  Exception? generationFailure;
  Exception? workoutFailure;
  Future<void>? workoutSaveGate;
  int workoutSaveAttempts = 0;
  int adaptive = 0;
  int syncRetries = 0;
  Future<void>? syncRetryGate;
  final added = <WorkoutEntry>[];
  final sent = <String>[];
  @override
  Future<FitCoachState> build() async => initial;
  @override
  Future<void> retryCloudSync() async {
    syncRetries++;
    final saved = state.requireValue;
    if (syncRetryGate != null) {
      state = const AsyncLoading<FitCoachState>();
      await syncRetryGate;
    }
    state = AsyncData(saved.copyWith(cloudSyncIncomplete: false));
  }

  @override
  Future<void> generatePlan() async {
    generated++;
    if (generationFailure != null) throw generationFailure!;
    state = AsyncData(state.requireValue.copyWith(plan: plan));
  }

  @override
  Future<void> generateAdaptiveReport() async {
    adaptive++;
  }

  @override
  Future<void> addWorkout(WorkoutEntry entry) async {
    workoutSaveAttempts++;
    if (workoutSaveGate != null) await workoutSaveGate;
    if (workoutFailure != null) throw workoutFailure!;
    added.add(entry);
    final saved = WorkoutEntry.fromJson({
      ...entry.toStorageJson(),
      'id': 1000 + state.requireValue.workouts.length,
    });
    state = AsyncData(
      state.requireValue.copyWith(
        workouts: [...state.requireValue.workouts, saved],
      ),
    );
  }

  @override
  Future<void> deleteWorkout(int id) async {
    state = AsyncData(
      state.requireValue.copyWith(
        workouts: state.requireValue.workouts.where((w) => w.id != id).toList(),
      ),
    );
  }

  @override
  Future<void> sendMessage(String message) async {
    sent.add(message);
    state = AsyncData(
      state.requireValue.copyWith(
        chatHistory: [
          ...state.requireValue.chatHistory,
          {'role': 'user', 'content': message},
        ],
      ),
    );
  }

  @override
  Future<void> clearChat() async {
    state = AsyncData(state.requireValue.copyWith(chatHistory: []));
  }
}

Future<ProviderContainer> pumpScreen(
  WidgetTester tester,
  Widget screen, {
  FitCoachState? state,
  Size size = const Size(390, 844),
  double textScale = 1,
  bool shell = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final container = ProviderContainer(
    overrides: [
      fitCoachProvider.overrideWith(
        () => TestCoachController(state ?? populatedState()),
      ),
      tutorialStoreProvider.overrideWithValue(MemoryTutorialStore(seenAll: true)),
    ],
  );
  addTearDown(container.dispose);
  await container.read(fitCoachProvider.future);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: FitCoachTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: shell
            ? screen
            : FcBackground(
                child: Scaffold(
                  backgroundColor: Colors.transparent,
                  body: SafeArea(child: screen),
                ),
              ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

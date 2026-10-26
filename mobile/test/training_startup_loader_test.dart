import 'dart:async';
import 'dart:io';

import 'package:fitcoach_ai/data/firestore_service.dart';
import 'package:fitcoach_ai/data/local_database.dart';
import 'package:fitcoach_ai/data/training_startup_loader.dart';
import 'package:fitcoach_ai/models/training_plan.dart';
import 'package:fitcoach_ai/models/user_profile.dart';
import 'package:fitcoach_ai/models/workout_entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fixtures.dart';

class ControlledCloud implements FirestoreService {
  final profileResult = Completer<UserProfile?>();
  final planResult = Completer<TrainingPlan?>();
  final workoutResult = Completer<List<WorkoutEntry>?>();
  final chatResult = Completer<List<Map<String, dynamic>>?>();
  final allReadsStarted = Completer<void>();
  final reads = <String>{};
  final uploads = <String>[];
  final uploadGuards = <bool Function()>[];
  Completer<void>? metadataGate;
  Completer<void>? uploadGate;

  void _read(String name) {
    reads.add(name);
    if (reads.length == 4) allReadsStarted.complete();
  }

  @override
  Future<UserProfile?> loadProfile() {
    _read('profile');
    return profileResult.future;
  }

  @override
  Future<TrainingPlan?> loadPlan() {
    _read('plan');
    return planResult.future;
  }

  @override
  Future<List<WorkoutEntry>?> loadWorkouts() {
    _read('workouts');
    return workoutResult.future;
  }

  @override
  Future<List<Map<String, dynamic>>?> loadChatMessages() {
    _read('chat');
    return chatResult.future;
  }

  void complete({
    UserProfile? profile,
    TrainingPlan? plan,
    List<WorkoutEntry>? workouts,
    List<Map<String, dynamic>>? chat,
  }) {
    profileResult.complete(profile);
    planResult.complete(plan);
    workoutResult.complete(workouts);
    chatResult.complete(chat);
  }

  @override
  Future<void> ensureUserDocument({bool Function()? canWrite}) async {
    if (metadataGate != null) await metadataGate!.future;
  }

  Future<void> _upload(String name, bool Function()? canWrite) async {
    if (canWrite != null) uploadGuards.add(canWrite);
    if (uploadGate != null) await uploadGate!.future;
    if (canWrite?.call() ?? true) uploads.add(name);
  }

  @override
  Future<void> saveProfile(UserProfile value, {bool Function()? canWrite}) =>
      _upload('profile', canWrite);
  @override
  Future<void> savePlan(TrainingPlan value, {bool Function()? canWrite}) =>
      _upload('plan', canWrite);
  @override
  Future<void> saveWorkouts(
    List<WorkoutEntry> value, {
    bool Function()? canWrite,
  }) =>
      _upload('workouts', canWrite);
  @override
  Future<void> saveChatMessages(
    List<Map<String, dynamic>> value, {
    bool Function()? canWrite,
  }) =>
      _upload('chat', canWrite);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Directory temporary;
  late LocalDatabase local;
  late ControlledCloud cloud;
  var currentUser = true;
  const userId = 'member-a';
  final workout = WorkoutEntry(
    date: DateTime(2026, 10, 26),
    exercise: 'Bench press',
    category: 'Strength',
  );

  Future<StartupTrainingData> load({int waitMs = 1000}) =>
      TrainingStartupLoader(
        database: local,
        firestore: cloud,
        cloudWait: Duration(milliseconds: waitMs),
      ).load(userId, isCurrentUser: () => currentUser);
  Future<void> seedLocal() async {
    await local.saveProfile(userId: userId, profile: profile);
    await local.savePlan(userId: userId, plan: plan);
    await local.addWorkout(userId: userId, workout: workout);
    await local.replaceChatMessages(
      userId: userId,
      messages: [
        {
          'role': 'user',
          'content': 'Saved question',
          'created_at': '2026-10-26',
        },
      ],
    );
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('fitcoach-startup-');
    local = LocalDatabase.atPath('${temporary.path}/fitcoach.db');
    cloud = ControlledCloud();
    currentUser = true;
  });
  tearDown(() async {
    await (await local.database).close();
    await temporary.delete(recursive: true);
  });

  test(
    'all four reads start together and account metadata does not block entry',
    () async {
      cloud.metadataGate = Completer<void>();
      final result = load();
      await cloud.allReadsStarted.future.timeout(const Duration(seconds: 1));
      expect(cloud.reads, {'profile', 'plan', 'workouts', 'chat'});
      cloud.complete(
        profile: profile,
        plan: plan,
        workouts: [workout],
        chat: [],
      );
      final data = await result.timeout(const Duration(milliseconds: 500));
      expect(data.profile?.name, profile.name);
      expect(data.plan?.weeklyWorkoutPlan.length, 2);
      expect(data.workouts.single.exercise, 'Bench press');
      expect(data.workouts.single.id, isNotNull);
      expect(data.cloudSyncIncomplete, isFalse);
      cloud.metadataGate!.complete();
      await Future<void>.delayed(Duration.zero);
    },
  );
  test(
    'slow cloud uses SQLite and late downloads cannot overwrite new logs',
    () async {
      await seedLocal();
      final data = await load(waitMs: 30);
      expect(data.profile?.name, profile.name);
      expect(data.workouts.single.exercise, 'Bench press');
      expect(data.chatHistory.single['content'], 'Saved question');
      expect(data.cloudSyncIncomplete, isTrue);
      await local.addWorkout(
        userId: userId,
        workout: WorkoutEntry(
          date: DateTime(2026, 10, 26),
          exercise: 'New squat',
          category: 'Strength',
        ),
      );
      cloud.complete(workouts: [], chat: []);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        (await local.loadWorkouts(userId)).map((e) => e.exercise),
        containsAll(['Bench press', 'New squat']),
      );
      expect(
        (await local.loadChatMessages(userId)).single['content'],
        'Saved question',
      );
      expect(cloud.uploads, isEmpty);
    },
  );
  test(
    'empty cloud lists preserve intentional workout and chat clears',
    () async {
      await seedLocal();
      cloud.complete(profile: profile, plan: plan, workouts: [], chat: []);
      final data = await load();
      expect(data.workouts, isEmpty);
      expect(data.chatHistory, isEmpty);
      expect(await local.loadWorkouts(userId), isEmpty);
      expect(await local.loadChatMessages(userId), isEmpty);
      expect(data.cloudSyncIncomplete, isFalse);
      expect(cloud.uploads, isEmpty);
    },
  );
  test('missing cloud documents still upload existing local data', () async {
    await seedLocal();
    cloud.complete();
    final data = await load();
    expect(
      cloud.uploads,
      unorderedEquals(['profile', 'plan', 'workouts', 'chat']),
    );
    expect(data.workouts.single.exercise, 'Bench press');
    expect(data.cloudSyncIncomplete, isFalse);
  });
  test(
    'slow upload preparation cannot start stale writes after entry',
    () async {
      await seedLocal();
      cloud.uploadGate = Completer<void>();
      cloud.complete();
      final data = await load(waitMs: 30);
      expect(data.cloudSyncIncomplete, isTrue);
      expect(cloud.uploadGuards.length, 4);
      expect(cloud.uploadGuards.every((guard) => !guard()), isTrue);
      cloud.uploadGate!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(cloud.uploads, isEmpty);
    },
  );
  test(
    'one failed read keeps saved data while other cloud records load',
    () async {
      await seedLocal();
      final result = load();
      await cloud.allReadsStarted.future;
      cloud.profileResult.complete(profile);
      cloud.planResult.complete(plan);
      cloud.workoutResult.completeError(StateError('Offline'));
      cloud.chatResult.complete([]);
      final data = await result;
      expect(data.cloudSyncIncomplete, isTrue);
      expect(data.workouts.single.exercise, 'Bench press');
      expect(data.chatHistory, isEmpty);
    },
  );
  test(
    'changing accounts while reading never applies the previous response',
    () async {
      await seedLocal();
      final result = load();
      await cloud.allReadsStarted.future;
      currentUser = false;
      cloud.complete(workouts: [], chat: []);
      await result;
      expect((await local.loadWorkouts(userId)).single.exercise, 'Bench press');
      expect(
        (await local.loadChatMessages(userId)).single['content'],
        'Saved question',
      );
      expect(cloud.uploads, isEmpty);
    },
  );
  test('retry can recover cloud data after an initial timeout', () async {
    final first = await load(waitMs: 30);
    expect(first.cloudSyncIncomplete, isTrue);
    cloud.complete();
    cloud = ControlledCloud();
    cloud.complete(profile: profile, plan: plan, workouts: [workout], chat: []);
    final retried = await load();
    expect(retried.cloudSyncIncomplete, isFalse);
    expect(retried.workouts.single.exercise, 'Bench press');
  });
}

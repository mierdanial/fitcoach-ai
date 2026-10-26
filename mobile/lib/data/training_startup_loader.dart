import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/training_plan.dart';
import '../models/user_profile.dart';
import '../models/workout_entry.dart';
import 'firestore_service.dart';
import 'local_database.dart';

class StartupTrainingData {
  final UserProfile? profile;
  final TrainingPlan? plan;
  final List<WorkoutEntry> workouts;
  final List<Map<String, dynamic>> chatHistory;
  final bool cloudSyncIncomplete;

  const StartupTrainingData({
    required this.profile,
    required this.plan,
    required this.workouts,
    required this.chatHistory,
    required this.cloudSyncIncomplete,
  });
}

/// Loads independent data together. A slow cloud operation falls back to SQLite
/// without allowing its eventual response to change data after startup ends.
class TrainingStartupLoader {
  final LocalDatabase database;
  final FirestoreService firestore;
  final Duration cloudWait;

  const TrainingStartupLoader({
    required this.database,
    required this.firestore,
    this.cloudWait = const Duration(seconds: 3),
  });

  Future<StartupTrainingData> load(
    String userId, {
    required bool Function() isCurrentUser,
  }) async {
    // Open once before concurrent reads, including first-install migrations.
    await database.database;
    // Account metadata is not needed to render training data.
    unawaited(_updateMetadata(isCurrentUser));
    final results = await (
      _load<UserProfile?>(
        label: 'Profile',
        loadLocal: () => database.loadProfile(userId),
        loadCloud: firestore.loadProfile,
        saveLocal: (value) async {
          await database.saveProfile(userId: userId, profile: value!);
          return value;
        },
        hasLocalData: (value) => value != null,
        uploadLocal: (value, canWrite) =>
            firestore.saveProfile(value!, canWrite: canWrite),
        isCurrentUser: isCurrentUser,
      ),
      _load<TrainingPlan?>(
        label: 'Plan',
        loadLocal: () => database.loadPlan(userId),
        loadCloud: firestore.loadPlan,
        saveLocal: (value) async {
          await database.savePlan(userId: userId, plan: value!);
          return value;
        },
        hasLocalData: (value) => value != null,
        uploadLocal: (value, canWrite) =>
            firestore.savePlan(value!, canWrite: canWrite),
        isCurrentUser: isCurrentUser,
      ),
      _load<List<WorkoutEntry>>(
        label: 'Workouts',
        loadLocal: () => database.loadWorkouts(userId),
        loadCloud: firestore.loadWorkouts,
        saveLocal: (value) async {
          await database.replaceWorkouts(userId: userId, workouts: value);
          return database.loadWorkouts(userId);
        },
        hasLocalData: (value) => value.isNotEmpty,
        uploadLocal: (value, canWrite) =>
            firestore.saveWorkouts(value, canWrite: canWrite),
        isCurrentUser: isCurrentUser,
      ),
      _load<List<Map<String, dynamic>>>(
        label: 'Chat',
        loadLocal: () => database.loadChatMessages(userId),
        loadCloud: firestore.loadChatMessages,
        saveLocal: (value) async {
          await database.replaceChatMessages(userId: userId, messages: value);
          return database.loadChatMessages(userId);
        },
        hasLocalData: (value) => value.isNotEmpty,
        uploadLocal: (value, canWrite) =>
            firestore.saveChatMessages(value, canWrite: canWrite),
        isCurrentUser: isCurrentUser,
      ),
    ).wait;
    return StartupTrainingData(
      profile: results.$1.value,
      plan: results.$2.value,
      workouts: results.$3.value,
      chatHistory: results.$4.value,
      cloudSyncIncomplete:
          !results.$1.synced ||
          !results.$2.synced ||
          !results.$3.synced ||
          !results.$4.synced,
    );
  }

  Future<void> _updateMetadata(bool Function() isCurrentUser) async {
    var active = true;
    try {
      if (!isCurrentUser()) return;
      await firestore
          .ensureUserDocument(canWrite: () => active && isCurrentUser())
          .timeout(cloudWait);
    } catch (error) {
      debugPrint('Account metadata sync deferred: $error');
    } finally {
      active = false;
    }
  }

  Future<_SyncResult<T>> _load<T>({
    required String label,
    required Future<T> Function() loadLocal,
    required Future<T?> Function() loadCloud,
    required Future<T> Function(T) saveLocal,
    required bool Function(T) hasLocalData,
    required Future<void> Function(T, bool Function()) uploadLocal,
    required bool Function() isCurrentUser,
  }) async {
    final local = await loadLocal();
    var active = true;
    bool canWrite() => active && isCurrentUser();
    try {
      if (!canWrite()) return _SyncResult(local, false);
      final elapsed = Stopwatch()..start();
      final cloud = await loadCloud().timeout(cloudWait);
      if (!canWrite()) return _SyncResult(local, false);
      // Empty cloud lists mean an intentional clear, not a missing document.
      // Finish accepted SQLite writes before publishing data to the app.
      if (cloud != null) return _SyncResult(await saveLocal(cloud), true);
      if (hasLocalData(local)) {
        final remaining = cloudWait - elapsed.elapsed;
        if (remaining <= Duration.zero) throw TimeoutException('Cloud sync');
        await uploadLocal(local, canWrite).timeout(remaining);
      }
      return _SyncResult(local, true);
    } catch (error) {
      debugPrint('$label startup sync deferred; using saved data: $error');
      return _SyncResult(local, false);
    } finally {
      // timeout does not cancel the original future. Cloud save continuations
      // consult this guard before starting any write after account preparation.
      active = false;
    }
  }
}

class _SyncResult<T> {
  final T value;
  final bool synced;
  const _SyncResult(this.value, this.synced);
}

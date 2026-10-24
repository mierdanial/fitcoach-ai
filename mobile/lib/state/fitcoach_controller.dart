import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/network/api_client.dart';
import '../data/firestore_service.dart';
import '../data/local_database.dart';

import '../models/rag_source.dart';
import '../models/training_plan.dart';
import '../models/user_profile.dart';
import '../models/workout_entry.dart';

class FitCoachState {
  final UserProfile? profile;
  final TrainingPlan? plan;

  final List<WorkoutEntry> workouts;

  final List<Map<String, dynamic>>
      chatHistory;

  final Map<String, dynamic>?
      adaptiveReport;

  final List<RagSource> planSources;
  final List<RagSource> coachSources;

  const FitCoachState({
    this.profile,
    this.plan,
    this.workouts = const [],
    this.chatHistory = const [],
    this.adaptiveReport,
    this.planSources = const [],
    this.coachSources = const [],
  });

  bool get hasProfile =>
      profile != null;

  bool get hasPlan =>
      plan != null;

  bool get hasWorkouts =>
      workouts.isNotEmpty;

  FitCoachState copyWith({
    UserProfile? profile,
    TrainingPlan? plan,
    List<WorkoutEntry>? workouts,
    List<Map<String, dynamic>>?
        chatHistory,
    Map<String, dynamic>?
        adaptiveReport,
    List<RagSource>? planSources,
    List<RagSource>? coachSources,
  }) {
    return FitCoachState(
      profile:
          profile ?? this.profile,

      plan:
          plan ?? this.plan,

      workouts:
          workouts ?? this.workouts,

      chatHistory:
          chatHistory ??
              this.chatHistory,

      adaptiveReport:
          adaptiveReport ??
              this.adaptiveReport,

      planSources:
          planSources ??
              this.planSources,

      coachSources:
          coachSources ??
              this.coachSources,
    );
  }
}

class FitCoachController
    extends AsyncNotifier<FitCoachState> {
  final LocalDatabase _database =
      LocalDatabase.instance;

  final FirestoreService _firestore =
      FirestoreService.instance;

  final FitCoachApi _api =
      FitCoachApi();

  StreamSubscription<User?>?
      _authSubscription;

  String? _activeUserId;

  // ==================================================
  // CURRENT FIREBASE USER
  // ==================================================

  String _requireUserId() {
    final user =
        FirebaseAuth.instance
            .currentUser;

    if (user == null) {
      throw Exception(
        'You must be signed in to use FitCoach AI.',
      );
    }

    return user.uid;
  }

  bool _isStillCurrentUser(
    String userId,
  ) {
    return FirebaseAuth.instance
            .currentUser
            ?.uid ==
        userId;
  }

  // ==================================================
  // PROFILE SYNC
  // ==================================================

  Future<UserProfile?>
      _loadSyncedProfile(
    String userId,
  ) async {
    final localProfile =
        await _database.loadProfile(
      userId,
    );

    if (!_isStillCurrentUser(
      userId,
    )) {
      return localProfile;
    }

    try {
      await _firestore
          .ensureUserDocument();

      final cloudProfile =
          await _firestore
              .loadProfile();

      if (cloudProfile != null) {
        await _database.saveProfile(
          userId:
              userId,
          profile:
              cloudProfile,
        );

        return cloudProfile;
      }

      if (localProfile != null) {
        await _firestore.saveProfile(
          localProfile,
        );

        return localProfile;
      }
    } catch (error) {
      debugPrint(
        'Profile cloud sync failed: $error',
      );
    }

    return localProfile;
  }

  // ==================================================
  // TRAINING PLAN SYNC
  // ==================================================

  Future<TrainingPlan?>
      _loadSyncedPlan(
    String userId,
  ) async {
    final localPlan =
        await _database.loadPlan(
      userId,
    );

    if (!_isStillCurrentUser(
      userId,
    )) {
      return localPlan;
    }

    try {
      final cloudPlan =
          await _firestore
              .loadPlan();

      if (cloudPlan != null) {
        await _database.savePlan(
          userId:
              userId,
          plan:
              cloudPlan,
        );

        return cloudPlan;
      }

      if (localPlan != null) {
        await _firestore.savePlan(
          localPlan,
        );

        return localPlan;
      }
    } catch (error) {
      debugPrint(
        'Plan cloud sync failed: $error',
      );
    }

    return localPlan;
  }

  // ==================================================
  // WORKOUT SYNC
  // ==================================================

  Future<List<WorkoutEntry>>
      _loadSyncedWorkouts(
    String userId,
  ) async {
    final localWorkouts =
        await _database.loadWorkouts(
      userId,
    );

    if (!_isStillCurrentUser(
      userId,
    )) {
      return localWorkouts;
    }

    try {
      final cloudWorkouts =
          await _firestore
              .loadWorkouts();

      // null = no cloud document
      //
      // [] = cloud document exists,
      //      but workouts were intentionally cleared.
      if (cloudWorkouts != null) {
        await _database.replaceWorkouts(
          userId:
              userId,
          workouts:
              cloudWorkouts,
        );

        return _database.loadWorkouts(
          userId,
        );
      }

      // No Firestore workout document yet.
      // Upload existing local history.
      if (localWorkouts.isNotEmpty) {
        await _firestore.saveWorkouts(
          localWorkouts,
        );
      }
    } catch (error) {
      debugPrint(
        'Workout cloud sync failed: $error',
      );
    }

    return localWorkouts;
  }

  // ==================================================
  // CHAT SYNC
  // ==================================================

  Future<List<Map<String, dynamic>>>
      _loadSyncedChatHistory(
    String userId,
  ) async {
    final localMessages =
        await _database
            .loadChatMessages(
      userId,
    );

    if (!_isStillCurrentUser(
      userId,
    )) {
      return localMessages;
    }

    try {
      final cloudMessages =
          await _firestore
              .loadChatMessages();

      // --------------------------------------------
      // CLOUD DOCUMENT EXISTS
      //
      // null = no cloud document
      // []   = user intentionally cleared chat
      // --------------------------------------------

      if (cloudMessages != null) {
        await _database
            .replaceChatMessages(
          userId:
              userId,
          messages:
              cloudMessages,
        );

        // Reload so this phone receives
        // fresh local SQLite IDs.
        return _database
            .loadChatMessages(
          userId,
        );
      }

      // --------------------------------------------
      // NO CLOUD CHAT DOCUMENT YET
      //
      // Upload existing local chat if available.
      // --------------------------------------------

      if (localMessages.isNotEmpty) {
        await _firestore
            .saveChatMessages(
          localMessages,
        );
      }
    } catch (error) {
      debugPrint(
        'Chat cloud sync failed: $error',
      );
    }

    return localMessages;
  }

  // ==================================================
  // LOAD USER STATE
  // ==================================================

  Future<FitCoachState>
      _loadUserState(
    String userId,
  ) async {
    final profile =
        await _loadSyncedProfile(
      userId,
    );

    final plan =
        await _loadSyncedPlan(
      userId,
    );

    final workouts =
        await _loadSyncedWorkouts(
      userId,
    );

    final chatHistory =
        await _loadSyncedChatHistory(
      userId,
    );

    return FitCoachState(
      profile:
          profile,
      plan:
          plan,
      workouts:
          workouts,
      chatHistory:
          chatHistory,
    );
  }

  // ==================================================
  // RELOAD WHEN USER CHANGES
  // ==================================================

  Future<void> _reloadForUser(
    String userId,
  ) async {
    state =
        const AsyncLoading<
            FitCoachState>();

    try {
      final newState =
          await _loadUserState(
        userId,
      );

      if (!_isStillCurrentUser(
        userId,
      )) {
        return;
      }

      state =
          AsyncData<FitCoachState>(
        newState,
      );
    } catch (
      error,
      stackTrace,
    ) {
      state =
          AsyncError<FitCoachState>(
        error,
        stackTrace,
      );
    }
  }

  // ==================================================
  // INITIAL LOAD
  // ==================================================

  @override
  Future<FitCoachState> build() async {
    final currentUser =
        FirebaseAuth.instance
            .currentUser;

    _activeUserId =
        currentUser?.uid;

    await _authSubscription
        ?.cancel();

    _authSubscription =
        FirebaseAuth.instance
            .authStateChanges()
            .listen(
      (user) {
        final newUserId =
            user?.uid;

        if (newUserId ==
            _activeUserId) {
          return;
        }

        _activeUserId =
            newUserId;

        if (newUserId == null) {
          state =
              const AsyncData<
                  FitCoachState>(
            FitCoachState(),
          );

          return;
        }

        _reloadForUser(
          newUserId,
        );
      },
    );

    ref.onDispose(
      () {
        _authSubscription
            ?.cancel();

        _api.dispose();
      },
    );

    if (currentUser == null) {
      return const FitCoachState();
    }

    return _loadUserState(
      currentUser.uid,
    );
  }

  // ==================================================
  // PROFILE
  // ==================================================

  Future<void> saveProfile(
    UserProfile profile,
  ) async {
    final userId =
        _requireUserId();

    // Save locally.
    await _database.saveProfile(
      userId:
          userId,
      profile:
          profile,
    );

    // Save cloud copy.
    try {
      await _firestore.saveProfile(
        profile,
      );
    } catch (error) {
      debugPrint(
        'Unable to save profile to Firestore: $error',
      );
    }

    if (!_isStillCurrentUser(
      userId,
    )) {
      return;
    }

    final current =
        state.requireValue;

    state = AsyncData(
      current.copyWith(
        profile:
            profile,
      ),
    );
  }

  Future<void> resetProfile() async {
    final userId =
        _requireUserId();

    try {
      await _firestore
          .deleteProfile();

      await _firestore
          .deletePlan();
    } catch (error) {
      debugPrint(
        'Unable to delete cloud profile/plan: $error',
      );
    }

    await _database
        .deleteProfileAndPlan(
      userId,
    );

    if (!_isStillCurrentUser(
      userId,
    )) {
      return;
    }

    final current =
        state.requireValue;

    state = AsyncData(
      FitCoachState(
        workouts:
            current.workouts,

        chatHistory:
            current.chatHistory,

        planSources:
            const [],

        coachSources:
            const [],
      ),
    );
  }

  // ==================================================
  // PLAN GENERATION
  // ==================================================

  Future<void> generatePlan() async {
    final userId =
        _requireUserId();

    final current =
        state.requireValue;

    final profile =
        current.profile;

    if (profile == null) {
      throw Exception(
        'Please complete your profile first.',
      );
    }

    final result =
        await _api.generatePlan(
      profile,
    );

    // Save locally.
    await _database.savePlan(
      userId:
          userId,
      plan:
          result.plan,
    );

    // Save cloud copy.
    try {
      await _firestore.savePlan(
        result.plan,
      );
    } catch (error) {
      debugPrint(
        'Unable to save plan to Firestore: $error',
      );
    }

    if (!_isStillCurrentUser(
      userId,
    )) {
      return;
    }

    state = AsyncData(
      current.copyWith(
        plan:
            result.plan,

        planSources:
            result.sources,
      ),
    );
  }

  // ==================================================
  // WORKOUTS
  // ==================================================

  Future<void> addWorkout(
    WorkoutEntry workout,
  ) async {
    final userId =
        _requireUserId();

    // Save workout locally.
    await _database.addWorkout(
      userId:
          userId,
      workout:
          workout,
    );

    final workouts =
        await _database.loadWorkouts(
      userId,
    );

    // Save complete workout list to Firestore.
    try {
      await _firestore.saveWorkouts(
        workouts,
      );
    } catch (error) {
      debugPrint(
        'Unable to save workouts to Firestore: $error',
      );
    }

    if (!_isStillCurrentUser(
      userId,
    )) {
      return;
    }

    final current =
        state.requireValue;

    state = AsyncData(
      current.copyWith(
        workouts:
            workouts,
      ),
    );
  }

  Future<void> deleteWorkout(
    int id,
  ) async {
    final userId =
        _requireUserId();

    // Delete locally.
    await _database.deleteWorkout(
      userId:
          userId,
      id:
          id,
    );

    final workouts =
        await _database.loadWorkouts(
      userId,
    );

    // Upload updated list.
    //
    // If no workouts remain, Firestore receives:
    //
    // data: []
    try {
      await _firestore.saveWorkouts(
        workouts,
      );
    } catch (error) {
      debugPrint(
        'Unable to update workouts in Firestore: $error',
      );
    }

    if (!_isStillCurrentUser(
      userId,
    )) {
      return;
    }

    final current =
        state.requireValue;

    state = AsyncData(
      current.copyWith(
        workouts:
            workouts,
      ),
    );
  }

  // ==================================================
  // ADAPTIVE ANALYSIS
  // ==================================================

  Future<void>
      generateAdaptiveReport() async {
    final userId =
        _requireUserId();

    final current =
        state.requireValue;

    final profile =
        current.profile;

    if (profile == null) {
      throw Exception(
        'Please complete your profile first.',
      );
    }

    if (current.workouts.length < 3) {
      throw Exception(
        'At least 3 workout sessions are required.',
      );
    }

    final response =
        await _api
            .generateAdaptiveReport(
      profile:
          profile,
      workouts:
          current.workouts,
    );

    if (!_isStillCurrentUser(
      userId,
    )) {
      return;
    }

    final reportData =
        response['report'];

    if (reportData is! Map) {
      throw Exception(
        'Invalid adaptive report received from backend.',
      );
    }

    final report =
        Map<String, dynamic>.from(
      reportData,
    );

    state = AsyncData(
      current.copyWith(
        adaptiveReport:
            report,
      ),
    );
  }

  // ==================================================
  // AI COACH
  // ==================================================

  Future<void> sendMessage(
    String message,
  ) async {
    final userId =
        _requireUserId();

    final trimmed =
        message.trim();

    if (trimmed.isEmpty) {
      return;
    }

    final current =
        state.requireValue;

    final profile =
        current.profile;

    if (profile == null) {
      throw Exception(
        'Please complete your profile first.',
      );
    }

    // ==================================================
    // 1. SAVE USER MESSAGE LOCALLY
    // ==================================================

    await _database.addChatMessage(
      userId:
          userId,
      role:
          'user',
      content:
          trimmed,
    );

    var history =
        await _database
            .loadChatMessages(
      userId,
    );

    // ==================================================
    // 2. SAVE USER MESSAGE TO FIRESTORE
    //
    // This means that even if the AI request later
    // fails, the user's message remains synchronized.
    // ==================================================

    try {
      await _firestore
          .saveChatMessages(
        history,
      );
    } catch (error) {
      debugPrint(
        'Unable to sync user chat message: $error',
      );
    }

    if (!_isStillCurrentUser(
      userId,
    )) {
      return;
    }

    state = AsyncData(
      current.copyWith(
        chatHistory:
            history,
      ),
    );

    // ==================================================
    // 3. PREPARE PREVIOUS CHAT HISTORY FOR LLM
    // ==================================================

    final previousHistory =
        history.length > 1
            ? history
                .take(
                  history.length -
                      1,
                )
                .map(
                  (item) => {
                    'role':
                        item['role']
                                ?.toString() ??
                            'user',

                    'content':
                        item['content']
                                ?.toString() ??
                            '',
                  },
                )
                .toList()
            : <
                Map<String, dynamic>
              >[];

    // ==================================================
    // 4. ASK AI COACH
    // ==================================================

    final result =
        await _api.chat(
      message:
          trimmed,

      history:
          previousHistory,

      profile:
          profile,

      plan:
          current.plan,

      workouts:
          current.workouts,
    );

    if (!_isStillCurrentUser(
      userId,
    )) {
      return;
    }

    // ==================================================
    // 5. SAVE AI RESPONSE LOCALLY
    // ==================================================

    await _database.addChatMessage(
      userId:
          userId,
      role:
          'assistant',
      content:
          result.reply,
    );

    history =
        await _database
            .loadChatMessages(
      userId,
    );

    // ==================================================
    // 6. SAVE COMPLETE CHAT TO FIRESTORE
    // ==================================================

    try {
      await _firestore
          .saveChatMessages(
        history,
      );
    } catch (error) {
      debugPrint(
        'Unable to sync assistant chat message: $error',
      );
    }

    if (!_isStillCurrentUser(
      userId,
    )) {
      return;
    }

    final latestState =
        state.requireValue;

    state = AsyncData(
      latestState.copyWith(
        chatHistory:
            history,

        coachSources:
            result.sources,
      ),
    );
  }

  // ==================================================
  // CLEAR AI COACH CHAT
  // ==================================================

  Future<void> clearChat() async {
    final userId =
        _requireUserId();

    // --------------------------------------------
    // CLEAR SQLITE
    // --------------------------------------------

    await _database.clearChat(
      userId,
    );

    // --------------------------------------------
    // SAVE EMPTY LIST TO FIRESTORE
    //
    // IMPORTANT:
    // Do not delete the Firestore document.
    //
    // [] tells other devices:
    // "The user intentionally cleared the chat."
    // --------------------------------------------

    try {
      await _firestore
          .saveChatMessages(
        const [],
      );
    } catch (error) {
      debugPrint(
        'Unable to clear Firestore chat: $error',
      );
    }

    if (!_isStillCurrentUser(
      userId,
    )) {
      return;
    }

    final current =
        state.requireValue;

    state = AsyncData(
      current.copyWith(
        chatHistory:
            const [],

        coachSources:
            const [],
      ),
    );
  }

  // ==================================================
  // LEGACY DATA
  // ==================================================

  Future<bool> hasLegacyData() {
    return _database
        .hasLegacyData();
  }

  Future<void>
      claimLegacyDataForCurrentUser()
      async {
    final userId =
        _requireUserId();

    await _database
        .claimLegacyData(
      userId,
    );

    if (!_isStillCurrentUser(
      userId,
    )) {
      return;
    }

    await _reloadForUser(
      userId,
    );
  }
}

final fitCoachProvider =
    AsyncNotifierProvider<
        FitCoachController,
        FitCoachState>(
  FitCoachController.new,
);
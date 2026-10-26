import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/training_plan.dart';
import '../models/user_profile.dart';
import '../models/workout_entry.dart';

class FirestoreService {
  FirestoreService._();

  static final FirestoreService instance =
      FirestoreService._();

  final FirebaseFirestore _firestore =
      FirebaseFirestore.instance;

  final FirebaseAuth _auth =
      FirebaseAuth.instance;

  // ==================================================
  // CURRENT USER
  // ==================================================

  User _requireUser() {
    final user =
        _auth.currentUser;

    if (user == null) {
      throw Exception(
        'You must be signed in to use FitCoach AI.',
      );
    }

    return user;
  }

  String get currentUserId {
    return _requireUser().uid;
  }

  // ==================================================
  // USER DOCUMENT
  // ==================================================

  DocumentReference<Map<String, dynamic>>
      _userDocument(
    String userId,
  ) {
    return _firestore
        .collection('users')
        .doc(userId);
  }

  Future<void> ensureUserDocument({bool Function()? canWrite}) async {
    if (!(canWrite?.call() ?? true)) return;
    final user =
        _requireUser();

    final document =
        _userDocument(
      user.uid,
    );

    final snapshot =
        await document.get();

    if (_auth.currentUser?.uid != user.uid || !(canWrite?.call() ?? true)) {
      return;
    }

    if (!snapshot.exists) {
      await document.set(
        {
          'email':
              user.email ?? '',

          'role':
              'member',

          'subscription_status':
              'free',

          'created_at':
              FieldValue.serverTimestamp(),
        },
      );

      return;
    }

    await document.set(
      {
        'email':
            user.email ?? '',
      },
      SetOptions(
        merge: true,
      ),
    );
  }

  // ==================================================
  // PROFILE
  //
  // users/{uid}/profile/current
  // ==================================================

  DocumentReference<Map<String, dynamic>>
      _profileDocument(
    String userId,
  ) {
    return _userDocument(
      userId,
    )
        .collection(
          'profile',
        )
        .doc(
          'current',
        );
  }

  Future<void> saveProfile(
    UserProfile profile, {
    bool Function()? canWrite,
  }) async {
    final user =
        _requireUser();

    if (!(canWrite?.call() ?? true)) return;
    await ensureUserDocument(canWrite: canWrite);
    if (_auth.currentUser?.uid != user.uid || !(canWrite?.call() ?? true)) {
      return;
    }

    await _profileDocument(
      user.uid,
    ).set(
      {
        'data':
            profile.toJson(),

        'updated_at':
            FieldValue.serverTimestamp(),
      },
      SetOptions(
        merge: true,
      ),
    );
  }

  Future<UserProfile?> loadProfile() async {
    final user =
        _requireUser();

    final snapshot =
        await _profileDocument(
      user.uid,
    ).get();

    if (!snapshot.exists) {
      return null;
    }

    final documentData =
        snapshot.data();

    if (documentData == null) {
      return null;
    }

    final profileData =
        documentData['data'];

    if (profileData is! Map) {
      return null;
    }

    return UserProfile.fromJson(
      Map<String, dynamic>.from(
        profileData,
      ),
    );
  }

  Future<void> deleteProfile() async {
    final user =
        _requireUser();

    await _profileDocument(
      user.uid,
    ).delete();
  }

  Future<bool> hasProfile() async {
    final user =
        _requireUser();

    final snapshot =
        await _profileDocument(
      user.uid,
    ).get();

    return snapshot.exists;
  }

  // ==================================================
  // TRAINING PLAN
  //
  // users/{uid}/plans/current
  // ==================================================

  DocumentReference<Map<String, dynamic>>
      _planDocument(
    String userId,
  ) {
    return _userDocument(
      userId,
    )
        .collection(
          'plans',
        )
        .doc(
          'current',
        );
  }

  Future<void> savePlan(
    TrainingPlan plan, {
    bool Function()? canWrite,
  }) async {
    final user =
        _requireUser();

    if (!(canWrite?.call() ?? true)) return;
    await ensureUserDocument(canWrite: canWrite);
    if (_auth.currentUser?.uid != user.uid || !(canWrite?.call() ?? true)) {
      return;
    }

    await _planDocument(
      user.uid,
    ).set(
      {
        'data':
            plan.toJson(),

        'updated_at':
            FieldValue.serverTimestamp(),
      },
      SetOptions(
        merge: true,
      ),
    );
  }

  Future<TrainingPlan?> loadPlan() async {
    final user =
        _requireUser();

    final snapshot =
        await _planDocument(
      user.uid,
    ).get();

    if (!snapshot.exists) {
      return null;
    }

    final documentData =
        snapshot.data();

    if (documentData == null) {
      return null;
    }

    final planData =
        documentData['data'];

    if (planData is! Map) {
      return null;
    }

    return TrainingPlan.fromJson(
      Map<String, dynamic>.from(
        planData,
      ),
    );
  }

  Future<void> deletePlan() async {
    final user =
        _requireUser();

    await _planDocument(
      user.uid,
    ).delete();
  }

  Future<bool> hasPlan() async {
    final user =
        _requireUser();

    final snapshot =
        await _planDocument(
      user.uid,
    ).get();

    return snapshot.exists;
  }

  // ==================================================
  // WORKOUTS
  //
  // users/{uid}/workouts/current
  // ==================================================

  DocumentReference<Map<String, dynamic>>
      _workoutsDocument(
    String userId,
  ) {
    return _userDocument(
      userId,
    )
        .collection(
          'workouts',
        )
        .doc(
          'current',
        );
  }

  Future<void> saveWorkouts(
    List<WorkoutEntry> workouts, {
    bool Function()? canWrite,
  }) async {
    final user =
        _requireUser();

    if (!(canWrite?.call() ?? true)) return;
    await ensureUserDocument(canWrite: canWrite);
    if (_auth.currentUser?.uid != user.uid || !(canWrite?.call() ?? true)) {
      return;
    }

    final workoutData =
        workouts
            .map(
              (workout) =>
                  workout.toStorageJson(),
            )
            .toList();

    await _workoutsDocument(
      user.uid,
    ).set(
      {
        'data':
            workoutData,

        'updated_at':
            FieldValue.serverTimestamp(),
      },
    );
  }

  Future<List<WorkoutEntry>?>
      loadWorkouts() async {
    final user =
        _requireUser();

    final snapshot =
        await _workoutsDocument(
      user.uid,
    ).get();

    // No cloud workout document yet.
    if (!snapshot.exists) {
      return null;
    }

    final documentData =
        snapshot.data();

    if (documentData == null) {
      return [];
    }

    final workoutsData =
        documentData['data'];

    if (workoutsData is! List) {
      return [];
    }

    return workoutsData
        .whereType<Map>()
        .map(
          (item) =>
              WorkoutEntry.fromJson(
            Map<String, dynamic>.from(
              item,
            ),
          ),
        )
        .toList();
  }

  Future<bool> hasWorkouts() async {
    final user =
        _requireUser();

    final snapshot =
        await _workoutsDocument(
      user.uid,
    ).get();

    if (!snapshot.exists) {
      return false;
    }

    final data =
        snapshot.data();

    final workouts =
        data?['data'];

    return workouts is List &&
        workouts.isNotEmpty;
  }

  Future<void> deleteWorkouts() async {
    final user =
        _requireUser();

    await _workoutsDocument(
      user.uid,
    ).delete();
  }

  // ==================================================
  // AI COACH CHAT
  //
  // users/{uid}/chat/current
  // ==================================================

  DocumentReference<Map<String, dynamic>>
      _chatDocument(
    String userId,
  ) {
    return _userDocument(
      userId,
    )
        .collection(
          'chat',
        )
        .doc(
          'current',
        );
  }

  // ==================================================
  // SAVE CHAT HISTORY
  // ==================================================

  Future<void> saveChatMessages(
    List<Map<String, dynamic>> messages, {
    bool Function()? canWrite,
  }) async {
    final user =
        _requireUser();

    if (!(canWrite?.call() ?? true)) return;
    await ensureUserDocument(canWrite: canWrite);
    if (_auth.currentUser?.uid != user.uid || !(canWrite?.call() ?? true)) {
      return;
    }

    // Remove local SQLite IDs before uploading.
    final cloudMessages =
        messages.map(
      (message) {
        return {
          'role':
              message['role']
                      ?.toString() ??
                  'user',

          'content':
              message['content']
                      ?.toString() ??
                  '',

          'created_at':
              message['created_at']
                      ?.toString() ??
                  DateTime.now()
                      .toIso8601String(),
        };
      },
    ).toList();

    await _chatDocument(
      user.uid,
    ).set(
      {
        'data':
            cloudMessages,

        'updated_at':
            FieldValue.serverTimestamp(),
      },
    );
  }

  // ==================================================
  // LOAD CHAT HISTORY
  //
  // null = no cloud document exists yet
  // []   = cloud document exists but chat is empty
  // ==================================================

  Future<List<Map<String, dynamic>>?>
      loadChatMessages() async {
    final user =
        _requireUser();

    final snapshot =
        await _chatDocument(
      user.uid,
    ).get();

    if (!snapshot.exists) {
      return null;
    }

    final documentData =
        snapshot.data();

    if (documentData == null) {
      return [];
    }

    final messagesData =
        documentData['data'];

    if (messagesData is! List) {
      return [];
    }

    return messagesData
        .whereType<Map>()
        .map(
          (message) =>
              Map<String, dynamic>.from(
            message,
          ),
        )
        .toList();
  }

  // ==================================================
  // CHECK CHAT
  // ==================================================

  Future<bool> hasChatMessages() async {
    final user =
        _requireUser();

    final snapshot =
        await _chatDocument(
      user.uid,
    ).get();

    if (!snapshot.exists) {
      return false;
    }

    final data =
        snapshot.data();

    final messages =
        data?['data'];

    return messages is List &&
        messages.isNotEmpty;
  }

  // ==================================================
  // DELETE CHAT DOCUMENT
  //
  // We normally prefer saveChatMessages([])
  // when the user clears chat, so other devices know
  // the chat was intentionally cleared.
  // ==================================================

  Future<void> deleteChatDocument() async {
    final user =
        _requireUser();

    await _chatDocument(
      user.uid,
    ).delete();
  }
}

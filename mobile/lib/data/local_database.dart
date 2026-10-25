import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/training_plan.dart';
import '../models/user_profile.dart';
import '../models/workout_entry.dart';

class LocalDatabase {
  LocalDatabase._() : _pathOverride = null;

  @visibleForTesting
  LocalDatabase.atPath(String path) : _pathOverride = path;

  final String? _pathOverride;

  static final LocalDatabase instance =
      LocalDatabase._();

  Database? _database;

  static const String _legacyUserId =
      'legacy';

  Future<Database> get database async {
    if (_database != null) {
      return _database!;
    }

    _database = await _open();

    return _database!;
  }

  // ==================================================
  // OPEN DATABASE
  // ==================================================

  Future<Database> _open() async {
    final path = _pathOverride ?? join(await getDatabasesPath(), 'fitcoach.db');

    return openDatabase(
      path,
      version: 3,

      onCreate: (
        db,
        version,
      ) async {
        await _createTables(
          db,
        );
      },

      onUpgrade: (
        db,
        oldVersion,
        newVersion,
      ) async {
        if (oldVersion < 2) {
          await _upgradeToVersion2(
            db,
          );
        }
        if (oldVersion < 3) {
          await db.execute(
            "ALTER TABLE workout_logs ADD COLUMN plan_exercise_key TEXT NOT NULL DEFAULT ''",
          );
        }
      },
    );
  }

  // ==================================================
  // CREATE TABLES
  // ==================================================

  Future<void> _createTables(
    Database db,
  ) async {
    await db.execute(
      '''
      CREATE TABLE app_data (
        user_id TEXT NOT NULL,
        key TEXT NOT NULL,
        value TEXT NOT NULL,

        PRIMARY KEY (
          user_id,
          key
        )
      )
      ''',
    );

    await db.execute(
      '''
      CREATE TABLE workout_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,

        user_id TEXT NOT NULL,

        date TEXT NOT NULL,
        exercise TEXT NOT NULL,
        category TEXT NOT NULL,

        sets INTEGER NOT NULL DEFAULT 0,
        reps INTEGER NOT NULL DEFAULT 0,

        weight REAL NOT NULL DEFAULT 0,
        volume REAL NOT NULL DEFAULT 0,

        duration INTEGER NOT NULL DEFAULT 0,
        distance REAL NOT NULL DEFAULT 0,

        notes TEXT NOT NULL DEFAULT '',
        plan_exercise_key TEXT NOT NULL DEFAULT ''
      )
      ''',
    );

    await db.execute(
      '''
      CREATE TABLE chat_messages (
        id INTEGER PRIMARY KEY AUTOINCREMENT,

        user_id TEXT NOT NULL,

        role TEXT NOT NULL,
        content TEXT NOT NULL,

        created_at TEXT NOT NULL
      )
      ''',
    );

    await _createIndexes(
      db,
    );
  }

  // ==================================================
  // VERSION 1 -> VERSION 2
  // ==================================================

  Future<void> _upgradeToVersion2(
    Database db,
  ) async {
    await db.transaction(
      (txn) async {
        // ------------------------------------------
        // APP DATA
        // ------------------------------------------

        await txn.execute(
          '''
          CREATE TABLE app_data_v2 (
            user_id TEXT NOT NULL,
            key TEXT NOT NULL,
            value TEXT NOT NULL,

            PRIMARY KEY (
              user_id,
              key
            )
          )
          ''',
        );

        await txn.execute(
          '''
          INSERT INTO app_data_v2 (
            user_id,
            key,
            value
          )
          SELECT
            '$_legacyUserId',
            key,
            value
          FROM app_data
          ''',
        );

        await txn.execute(
          '''
          DROP TABLE app_data
          ''',
        );

        await txn.execute(
          '''
          ALTER TABLE app_data_v2
          RENAME TO app_data
          ''',
        );

        // ------------------------------------------
        // WORKOUT LOGS
        // ------------------------------------------

        await txn.execute(
          '''
          ALTER TABLE workout_logs
          ADD COLUMN user_id TEXT
          NOT NULL
          DEFAULT '$_legacyUserId'
          ''',
        );

        // ------------------------------------------
        // CHAT MESSAGES
        // ------------------------------------------

        await txn.execute(
          '''
          ALTER TABLE chat_messages
          ADD COLUMN user_id TEXT
          NOT NULL
          DEFAULT '$_legacyUserId'
          ''',
        );
      },
    );

    await _createIndexes(
      db,
    );
  }

  // ==================================================
  // INDEXES
  // ==================================================

  Future<void> _createIndexes(
    Database db,
  ) async {
    await db.execute(
      '''
      CREATE INDEX IF NOT EXISTS
      idx_workout_logs_user
      ON workout_logs (
        user_id
      )
      ''',
    );

    await db.execute(
      '''
      CREATE INDEX IF NOT EXISTS
      idx_chat_messages_user
      ON chat_messages (
        user_id
      )
      ''',
    );
  }

  // ==================================================
  // LEGACY DATA
  // ==================================================

  Future<bool> hasLegacyData() async {
    final db =
        await database;

    final appDataCount =
        Sqflite.firstIntValue(
          await db.rawQuery(
            '''
            SELECT COUNT(*)
            FROM app_data
            WHERE user_id = ?
            ''',
            [
              _legacyUserId,
            ],
          ),
        ) ??
        0;

    final workoutCount =
        Sqflite.firstIntValue(
          await db.rawQuery(
            '''
            SELECT COUNT(*)
            FROM workout_logs
            WHERE user_id = ?
            ''',
            [
              _legacyUserId,
            ],
          ),
        ) ??
        0;

    final chatCount =
        Sqflite.firstIntValue(
          await db.rawQuery(
            '''
            SELECT COUNT(*)
            FROM chat_messages
            WHERE user_id = ?
            ''',
            [
              _legacyUserId,
            ],
          ),
        ) ??
        0;

    return appDataCount > 0 ||
        workoutCount > 0 ||
        chatCount > 0;
  }

  Future<void> claimLegacyData(
    String userId,
  ) async {
    final db =
        await database;

    await db.transaction(
      (txn) async {
        // ------------------------------------------
        // PROFILE / PLAN
        // ------------------------------------------

        final legacyRows =
            await txn.query(
          'app_data',
          where:
              'user_id = ?',
          whereArgs: [
            _legacyUserId,
          ],
        );

        for (final row in legacyRows) {
          await txn.insert(
            'app_data',
            {
              'user_id':
                  userId,

              'key':
                  row['key'],

              'value':
                  row['value'],
            },
            conflictAlgorithm:
                ConflictAlgorithm.ignore,
          );
        }

        await txn.delete(
          'app_data',
          where:
              'user_id = ?',
          whereArgs: [
            _legacyUserId,
          ],
        );

        // ------------------------------------------
        // WORKOUTS
        // ------------------------------------------

        await txn.update(
          'workout_logs',
          {
            'user_id':
                userId,
          },
          where:
              'user_id = ?',
          whereArgs: [
            _legacyUserId,
          ],
        );

        // ------------------------------------------
        // CHAT
        // ------------------------------------------

        await txn.update(
          'chat_messages',
          {
            'user_id':
                userId,
          },
          where:
              'user_id = ?',
          whereArgs: [
            _legacyUserId,
          ],
        );
      },
    );
  }

  // ==================================================
  // JSON APP DATA
  // ==================================================

  Future<void> _saveJson({
    required String userId,
    required String key,
    required Map<String, dynamic>
        value,
  }) async {
    final db =
        await database;

    await db.insert(
      'app_data',
      {
        'user_id':
            userId,

        'key':
            key,

        'value':
            jsonEncode(
          value,
        ),
      },
      conflictAlgorithm:
          ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, dynamic>?>
      _loadJson({
    required String userId,
    required String key,
  }) async {
    final db =
        await database;

    final rows =
        await db.query(
      'app_data',
      where:
          'user_id = ? AND key = ?',
      whereArgs: [
        userId,
        key,
      ],
      limit: 1,
    );

    if (rows.isEmpty) {
      return null;
    }

    return Map<String, dynamic>.from(
      jsonDecode(
        rows.first['value']
            as String,
      ),
    );
  }

  // ==================================================
  // PROFILE
  // ==================================================

  Future<void> saveProfile({
    required String userId,
    required UserProfile profile,
  }) {
    return _saveJson(
      userId:
          userId,
      key:
          'profile',
      value:
          profile.toJson(),
    );
  }

  Future<UserProfile?> loadProfile(
    String userId,
  ) async {
    final data =
        await _loadJson(
      userId:
          userId,
      key:
          'profile',
    );

    if (data == null) {
      return null;
    }

    return UserProfile.fromJson(
      data,
    );
  }

  // ==================================================
  // TRAINING PLAN
  // ==================================================

  Future<void> savePlan({
    required String userId,
    required TrainingPlan plan,
  }) {
    return _saveJson(
      userId:
          userId,
      key:
          'training_plan',
      value:
          plan.toJson(),
    );
  }

  Future<TrainingPlan?> loadPlan(
    String userId,
  ) async {
    final data =
        await _loadJson(
      userId:
          userId,
      key:
          'training_plan',
    );

    if (data == null) {
      return null;
    }

    return TrainingPlan.fromJson(
      data,
    );
  }

  // ==================================================
  // DELETE PROFILE + PLAN
  // ==================================================

  Future<void> deleteProfileAndPlan(
    String userId,
  ) async {
    final db =
        await database;

    await db.delete(
      'app_data',
      where:
          '''
          user_id = ?
          AND key IN (?, ?)
          ''',
      whereArgs: [
        userId,
        'profile',
        'training_plan',
      ],
    );
  }

  // ==================================================
  // WORKOUT LOGS
  // ==================================================

  Future<int> addWorkout({
    required String userId,
    required WorkoutEntry workout,
  }) async {
    final db =
        await database;

    final values =
        Map<String, dynamic>.from(
      workout.toStorageJson(),
    );

    // SQLite creates its own local ID.
    values.remove(
      'id',
    );

    values[
        'user_id'] = userId;

    if (workout.planExerciseKey.isNotEmpty) {
      // A retry after a successful local write must not log the exercise twice.
      return db.transaction((txn) async {
        final existing = await txn.query(
          'workout_logs',
          columns: ['id'],
          where: 'user_id = ? AND date = ? AND plan_exercise_key = ?',
          whereArgs: [userId, values['date'], workout.planExerciseKey],
          limit: 1,
        );
        if (existing.isNotEmpty) return existing.first['id'] as int;
        return txn.insert('workout_logs', values);
      });
    }

    return db.insert(
      'workout_logs',
      values,
    );
  }

  Future<List<WorkoutEntry>>
      loadWorkouts(
    String userId,
  ) async {
    final db =
        await database;

    final rows =
        await db.query(
      'workout_logs',
      where:
          'user_id = ?',
      whereArgs: [
        userId,
      ],
      orderBy:
          'date DESC, id DESC',
    );

    return rows.map(
      (row) {
        final cleaned =
            Map<String, dynamic>.from(
          row,
        );

        cleaned.remove(
          'user_id',
        );

        return WorkoutEntry.fromJson(
          cleaned,
        );
      },
    ).toList();
  }

  Future<void> deleteWorkout({
    required String userId,
    required int id,
  }) async {
    final db =
        await database;

    await db.delete(
      'workout_logs',
      where:
          'id = ? AND user_id = ?',
      whereArgs: [
        id,
        userId,
      ],
    );
  }

  // ==================================================
  // REPLACE ALL WORKOUTS FOR ONE USER
  //
  // Used when Firestore contains the cloud copy.
  // Existing SQLite workouts for this user are removed
  // and replaced by the downloaded cloud workouts.
  // ==================================================

  Future<void> replaceWorkouts({
    required String userId,
    required List<WorkoutEntry> workouts,
  }) async {
    final db =
        await database;

    await db.transaction(
      (txn) async {
        // Remove only this user's old local workouts.
        await txn.delete(
          'workout_logs',
          where:
              'user_id = ?',
          whereArgs: [
            userId,
          ],
        );

        // Insert the cloud workouts into SQLite.
        for (final workout in workouts) {
          final values =
              Map<String, dynamic>.from(
            workout.toStorageJson(),
          );

          // Firestore may contain an ID from another
          // phone's SQLite database.
          //
          // We deliberately remove it and allow this
          // device to create its own SQLite ID.
          values.remove(
            'id',
          );

          values[
              'user_id'] = userId;

          await txn.insert(
            'workout_logs',
            values,
          );
        }
      },
    );
  }

  // ==================================================
  // DELETE ALL WORKOUTS FOR ONE USER
  // ==================================================

  Future<void> clearWorkouts(
    String userId,
  ) async {
    final db =
        await database;

    await db.delete(
      'workout_logs',
      where:
          'user_id = ?',
      whereArgs: [
        userId,
      ],
    );
  }

  // ==================================================
  // CHAT
  // ==================================================

  Future<void> addChatMessage({
    required String userId,
    required String role,
    required String content,
  }) async {
    final db =
        await database;

    await db.insert(
      'chat_messages',
      {
        'user_id':
            userId,

        'role':
            role,

        'content':
            content,

        'created_at':
            DateTime.now()
                .toIso8601String(),
      },
    );
  }

  Future<List<Map<String, dynamic>>>
      loadChatMessages(
    String userId,
  ) async {
    final db =
        await database;

    final rows =
        await db.query(
      'chat_messages',
      where:
          'user_id = ?',
      whereArgs: [
        userId,
      ],
      orderBy:
          'id ASC',
    );

    return rows.map(
      (row) {
        final cleaned =
            Map<String, dynamic>.from(
          row,
        );

        cleaned.remove(
          'user_id',
        );

        return cleaned;
      },
    ).toList();
  }

  Future<void> clearChat(
    String userId,
  ) async {
    final db =
        await database;

    await db.delete(
      'chat_messages',
      where:
          'user_id = ?',
      whereArgs: [
        userId,
      ],
    );
  }

  // ==================================================
// REPLACE CHAT HISTORY FOR ONE USER
//
// Used when Firestore contains the cloud chat copy.
// ==================================================

Future<void> replaceChatMessages({
  required String userId,
  required List<Map<String, dynamic>> messages,
}) async {
  final db =
      await database;

  await db.transaction(
    (txn) async {
      // Remove only this user's existing chat.
      await txn.delete(
        'chat_messages',
        where:
            'user_id = ?',
        whereArgs: [
          userId,
        ],
      );

      // Insert downloaded cloud messages.
      for (final message in messages) {
        await txn.insert(
          'chat_messages',
          {
            'user_id':
                userId,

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
          },
        );
      }
    },
  );
}

  // ==================================================
  // DELETE ALL DATA FOR ONE USER
  // ==================================================

  Future<void> deleteAllUserData(
    String userId,
  ) async {
    final db =
        await database;

    await db.transaction(
      (txn) async {
        await txn.delete(
          'app_data',
          where:
              'user_id = ?',
          whereArgs: [
            userId,
          ],
        );

        await txn.delete(
          'workout_logs',
          where:
              'user_id = ?',
          whereArgs: [
            userId,
          ],
        );

        await txn.delete(
          'chat_messages',
          where:
              'user_id = ?',
          whereArgs: [
            userId,
          ],
        );
      },
    );
  }
}

import 'dart:io';

import 'package:fitcoach_ai/data/local_database.dart';
import 'package:fitcoach_ai/models/workout_entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const oldWorkoutTable = '''
  CREATE TABLE workout_logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    date TEXT NOT NULL, exercise TEXT NOT NULL, category TEXT NOT NULL,
    sets INTEGER NOT NULL DEFAULT 0, reps INTEGER NOT NULL DEFAULT 0,
    weight REAL NOT NULL DEFAULT 0, volume REAL NOT NULL DEFAULT 0,
    duration INTEGER NOT NULL DEFAULT 0, distance REAL NOT NULL DEFAULT 0,
    notes TEXT NOT NULL DEFAULT ''
  )
''';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory temporary;
  late String databasePath;
  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('fitcoach-plan-log-');
    databasePath = path.join(temporary.path, 'fitcoach.db');
  });
  tearDown(() async => temporary.delete(recursive: true));

  for (final oldVersion in [1, 2]) {
    test(
        'upgrades version $oldVersion without losing workouts, profile or chat',
        () async {
      final old = await databaseFactory.openDatabase(databasePath,
          options: OpenDatabaseOptions(
            version: oldVersion,
            onCreate: (db, _) async {
              await db.execute(oldWorkoutTable);
              await db.execute(
                  'CREATE TABLE app_data (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
              await db.execute(
                  'CREATE TABLE chat_messages (id INTEGER PRIMARY KEY AUTOINCREMENT, role TEXT NOT NULL, content TEXT NOT NULL, created_at TEXT NOT NULL)');
              if (oldVersion == 2) {
                await db.execute(
                    "ALTER TABLE workout_logs ADD COLUMN user_id TEXT NOT NULL DEFAULT 'member-a'");
                await db.execute(
                    "ALTER TABLE chat_messages ADD COLUMN user_id TEXT NOT NULL DEFAULT 'member-a'");
                await db.execute('DROP TABLE app_data');
                await db.execute(
                    'CREATE TABLE app_data (user_id TEXT NOT NULL, key TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY (user_id, key))');
              }
            },
          ));
      await old.insert('workout_logs', {
        'exercise': 'Existing bench press',
        'category': 'Strength',
        'date': '2026-10-24',
        'sets': 3,
        'reps': 8,
        'weight': 45,
        'volume': 1080,
      });
      await old.insert('app_data', {
        if (oldVersion == 2) 'user_id': 'member-a',
        'key': 'profile',
        'value': '{"name":"Existing member"}',
      });
      await old.insert('chat_messages', {
        'role': 'assistant',
        'content': 'Existing coach message',
        'created_at': '2026-10-24',
      });
      await old.close();

      final store = LocalDatabase.atPath(databasePath);
      final db = await store.database;
      addTearDown(db.close);
      expect(await db.getVersion(), 3);
      final userId = oldVersion == 1 ? 'legacy' : 'member-a';
      final entries = await store.loadWorkouts(userId);
      expect(entries.single.exercise, 'Existing bench press');
      expect(entries.single.volume, 1080);
      expect(entries.single.planExerciseKey, isEmpty);
      expect((await db.query('app_data')).single['value'],
          '{"name":"Existing member"}');
      expect((await db.query('chat_messages')).single['content'],
          'Existing coach message');
      final columns = await db.rawQuery('PRAGMA table_info(workout_logs)');
      expect(columns.any((column) => column['name'] == 'plan_exercise_key'),
          isTrue);
    });
  }

  test(
      'fresh database stores plan links, deduplicates retries and isolates users and dates',
      () async {
    final store = LocalDatabase.atPath(databasePath);
    final db = await store.database;
    addTearDown(db.close);
    final first = WorkoutEntry(
        date: DateTime(2026, 10, 25),
        exercise: 'Barbell Bench Press',
        category: 'Strength',
        sets: 3,
        reps: 8,
        weight: 40,
        volume: 960,
        planExerciseKey: 'day-1-exercise-1');
    final id = await store.addWorkout(userId: 'member-a', workout: first);
    expect(await store.addWorkout(userId: 'member-a', workout: first), id);
    expect((await store.loadWorkouts('member-a')).length, 1);
    await store.addWorkout(userId: 'member-b', workout: first);
    await store.addWorkout(
        userId: 'member-a',
        workout: WorkoutEntry.fromJson({
          ...first.toStorageJson(),
          'date': '2026-10-26',
        }));
    expect((await store.loadWorkouts('member-a')).length, 2);
    expect((await store.loadWorkouts('member-b')).single.planExerciseKey,
        first.planExerciseKey);
    await store.deleteWorkout(userId: 'member-a', id: id);
    final replacementId =
        await store.addWorkout(userId: 'member-a', workout: first);
    expect(replacementId, isNot(id));

    // Simulate the existing Firestore download/replace path on another account.
    final cloudEntries = (await store.loadWorkouts('member-a'))
        .map((entry) => WorkoutEntry.fromJson(entry.toStorageJson()))
        .toList();
    await store.replaceWorkouts(userId: 'member-c', workouts: cloudEntries);
    expect(
        (await store.loadWorkouts('member-c'))
            .map((entry) => entry.planExerciseKey),
        everyElement(first.planExerciseKey));
    expect((await store.loadWorkouts('member-b')).length, 1);

    await db.close();
    final reopened = LocalDatabase.atPath(databasePath);
    final reopenedDb = await reopened.database;
    addTearDown(reopenedDb.close);
    expect(
        (await reopened.loadWorkouts('member-a'))
            .every((entry) => entry.planExerciseKey == first.planExerciseKey),
        isTrue);
    expect((await reopened.loadWorkouts('member-a')).first.volume, 960);
  });
}

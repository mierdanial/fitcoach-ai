// Training session management in the app.

import 'package:fitcoach_ai/platform/screens/role_gate.dart';
import 'package:fitcoach_ai/platform/screens/training_screens.dart';
import 'package:fitcoach_ai/platform/training_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';
import 'support/platform_fake.dart';

Map<String, dynamic> exerciseJson(String id, String name, String category, String measure, {bool custom = false}) => {
      'id': id,
      'name': name,
      'category': category,
      'measure': measure,
      'muscle_group': category == 'chest' ? 'Chest, triceps' : 'Heart and lungs',
      'equipment': 'Barbell',
      'description': '',
      'instructions': '',
      'custom': custom,
    };

final library = [
  exerciseJson('bench', 'Bench Press', 'chest', 'weight_reps'),
  exerciseJson('run', 'Treadmill Run', 'cardio', 'duration_distance'),
  exerciseJson('plank', 'Plank', 'core', 'duration'),
];

Map<String, dynamic> sessionJson(String id,
        {String status = 'in_progress',
        String attendance = 'unknown',
        bool canEdit = true,
        String? privateNotes = '',
        List<Map<String, dynamic>> exercises = const [],
        String client = 'Dina Client',
        String trainer = 'Adam Trainer',
        String? appointmentId}) =>
    {
      'id': id,
      'workspace_id': 'w1',
      'workspace_name': 'Iron House',
      'timezone': 'Asia/Kuala_Lumpur',
      'trainer_member_id': 't1',
      'trainer_name': trainer,
      'client_member_id': 'c1',
      'client_name': client,
      'appointment_id': appointmentId,
      'starts_at': '2026-12-05T02:00:00Z',
      'ends_at': '2026-12-05T03:00:00Z',
      'local_start': '2026-12-05T10:00:00',
      'local_end': '2026-12-05T11:00:00',
      'duration_minutes': 60,
      'session_type': 'personal_training',
      'status': status,
      'attendance': attendance,
      'notes': '',
      'trainer_feedback': status == 'completed' ? 'Great control on the last set.' : '',
      'private_notes': privateNotes,
      'shared_with_client': status == 'completed',
      'can_edit': canEdit,
      'exercise_count': exercises.length,
      'set_count': exercises.fold<int>(0, (n, e) => n + (e['sets'] as List).length),
      'total_volume_kg': 1240.0,
      'exercises': exercises,
      'completed_at': null,
      'created_at': '2026-12-05T02:00:00Z',
      'updated_at': '2026-12-05T02:00:00Z',
    };

final benchDone = {
  'exercise_id': 'bench',
  'exercise_name': 'Bench Press',
  'measure': 'weight_reps',
  'position': 0,
  'rest_seconds': 90,
  'notes': '',
  'sets': [
    {'set_number': 1, 'reps': 12, 'weight_kg': 40.0, 'duration_seconds': null, 'distance_m': null},
    {'set_number': 2, 'reps': 10, 'weight_kg': 40.0, 'duration_seconds': null, 'distance_m': null},
    {'set_number': 3, 'reps': 8, 'weight_kg': 45.0, 'duration_seconds': null, 'distance_m': null},
  ],
};

Map<String, dynamic> summaryJson({List<Map<String, dynamic>> toRecord = const [], List<Map<String, dynamic>> byTrainer = const []}) => {
      'total': 3,
      'completed': 2,
      'drafts': 1,
      'missed': 0,
      'cancelled': 0,
      'attended': 2,
      'late': 0,
      'no_show': 0,
      'attendance_rate': 1.0,
      'by_trainer': byTrainer,
      'by_client': [
        {'member_id': 'c1', 'name': 'Dina Client', 'completed': 2, 'missed': 0, 'last_session_at': null}
      ],
      'recent': [],
      'to_record': toRecord,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initialiseTestFirebase);

  test('sets read the way trainers write them', () {
    expect(formatSet(SetData(weightKg: 40, reps: 12)), '40 kg × 12');
    expect(formatSet(SetData(weightKg: 42.5, reps: 8)), '42.5 kg × 8');
    expect(formatSet(SetData(durationSeconds: 1200, distanceM: 2500)), '20 min · 2.5 km');
    expect(formatSet(SetData(durationSeconds: 45)), '45 s');
    expect(formatSet(SetData(reps: 15)), '15 reps');
    expect(SetData(weightKg: 40).problem('weight_reps'), 'reps');
    expect(SetData(distanceM: 2000).problem('duration_distance'), isNull);
  });

  testWidgets('trainer records exercises set by set, saves a draft and completes it', (tester) async {
    final server = FakePlatformServer();
    Map<String, dynamic>? saved;
    String? completedWith;
    var current = sessionJson('s1');
    server.routes['GET /workspaces/w1/training-sessions/s1'] = (_) => current;
    server.routes['GET /workspaces/w1/exercises'] = (_) => library;
    server.routes['PUT /workspaces/w1/training-sessions/s1'] = (body) {
      saved = body;
      return current = sessionJson('s1', exercises: [
        for (final (i, e) in (body!['exercises'] as List).indexed)
          {
            'exercise_id': e['exercise_id'],
            'exercise_name': e['exercise_id'] == 'bench' ? 'Bench Press' : 'Treadmill Run',
            'measure': e['exercise_id'] == 'bench' ? 'weight_reps' : 'duration_distance',
            'position': i,
            'rest_seconds': e['rest_seconds'],
            'notes': e['notes'],
            'sets': [
              for (final (n, s) in (e['sets'] as List).indexed)
                {'set_number': n + 1, 'reps': s['reps'], 'weight_kg': s['weight_kg'],
                 'duration_seconds': s['duration_seconds'], 'distance_m': s['distance_m']}
            ],
          }
      ]);
    };
    server.routes['POST /workspaces/w1/training-sessions/s1/complete'] = (body) {
      completedWith = body!['attendance'] as String;
      return current = sessionJson('s1', status: 'completed', attendance: 'attended', exercises: [benchDone]);
    };

    await pumpPlatform(tester, server, const SessionEditorScreen(workspaceId: 'w1', sessionId: 's1'),
        size: const Size(420, 3000));
    expect(find.text('No exercises yet'), findsOneWidget);

    // Add Bench Press by searching.
    await tester.tap(find.text('Add exercise'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('exercise-search')), 'bench');
    await tester.pumpAndSettle();
    expect(find.text('Treadmill Run'), findsNothing);
    await tester.tap(find.text('Bench Press'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('ex0-set0-kg')), '40');
    await tester.enterText(find.byKey(const Key('ex0-set0-reps')), '12');
    await tester.tap(find.text('Add set'));
    await tester.pump();
    await tester.tap(find.text('Add set'));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('ex0-set1-reps')), '10');
    await tester.enterText(find.byKey(const Key('ex0-set2-kg')), '45');
    await tester.enterText(find.byKey(const Key('ex0-set2-reps')), '8');

    // Add a run (time and distance), then move it to the top.
    await tester.tap(find.text('Add').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('exercise-search')), 'treadmill');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Treadmill Run'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ex1-set0-min')), '20');
    await tester.enterText(find.byKey(const Key('ex1-set0-km')), '2.5');
    await tester.tap(find.byTooltip('Move Treadmill Run up'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('1. Treadmill Run')).dy,
        lessThan(tester.getTopLeft(find.text('2. Bench Press')).dy));

    await tester.tap(find.text('Save as draft'));
    await tester.pumpAndSettle();
    expect(saved!['exercises'], [
      {'exercise_id': 'run', 'notes': '', 'sets': [{'duration_seconds': 1200, 'distance_m': 2500.0}]},
      {
        'exercise_id': 'bench',
        'notes': '',
        'sets': [
          {'reps': 12, 'weight_kg': 40.0},
          {'reps': 10, 'weight_kg': 40.0}, // the added set copied the weight
          {'reps': 8, 'weight_kg': 45.0},
        ]
      },
    ]);
    expect(find.text('Saved.'), findsOneWidget);

    await tester.tap(find.text('Complete session'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('On time'));
    await tester.pumpAndSettle();
    expect(completedWith, 'attended');
    expect(find.text('Session completed and shared with the client.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an incomplete set is caught before saving', (tester) async {
    final server = FakePlatformServer();
    server.routes['GET /workspaces/w1/training-sessions/s1'] = (_) => sessionJson('s1');
    server.routes['GET /workspaces/w1/exercises'] = (_) => library;
    await pumpPlatform(tester, server, const SessionEditorScreen(workspaceId: 'w1', sessionId: 's1'),
        size: const Size(420, 2400));
    await tester.tap(find.text('Add exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bench Press'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ex0-set0-kg')), '40');
    await tester.tap(find.text('Save as draft'));
    await tester.pumpAndSettle();
    expect(find.text('Bench Press, set 1: add reps.'), findsOneWidget);
    expect(server.requests.where((r) => r.startsWith('PUT')), isEmpty);
  });

  testWidgets('trainer adds a custom exercise from the picker', (tester) async {
    final server = FakePlatformServer();
    Map<String, dynamic>? created;
    server.routes['GET /workspaces/w1/training-sessions/s1'] = (_) => sessionJson('s1');
    server.routes['GET /workspaces/w1/exercises'] = (_) => library;
    server.routes['POST /workspaces/w1/exercises'] = (body) {
      created = body;
      return exerciseJson('sled', 'Sled Push', 'full_body', 'weight_reps', custom: true);
    };
    await pumpPlatform(tester, server, const SessionEditorScreen(workspaceId: 'w1', sessionId: 's1'),
        size: const Size(420, 2400));
    await tester.tap(find.text('Add exercise'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('exercise-search')), 'Sled Push');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add "Sled Push" as a custom exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(created!['name'], 'Sled Push');
    expect(find.text('1. Sled Push'), findsOneWidget);
  });

  testWidgets('trainer records a session from a past appointment', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(accountType: 'personal_trainer', home: 'solo_trainer', homeWorkspaceId: 'w1',
          memberships: [membershipJson('owner', type: 'solo'), membershipJson('trainer', type: 'solo')]);
    Map<String, dynamic>? createdWith;
    server.routes['GET /workspaces/w1/training-summary'] = (_) => summaryJson(toRecord: [
          {
            'appointment_id': 'a1',
            'client_member_id': 'c1',
            'client_name': 'Dina Client',
            'status': 'confirmed',
            'starts_at': '2026-12-05T02:00:00Z',
            'local_start': '2026-12-05T10:00:00',
            'duration_minutes': 60,
          }
        ]);
    server.routes['GET /workspaces/w1/training-sessions'] = (_) => [];
    server.routes['POST /workspaces/w1/training-sessions'] = (body) {
      createdWith = body;
      return sessionJson('s9', appointmentId: 'a1');
    };
    server.routes['GET /workspaces/w1/training-sessions/s9'] = (_) => sessionJson('s9', appointmentId: 'a1');
    await pumpPlatform(tester, server, const RoleGate(), size: const Size(420, 2000));
    await tester.tap(find.widgetWithText(NavigationDestination, 'Training'));
    await tester.pumpAndSettle();
    expect(find.text('Sessions to record (1)'), findsOneWidget);
    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();
    expect(createdWith, {'appointment_id': 'a1', 'session_type': 'personal_training'});
    expect(find.text('From an appointment'), findsOneWidget);
  });

  testWidgets('gym admin sees activity and read-only sessions without private notes', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(accountType: 'gym_staff', home: 'gym_admin', homeWorkspaceId: 'w1',
          memberships: [membershipJson('manager')]);
    server.routes['GET /workspaces/w1/training-summary'] = (_) => summaryJson(byTrainer: [
          {'member_id': 't1', 'name': 'Adam Trainer', 'completed': 2, 'missed': 1, 'drafts': 0}
        ]);
    server.routes['GET /workspaces/w1/members?role=trainer'] = (_) => [memberJson('t1', 'Adam Trainer', 'trainer')];
    server.routes['GET /workspaces/w1/training-sessions'] = (_) =>
        [sessionJson('s1', status: 'completed', attendance: 'attended', canEdit: false, privateNotes: null)];
    server.routes['GET /workspaces/w1/training-sessions/s1'] = (_) => sessionJson('s1',
        status: 'completed', attendance: 'attended', canEdit: false, privateNotes: null, exercises: [benchDone]);
    await pumpPlatform(tester, server, const RoleGate(), size: const Size(420, 2400));
    await tester.tap(find.widgetWithText(NavigationDestination, 'Training'));
    await tester.pumpAndSettle();
    expect(find.text('New session'), findsNothing); // admins don't record sessions
    expect(find.text('By trainer'), findsOneWidget);
    expect(find.text('1 missed'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);

    await tester.tap(find.byKey(const Key('trainer-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adam Trainer').last);
    await tester.pumpAndSettle();
    expect(server.requests.where((r) => r.contains('trainer_member_id=t1')), isNotEmpty);

    await tester.tap(find.byType(SessionTile).first);
    await tester.pumpAndSettle();
    expect(find.text('Set 3'), findsOneWidget);
    expect(find.text('45 kg × 8'), findsOneWidget);
    expect(find.text('Private notes'), findsNothing);
    expect(find.text('Save changes'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('client reviews their training and consistency', (tester) async {
    final server = FakePlatformServer();
    server.routes['GET /me/training'] = (_) => {
          'consistency': {
            'total_completed': 7,
            'this_month': 3,
            'weekly_counts': [0, 1, 2, 1, 0, 1, 1, 2],
            'week_streak': 3,
            'last_session_at': '2026-12-05T02:00:00Z',
          },
          'sessions': [
            sessionJson('s1', status: 'completed', attendance: 'attended', canEdit: false, privateNotes: null,
                exercises: [benchDone])
          ],
        };
    await pumpPlatform(tester, server, const MyTrainingScreen(), size: const Size(420, 1800));
    expect(find.text('3'), findsWidgets);
    expect(find.text('week streak'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    await tester.tap(find.textContaining('with Adam Trainer'));
    await tester.pumpAndSettle();
    expect(find.text('Great control on the last set.'), findsOneWidget);
    expect(find.text('40 kg × 12'), findsOneWidget);
    expect(find.text('Rest 1:30'), findsOneWidget);
    expect(find.text('Private notes'), findsNothing);
  });

  testWidgets('dashboard sends trainers to sessions they still have to record', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(accountType: 'personal_trainer', home: 'solo_trainer', homeWorkspaceId: 'w1',
          memberships: [membershipJson('owner', type: 'solo'), membershipJson('trainer', type: 'solo')]);
    server.routes['GET /workspaces/w1/dashboard'] =
        (_) => {...dashboardJson(type: 'solo'), 'sessions_to_record': 2, 'draft_sessions': 1};
    server.routes['GET /workspaces/w1/training-summary'] = (_) => summaryJson();
    server.routes['GET /workspaces/w1/training-sessions'] = (_) => [];
    await pumpPlatform(tester, server, const RoleGate(), size: const Size(420, 2000));
    expect(find.text('2 past sessions to record'), findsOneWidget);
    expect(find.text('1 draft session to finish'), findsOneWidget);
    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();
    expect(find.text('Record what your clients did, set by set.'), findsOneWidget);
  });
}

// Client fitness progression in the app: trainer and client views, charts,
// goals, private photos and gym analytics.

import 'dart:convert';

import 'package:fitcoach_ai/platform/platform_api.dart';
import 'package:fitcoach_ai/platform/platform_controller.dart';
import 'package:fitcoach_ai/platform/screens/clients_screen.dart';
import 'package:fitcoach_ai/platform/screens/progress_screens.dart';
import 'package:fitcoach_ai/platform/screens/workspace_dashboard_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/platform_fake.dart';

const base = '/workspaces/w1/clients/c1/progress';

final pngBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=');

Map<String, dynamic> overviewJson({bool consent = false, String viewer = 'trainer'}) => {
      'client_member_id': 'c1',
      'client_name': 'Dina Client',
      'viewer': viewer,
      'latest': {
        'weight_kg': {'value': 80.5, 'date': '2026-12-01', 'previous': 82.0, 'previous_date': '2026-11-01'},
      },
      'latest_measurement_date': '2026-12-01',
      'measurement_count': 2,
      'completed_sessions': 3,
      'consistency': {'weekly_counts': [0, 1, 1, 1], 'week_streak': 3, 'total_completed': 3, 'this_month': 1},
      'active_goals': 1,
      'completed_goals': 0,
      'photo_consent': consent,
      'updates': [
        {'kind': 'measurement', 'date': '2026-12-01', 'text': 'Measurements recorded by Adam Trainer'},
      ],
    };

Map<String, dynamic> measurementJson(String id, String date,
        {double? weight, double? waist, String by = 'trainer', bool canEdit = true}) =>
    {
      'id': id,
      'measured_on': date,
      'weight_kg': weight,
      'body_fat_pct': null,
      'waist_cm': waist,
      'chest_cm': null,
      'arm_left_cm': null,
      'arm_right_cm': null,
      'thigh_left_cm': null,
      'thigh_right_cm': null,
      'hip_cm': null,
      'notes': '',
      'recorded_by_role': by,
      'recorded_by_name': by == 'trainer' ? 'Adam Trainer' : 'Dina Client',
      'can_edit': canEdit,
      'created_at': '${date}T09:00:00Z',
    };

Map<String, dynamic> goalJson(String id, String title,
        {String category = 'body_weight',
        String status = 'in_progress',
        double? start = 82,
        double? target = 75,
        double? current = 80.5,
        double? pct = 21.4,
        String unit = 'kg',
        List<Map<String, dynamic>> updates = const []}) =>
    {
      'id': id,
      'category': category,
      'title': title,
      'description': '',
      'exercise_id': null,
      'exercise_name': null,
      'unit': unit,
      'start_value': start,
      'target_value': target,
      'current_value': current,
      'progress_pct': pct,
      'start_date': '2026-11-01',
      'target_date': null,
      'status': status,
      'completed_at': null,
      'updates': updates,
    };

Map<String, dynamic> photoJson(String id, String view, String date, {bool canDelete = true}) => {
      'id': id,
      'view': view,
      'custom_label': '',
      'taken_on': date,
      'notes': '',
      'uploaded_by_role': 'client',
      'can_delete': canDelete,
      'content_type': 'image/png',
      'byte_size': 68,
      'created_at': '${date}T09:00:00Z',
    };

Map<String, dynamic> historyJson() => {
      'exercise_id': 'bench',
      'exercise_name': 'Bench Press',
      'measure': 'weight_reps',
      'excluded': 1,
      'sessions': [
        {'session_id': 's1', 'date': '2026-11-01', 'sets': 3, 'reps': 24, 'top_weight_kg': 60.0, 'top_set_reps': 8,
          'volume_kg': 1440.0, 'estimated_1rm_kg': 76.0},
        {'session_id': 's2', 'date': '2026-11-15', 'sets': 3, 'reps': 24, 'top_weight_kg': 65.0, 'top_set_reps': 8,
          'volume_kg': 1560.0, 'estimated_1rm_kg': 82.3},
        {'session_id': 's3', 'date': '2026-12-01', 'sets': 4, 'reps': 30, 'top_weight_kg': 62.5, 'top_set_reps': 6,
          'volume_kg': 1875.0, 'estimated_1rm_kg': 75.0},
      ],
      'summary': {
        'metric': 'top_weight_kg',
        'current': 62.5,
        'previous': 65.0,
        'best': 65.0,
        'best_date': '2026-11-15',
        'best_volume_kg': 1875.0,
        'best_estimated_1rm_kg': 82.3,
      },
      'records': [
        {'date': '2026-11-15', 'value': 65.0, 'session_id': 's2'},
      ],
    };

FakePlatformServer progressServer({bool consent = false, String viewer = 'trainer'}) {
  final server = FakePlatformServer();
  server.routes['GET $base/overview'] = (_) => overviewJson(consent: consent, viewer: viewer);
  server.routes['GET $base/notes'] = (_) => [
        {'id': 'n1', 'body': 'Good squat depth now.', 'visible_to_client': true, 'author_name': 'Adam Trainer',
          'created_at': '2026-12-02T09:00:00Z'},
        if (viewer == 'trainer')
          {'id': 'n2', 'body': 'Watch the left knee.', 'visible_to_client': false, 'author_name': 'Adam Trainer',
            'created_at': '2026-12-03T09:00:00Z'},
      ];
  server.routes['GET $base/measurements'] = (_) => [
        measurementJson('ms1', '2026-11-01', weight: 82, waist: 90, by: 'client', canEdit: viewer == 'client'),
        measurementJson('ms2', '2026-12-01', weight: 80.5, waist: 88, canEdit: viewer == 'trainer'),
      ];
  server.routes['GET $base/exercises'] = (_) => [
        {'exercise_id': 'bench', 'exercise_name': 'Bench Press', 'measure': 'weight_reps', 'sessions': 3},
      ];
  server.routes['GET $base/exercises/bench'] = (_) => historyJson();
  server.routes['GET $base/goals'] = (_) => [
        goalJson('g1', 'Reach 75 kg'),
        goalJson('g2', 'Sleep better', category: 'general', start: null, target: null, current: null, pct: null, unit: ''),
      ];
  server.routes['GET $base/consent'] = (_) => {'progress_photos': consent, 'granted_at': null};
  server.routes['GET $base/photos'] = (_) => [
        photoJson('p1', 'front', '2026-11-01'),
        photoJson('p2', 'front', '2026-12-01'),
      ];
  server.routes['GET $base/photos/p1/image'] = (_) => http.Response.bytes(pngBytes, 200, headers: {'content-type': 'image/png'});
  server.routes['GET $base/photos/p2/image'] = (_) => http.Response.bytes(pngBytes, 200, headers: {'content-type': 'image/png'});
  return server;
}

Widget trainerView() => const ClientProgressScreen(
    workspaceId: 'w1', clientMemberId: 'c1', clientName: 'Dina Client', isTrainer: true);

Widget clientView() => const ClientProgressScreen(
    workspaceId: 'w1', clientMemberId: 'c1', clientName: 'Dina Client', isTrainer: false);

Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  await tester.dragUntilVisible(finder, find.byType(ListView).first, const Offset(0, -250));
  await tester.pumpAndSettle();
}

Future<void> openTab(WidgetTester tester, String name) async {
  await tester.tap(find.widgetWithText(Tab, name));
  await tester.pumpAndSettle();
}

void main() {
  group('Overview', () {
    testWidgets('trainer sees latest values with change, updates and private notes', (tester) async {
      final server = progressServer();
      await pumpPlatform(tester, server, trainerView());

      expect(find.text('Dina Client'), findsOneWidget);
      expect(find.text('80.5 kg'), findsOneWidget);
      expect(find.text('-1.5 kg since 1 Nov'), findsOneWidget);
      expect(find.textContaining('3 completed training sessions'), findsOneWidget);
      expect(find.text('Measurements recorded by Adam Trainer'), findsOneWidget);
      expect(find.textContaining('Watch the left knee.'), findsOneWidget);
      expect(find.textContaining('· private'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('trainer adds a note that the client cannot read', (tester) async {
      final server = progressServer();
      Map<String, dynamic>? sent;
      server.routes['POST $base/notes'] = (body) {
        sent = body;
        return {'id': 'n3', 'body': body!['body'], 'visible_to_client': body['visible_to_client'],
          'author_name': 'Adam Trainer', 'created_at': '2026-12-04T09:00:00Z'};
      };
      await pumpPlatform(tester, server, trainerView());

      await tester.tap(find.text('Add note'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Ready for heavier squats.');
      await tester.tap(find.text('Client can read this'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(sent, {'body': 'Ready for heavier squats.', 'visible_to_client': false});
      expect(server.requests.where((r) => r == 'GET $base/notes').length, 2, reason: 'notes reload after saving');
    });

    testWidgets('client sees "My progress" and cannot add notes', (tester) async {
      await pumpPlatform(tester, progressServer(viewer: 'client'), clientView());
      expect(find.text('My progress'), findsOneWidget);
      expect(find.text('Notes from your trainer'), findsOneWidget);
      expect(find.text('Add note'), findsNothing);
    });
  });

  group('Body measurements', () {
    testWidgets('chart, compare table and who recorded each entry', (tester) async {
      await pumpPlatform(tester, progressServer(), trainerView());
      await openTab(tester, 'Body');

      expect(find.text('Body weight over time'), findsOneWidget);
      expect(find.textContaining('change -1.5 kg'), findsOneWidget);
      await scrollTo(tester, find.byTooltip('Measurement actions'));
      expect(find.text('Entered by client'), findsOneWidget);
      expect(find.text('Trainer: Adam Trainer'), findsOneWidget);
      // Only the trainer's own entry can be corrected by the trainer.
      expect(find.byTooltip('Measurement actions'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a single reading shows a message, not a trend line', (tester) async {
      final server = progressServer();
      server.routes['GET $base/measurements'] = (_) => [measurementJson('ms2', '2026-12-01', weight: 80.5)];
      await pumpPlatform(tester, server, trainerView());
      await openTab(tester, 'Body');

      expect(find.textContaining('Only one body weight reading so far'), findsOneWidget);
      await tester.tap(find.byKey(const Key('field-chest_cm')));
      await tester.pumpAndSettle();
      expect(find.text('No chest recorded in this period.'), findsOneWidget);
    });

    testWidgets('date range filter asks the server for that period', (tester) async {
      final server = progressServer();
      await pumpPlatform(tester, server, trainerView());
      await openTab(tester, 'Body');
      await tester.tap(find.text('3 months'));
      await tester.pumpAndSettle();
      expect(server.requests.any((r) => r.startsWith('GET $base/measurements?from=')), isTrue);
    });

    testWidgets('recording a measurement sends only the values entered', (tester) async {
      final server = progressServer();
      Map<String, dynamic>? sent;
      server.routes['POST $base/measurements'] = (body) {
        sent = body;
        return measurementJson('ms3', '2026-12-06', weight: 79.8);
      };
      await pumpPlatform(tester, server, trainerView());
      await openTab(tester, 'Body');

      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter at least one measurement.'), findsOneWidget);
      expect(sent, isNull);

      await tester.enterText(find.byKey(const Key('m-weight_kg')), '79,8');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(sent!['weight_kg'], 79.8);
      expect(sent!['waist_cm'], isNull);
      expect(sent!['measured_on'], isA<String>());
    });
  });

  group('Strength', () {
    testWidgets('shows previous, latest, best and personal records', (tester) async {
      final server = progressServer();
      await pumpPlatform(tester, server, trainerView());
      await openTab(tester, 'Strength');

      expect(server.requests, contains('GET $base/exercises/bench'));
      expect(find.text('Previous'), findsOneWidget);
      expect(find.text('65 kg'), findsWidgets);
      expect(find.text('62.5 kg'), findsOneWidget);
      expect(find.text('1875 kg'), findsOneWidget);
      expect(find.text('82.3 kg'), findsOneWidget);
      expect(find.textContaining('1 older session was recorded differently'), findsOneWidget);
      expect(find.text('Heaviest set per session'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no recorded training shows an empty state', (tester) async {
      final server = progressServer();
      server.routes['GET $base/exercises'] = (_) => [];
      await pumpPlatform(tester, server, trainerView());
      await openTab(tester, 'Strength');
      expect(find.text('No training recorded yet'), findsOneWidget);
    });
  });

  group('Goals', () {
    testWidgets('percent only where it means something', (tester) async {
      await pumpPlatform(tester, progressServer(), trainerView());
      await openTab(tester, 'Goals');

      expect(find.text('Reach 75 kg'), findsOneWidget);
      expect(find.textContaining('21.4% · now 80.5 kg'), findsOneWidget);
      expect(find.text('Sleep better'), findsOneWidget);
      expect(find.textContaining('Tracked with notes'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('trainer creates a goal', (tester) async {
      final server = progressServer();
      Map<String, dynamic>? sent;
      server.routes['POST $base/goals'] = (body) {
        sent = body;
        return goalJson('g3', body!['title'] as String);
      };
      await pumpPlatform(tester, server, trainerView());
      await openTab(tester, 'Goals');

      await tester.tap(find.text('New goal'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('goal-title')), 'Waist under 85');
      await tester.tap(find.byKey(const Key('goal-category')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Waist').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('goal-target')), '85');
      await tester.tap(find.text('Create goal'));
      await tester.pumpAndSettle();

      expect(sent, {'category': 'waist', 'title': 'Waist under 85', 'description': '', 'target_value': 85.0});
    });

    testWidgets('trainer changes status; client only reads it', (tester) async {
      final server = progressServer();
      server.routes['GET $base/goals/g1'] = (_) => goalJson('g1', 'Reach 75 kg');
      Map<String, dynamic>? sent;
      server.routes['PATCH $base/goals/g1'] = (body) {
        sent = body;
        return goalJson('g1', 'Reach 75 kg', status: 'paused', updates: [
          {'note': '', 'from_status': 'in_progress', 'to_status': 'paused', 'author_name': 'Adam Trainer',
            'at': '2026-12-06T09:00:00Z', 'value': null},
        ]);
      };
      await pumpPlatform(tester, server, trainerView());
      await openTab(tester, 'Goals');
      await tester.tap(find.text('Reach 75 kg'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Paused'));
      await tester.pumpAndSettle();

      expect(sent, {'status': 'paused'});
      expect(find.text('Status: In progress → Paused'), findsOneWidget);
    });

    testWidgets('client cannot create goals', (tester) async {
      await pumpPlatform(tester, progressServer(viewer: 'client'), clientView());
      await openTab(tester, 'Goals');
      expect(find.text('New goal'), findsNothing);
    });
  });

  group('Photos', () {
    testWidgets('trainer without consent sees a lock and no photos are requested', (tester) async {
      final server = progressServer(consent: false);
      await pumpPlatform(tester, server, trainerView());
      await openTab(tester, 'Photos');

      expect(find.text('Photos need the client\'s permission'), findsOneWidget);
      expect(find.text('Add photo'), findsNothing);
      expect(server.requests.where((r) => r.contains('/photos')), isEmpty);
    });

    testWidgets('client gallery loads images through the private endpoint and compares two', (tester) async {
      final server = progressServer(consent: true, viewer: 'client');
      await pumpPlatform(tester, server, clientView());
      await openTab(tester, 'Photos');

      expect(find.byKey(const Key('photo-consent')), findsOneWidget);
      expect(server.requests, containsAll(['GET $base/photos/p1/image', 'GET $base/photos/p2/image']));
      expect(find.text('1 Nov 2026'), findsOneWidget);
      expect(find.text('1 Dec 2026'), findsOneWidget);

      await tester.tap(find.byKey(const Key('photo-p2')));
      await tester.tap(find.byKey(const Key('photo-p1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compare before and after'));
      await tester.pumpAndSettle();

      expect(find.text('Before'), findsOneWidget);
      expect(find.text('After'), findsOneWidget);
      // Ordered by date, whatever order they were picked in.
      final before = tester.getTopLeft(find.text('1 Nov 2026 · Front'));
      final after = tester.getTopLeft(find.text('1 Dec 2026 · Front'));
      expect(before.dx, lessThan(after.dx));
    });

    testWidgets('client withdraws consent and deletes all photos', (tester) async {
      final server = progressServer(consent: true, viewer: 'client');
      Map<String, dynamic>? sent;
      server.routes['PUT $base/consent'] = (body) {
        sent = body;
        return {'progress_photos': false, 'granted_at': null};
      };
      await pumpPlatform(tester, server, clientView());
      await openTab(tester, 'Photos');

      await tester.tap(find.byKey(const Key('photo-consent')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stop and delete all'));
      await tester.pumpAndSettle();

      expect(sent, {'granted': false, 'delete_photos': true});
    });

    test('photo bytes are fetched with the sign-in token, never a public URL', () async {
      http.Request? seen;
      final api = PlatformApi(
        client: MockClient((request) async {
          seen = request;
          return http.Response.bytes(pngBytes, 200, headers: {'content-type': 'image/png'});
        }),
        serverUrl: 'http://test',
        tokenProvider: () async => 'secret-token',
      );
      final bytes = await api.photoBytes('w1', 'c1', 'p1');
      expect(bytes, pngBytes);
      expect(seen!.url.path, '/api/v1$base/photos/p1/image');
      expect(seen!.headers['Authorization'] ?? seen!.headers['authorization'], 'Bearer secret-token');
    });
  });

  group('Entry points', () {
    testWidgets('a trainer opens a client\'s progress from the client list', (tester) async {
      final server = progressServer();
      server.me = meJson(memberships: [membershipJson('trainer')], home: 'trainer', homeWorkspaceId: 'w1');
      server.routes['GET /workspaces/w1/clients'] = (_) => [
            {'member_id': 'c1', 'user_id': 'u-c1', 'display_name': 'Dina Client', 'email': 'dina@example.com',
              'trainer_member_id': 'm-trainer-w1', 'trainer_name': 'Alex Tan', 'joined_at': '2026-12-01T09:00:00Z'},
          ];
      final container = await pumpPlatform(tester, server,
          const Scaffold(body: ClientsScreen(workspaceId: 'w1', canAssign: false, isGym: true)));
      await container.read(platformProvider.future);

      await tester.tap(find.text('Dina Client'));
      await tester.pumpAndSettle();
      expect(find.byType(ClientProgressScreen), findsOneWidget);
      expect(server.requests, contains('GET $base/overview'));
    });

    testWidgets('a gym owner gets "View progress" only for clients they coach', (tester) async {
      final server = progressServer();
      server.me = meJson(memberships: [membershipJson('owner')], home: 'gym_admin', homeWorkspaceId: 'w1');
      server.routes['GET /workspaces/w1/clients'] = (_) => [
            {'member_id': 'c1', 'user_id': 'u-c1', 'display_name': 'Dina Client', 'email': 'dina@example.com',
              'trainer_member_id': 'm-owner-w1', 'trainer_name': 'Alex Tan', 'joined_at': '2026-12-01T09:00:00Z'},
            {'member_id': 'c2', 'user_id': 'u-c2', 'display_name': 'Ben Other', 'email': 'ben@example.com',
              'trainer_member_id': 'm-x', 'trainer_name': 'Sam Coach', 'joined_at': '2026-12-01T09:00:00Z'},
          ];
      final container = await pumpPlatform(tester, server,
          const Scaffold(body: ClientsScreen(workspaceId: 'w1', canAssign: true, isGym: true)));
      await container.read(platformProvider.future);

      await tester.tap(find.byTooltip('Actions for Ben Other'));
      await tester.pumpAndSettle();
      expect(find.text('View progress'), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Actions for Dina Client'));
      await tester.pumpAndSettle();
      expect(find.text('View progress'), findsOneWidget);
    });

    testWidgets('My progress uses the client membership', (tester) async {
      final server = progressServer(viewer: 'client');
      server.me = meJson(memberships: [
        {...membershipJson('client'), 'member_id': 'c1'},
      ], home: 'client', homeWorkspaceId: 'w1');
      final container = await pumpPlatform(tester, server, const MyProgressScreen());
      await container.read(platformProvider.future);
      await tester.pumpAndSettle();

      expect(find.text('My progress'), findsOneWidget);
      expect(server.requests, contains('GET $base/overview'));
    });

    testWidgets('My progress without a trainer explains how to connect', (tester) async {
      final server = progressServer();
      server.me = meJson();
      final container = await pumpPlatform(tester, server, const MyProgressScreen());
      await container.read(platformProvider.future);
      await tester.pumpAndSettle();
      expect(find.text('Connect with a trainer first'), findsOneWidget);
    });
  });

  group('Gym analytics', () {
    testWidgets('opens from the gym dashboard', (tester) async {
      final server = FakePlatformServer();
      server.routes['GET /workspaces/w1/dashboard'] = (_) => dashboardJson(view: 'business', clients: 12, trainers: 2, managers: 1, unassigned: 0);
      server.routes['GET /workspaces/w1/appointments'] = (_) => [];
      server.routes['GET /workspaces/w1/progress-analytics'] = (_) => {'total_clients': 12, 'weekly_completed': [], 'weekly_no_shows': [], 'trainers': []};
      await pumpPlatform(tester, server, Scaffold(body: WorkspaceDashboardScreen(workspaceId: 'w1', onOpenTab: (_) {})));
      await scrollTo(tester, find.byKey(const Key('open-progress-analytics')));
      await tester.tap(find.byKey(const Key('open-progress-analytics')));
      await tester.pumpAndSettle();
      expect(find.byType(GymProgressAnalyticsScreen), findsOneWidget);
      expect(server.requests, contains('GET /workspaces/w1/progress-analytics'));
    });

    testWidgets('shows totals only', (tester) async {
      final server = FakePlatformServer();
      server.routes['GET /workspaces/w1/progress-analytics'] = (_) => {
            'total_clients': 12,
            'clients_trained_30d': 7,
            'clients_with_active_goals': 5,
            'active_goals': 6,
            'completed_goals': 3,
            'completed_goals_90d': 2,
            'sessions_completed_30d': 21,
            'avg_sessions_per_active_client_30d': 3.0,
            'avg_sessions_per_client_30d': 1.8,
            'weekly_completed': [2, 3, 4, 5, 6, 4, 5, 6],
            'weekly_no_shows': [0, 1, 0, 0, 0, 1, 0, 0],
            'trainers': [
              {'member_id': 't1', 'name': 'Adam Trainer', 'clients': 7, 'clients_with_active_goals': 3,
                'sessions_completed_30d': 14},
            ],
          };
      await pumpPlatform(tester, server, const GymProgressAnalyticsScreen(workspaceId: 'w1'));

      expect(find.text('12'), findsOneWidget);
      expect(find.text('Trained in 30 days'), findsOneWidget);
      expect(find.text('Adam Trainer'), findsOneWidget);
      expect(find.textContaining('Individual measurements and photos stay private'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

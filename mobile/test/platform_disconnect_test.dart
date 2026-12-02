// Disconnecting clients in the app: remove, release and leave.

import 'package:fitcoach_ai/platform/platform_controller.dart';
import 'package:fitcoach_ai/platform/screens/my_coaching_screen.dart';
import 'package:fitcoach_ai/platform/screens/role_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/fixtures.dart';
import 'support/platform_fake.dart';

Map<String, dynamic> clientRow(String id, String name, {String? trainer}) => {
      'member_id': id,
      'user_id': 'user-$id',
      'display_name': name,
      'email': '${name.split(' ').first.toLowerCase()}@example.com',
      'trainer_member_id': trainer == null ? null : 't1',
      'trainer_name': trainer,
      'joined_at': '2026-12-01T09:00:00Z',
    };

Future<void> openClients(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(NavigationDestination, 'Clients'));
  await tester.pumpAndSettle();
}

Future<void> chooseAction(WidgetTester tester, String client, String action) async {
  await tester.tap(find.byTooltip('Actions for $client'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(action).last);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initialiseTestFirebase);

  testWidgets('gym trainer releases a client back to the gym', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(
        accountType: 'gym_staff',
        home: 'gym_trainer',
        homeWorkspaceId: 'w1',
        memberships: [membershipJson('trainer', code: 'AAAA2222')],
      );
    var clients = [clientRow('c1', 'Rita Client', trainer: 'Adam Trainer')];
    server.routes['GET /workspaces/w1/clients'] = (_) => clients;
    server.routes['POST /workspaces/w1/clients/c1/release'] = (_) {
      clients = [];
      return clientRow('c1', 'Rita Client');
    };
    await pumpPlatform(tester, server, const RoleGate());
    await openClients(tester);

    await tester.tap(find.byTooltip('Actions for Rita Client'));
    await tester.pumpAndSettle();
    expect(find.text('Release client'), findsOneWidget);
    expect(find.text('Remove from gym'), findsNothing); // gym trainers cannot remove
    expect(find.text('Change trainer'), findsNothing);
    await tester.tap(find.text('Release client'));
    await tester.pumpAndSettle();
    expect(find.textContaining('stay at the gym without a trainer'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Release'));
    await tester.pumpAndSettle();

    expect(server.requests, contains('POST /workspaces/w1/clients/c1/release'));
    expect(find.text('Rita Client was released to the gym.'), findsOneWidget);
    expect(find.text('No clients yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('gym manager removes a client from the gym', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(
        accountType: 'gym_staff',
        home: 'gym_admin',
        homeWorkspaceId: 'w1',
        memberships: [membershipJson('manager')],
      );
    var clients = [clientRow('c1', 'Wan Client', trainer: 'Adam Trainer')];
    server.routes['GET /workspaces/w1/clients'] = (_) => clients;
    server.routes['GET /workspaces/w1/members?role=trainer'] =
        (_) => [memberJson('t1', 'Adam Trainer', 'trainer')];
    server.routes['DELETE /workspaces/w1/members/c1'] = (_) {
      clients = [];
      return http.Response('', 204);
    };
    await pumpPlatform(tester, server, const RoleGate());
    await openClients(tester);

    await tester.tap(find.byTooltip('Actions for Wan Client'));
    await tester.pumpAndSettle();
    expect(find.text('Change trainer'), findsOneWidget);
    expect(find.text('Release client'), findsNothing);
    await tester.tap(find.text('Remove from gym'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();

    expect(server.requests, contains('DELETE /workspaces/w1/members/c1'));
    expect(find.text('Wan Client'), findsNothing);
  });

  testWidgets('independent trainer can only remove, and cancelling does nothing', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(
        accountType: 'personal_trainer',
        home: 'solo_trainer',
        homeWorkspaceId: 'w1',
        memberships: [
          membershipJson('owner', type: 'solo'),
          membershipJson('trainer', type: 'solo', code: 'ABCD2345'),
        ],
      );
    server.routes['GET /workspaces/w1/clients'] =
        (_) => [clientRow('c1', 'Dina Client', trainer: 'Sam Solo')];
    await pumpPlatform(tester, server, const RoleGate());
    await openClients(tester);

    await tester.tap(find.byTooltip('Actions for Dina Client'));
    await tester.pumpAndSettle();
    expect(find.text('Remove client'), findsOneWidget);
    expect(find.text('Release client'), findsNothing);
    await tester.tap(find.text('Remove client'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(server.requests.where((r) => r.startsWith('DELETE')), isEmpty);
    expect(find.text('Dina Client'), findsOneWidget);
  });

  testWidgets('client leaves their trainer from My coaching', (tester) async {
    final server = FakePlatformServer();
    var coaching = [
      {
        'workspace_id': 'w9',
        'workspace_name': 'Sam Strength',
        'workspace_type': 'solo',
        'client_member_id': 'c1',
        'trainer_member_id': 't1',
        'trainer_name': 'Sam Solo',
        'trainer_email': 'sam@example.com',
        'since': '2026-12-01T00:00:00Z',
      }
    ];
    server.routes['GET /me/coaching'] = (_) => coaching;
    server.routes['POST /me/workspaces/w9/leave'] = (_) {
      coaching = [];
      return http.Response('', 204);
    };
    final container = await pumpPlatform(tester, server, const MyCoachingScreen());
    // In the app the role gate always listens to the account; do the same here.
    container.listen(platformProvider, (_, __) {});
    await tester.pumpAndSettle();
    expect(find.text('Sam Solo'), findsOneWidget);

    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(find.text('Leave Sam Solo?'), findsOneWidget);
    expect(find.textContaining('Your own workouts and AI coach stay with you'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Leave'));
    await tester.pumpAndSettle();

    expect(server.requests, containsAllInOrder(['POST /me/workspaces/w9/leave', 'GET /me']));
    expect(find.text('You left Sam Strength.'), findsOneWidget);
    expect(find.text('No trainer yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('choosing Stay keeps the trainer', (tester) async {
    final server = FakePlatformServer();
    server.routes['GET /me/coaching'] = (_) => [
          {
            'workspace_id': 'w9',
            'workspace_name': 'Iron House',
            'workspace_type': 'gym',
            'client_member_id': 'c1',
            'trainer_member_id': null,
            'trainer_name': null,
            'trainer_email': null,
            'since': '2026-12-01T00:00:00Z',
          }
        ];
    await pumpPlatform(tester, server, const MyCoachingScreen());
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(find.text('Leave Iron House?'), findsOneWidget);
    await tester.tap(find.text('Stay'));
    await tester.pumpAndSettle();
    expect(server.requests.where((r) => r.contains('/leave')), isEmpty);
  });
}

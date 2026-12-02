// Task 3: trainer-client connections, approvals and gym assignment in the app.

import 'package:fitcoach_ai/platform/screens/my_coaching_screen.dart';
import 'package:fitcoach_ai/platform/screens/role_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';
import 'support/platform_fake.dart';

Map<String, dynamic> requestJson(String id, {String status = 'pending'}) => {
      'id': id,
      'workspace_id': 'w1',
      'workspace_name': 'Sam Strength Coaching',
      'trainer_member_id': 'm-trainer-w1',
      'trainer_name': 'Sam Solo',
      'client_user_id': 'c1',
      'client_name': 'Dina Client',
      'client_email': 'dina@example.com',
      'message': 'Training for a marathon',
      'status': status,
      'created_at': '2026-12-02T08:00:00Z',
      'decided_at': null,
    };

Map<String, dynamic> clientJson(String id, String name, {String? trainerId, String? trainer}) => {
      'member_id': id,
      'user_id': 'user-$id',
      'display_name': name,
      'email': '${name.split(' ').first.toLowerCase()}@example.com',
      'trainer_member_id': trainerId,
      'trainer_name': trainer,
      'joined_at': '2026-12-01T09:00:00Z',
    };

Future<void> openClients(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(NavigationDestination, 'Clients'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initialiseTestFirebase);

  testWidgets('solo trainer approves a code request and the client appears', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(
        accountType: 'personal_trainer',
        home: 'solo_trainer',
        homeWorkspaceId: 'w1',
        memberships: [
          membershipJson('owner', name: 'Sam Strength Coaching', type: 'solo'),
          membershipJson('trainer', name: 'Sam Strength Coaching', type: 'solo', code: 'ABCD2345'),
        ],
      );
    var requests = [requestJson('r1')];
    var clients = <Map<String, dynamic>>[];
    server.routes['GET /workspaces/w1/connection-requests'] = (_) => requests;
    server.routes['GET /workspaces/w1/clients'] = (_) => clients;
    server.routes['POST /workspaces/w1/connection-requests/r1/approve'] = (_) {
      requests = [];
      clients = [clientJson('c1', 'Dina Client', trainerId: 'm-trainer-w1', trainer: 'Sam Solo')];
      return requestJson('r1', status: 'approved');
    };

    await pumpPlatform(tester, server, const RoleGate());
    await openClients(tester);
    expect(find.text('Requests waiting for approval (1)'), findsOneWidget);
    expect(find.text('"Training for a marathon"'), findsOneWidget);
    expect(find.text('ABCD-2345'), findsOneWidget); // code card for sharing
    expect(find.text('Requested trainer: Sam Solo'), findsNothing); // solo: no trainer column

    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(find.text('Requests waiting for approval (1)'), findsNothing);
    expect(find.text('1 clients'), findsOneWidget);
    expect(find.text('Dina Client'), findsOneWidget);
    expect(server.requests, contains('POST /workspaces/w1/connection-requests/r1/approve'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('gym manager assigns an unassigned client to a trainer', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(
        accountType: 'gym_staff',
        home: 'gym_admin',
        homeWorkspaceId: 'w1',
        memberships: [membershipJson('manager')],
      );
    var clients = [clientJson('c1', 'Wan Walkin')];
    server.routes['GET /workspaces/w1/clients'] = (_) => clients;
    server.routes['GET /workspaces/w1/members?role=trainer'] = (_) => [
          memberJson('t1', 'Adam Trainer', 'trainer', code: 'AAAA2222'),
          memberJson('t2', 'Bella Trainer', 'trainer', code: 'BBBB3333'),
        ];
    server.routes['PUT /workspaces/w1/clients/c1/trainer'] = (body) {
      expect(body, {'trainer_member_id': 't2'});
      clients = [clientJson('c1', 'Wan Walkin', trainerId: 't2', trainer: 'Bella Trainer')];
      return clients.first;
    };

    await pumpPlatform(tester, server, const RoleGate());
    await openClients(tester);
    expect(find.text('1 clients · 1 without a trainer'), findsOneWidget);
    expect(find.text('No trainer yet'), findsOneWidget);

    await tester.tap(find.text('Wan Walkin'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bella Trainer'));
    await tester.pumpAndSettle();
    expect(find.text('Bella Trainer'), findsOneWidget);
    expect(find.text('No trainer yet'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('client requests a trainer by code and can cancel', (tester) async {
    final server = FakePlatformServer();
    var mine = <Map<String, dynamic>>[];
    server.routes['GET /me/coaching'] = (_) => [];
    server.routes['GET /me/connections'] = (_) => mine;
    server.routes['POST /connections'] = (body) {
      expect(body, {'trainer_code': 'abcd-2345', 'message': 'Hi'});
      mine = [requestJson('r1')];
      return mine.first;
    };
    server.routes['POST /me/connections/r1/cancel'] = (_) {
      mine = [requestJson('r1', status: 'cancelled')];
      return null;
    };

    await pumpPlatform(tester, server, const MyCoachingScreen());
    expect(find.text('No trainer yet'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('trainer-code')), 'abc');
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(find.text('Codes have 8 letters and numbers.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('trainer-code')), 'abcd-2345');
    await tester.enterText(find.widgetWithText(TextFormField, 'Message (optional)'), 'Hi');
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(find.text('Waiting for approval'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Cancelled'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('client with a trainer sees who coaches them', (tester) async {
    final server = FakePlatformServer();
    server.routes['GET /me/coaching'] = (_) => [
          {
            'workspace_id': 'w1',
            'workspace_name': 'Iron House',
            'workspace_type': 'gym',
            'client_member_id': 'c1',
            'trainer_member_id': 't1',
            'trainer_name': 'Adam Trainer',
            'trainer_email': 'adam@example.com',
            'since': '2026-12-01T00:00:00Z',
          }
        ];
    server.routes['GET /me/connections'] = (_) => [];
    await pumpPlatform(tester, server, const MyCoachingScreen());
    expect(find.text('Adam Trainer'), findsOneWidget);
    expect(find.text('Iron House'), findsOneWidget);
  });

  testWidgets('server rejection is shown to the trainer', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(
        accountType: 'gym_staff',
        home: 'gym_trainer',
        homeWorkspaceId: 'w1',
        memberships: [membershipJson('trainer', code: 'BBBB3333')],
      );
    server.routes['GET /workspaces/w1/connection-requests'] = (_) => [requestJson('r1')];
    server.routes['POST /workspaces/w1/connection-requests/r1/approve'] = (_) =>
        conflict('client_has_trainer', 'This client already trains with another trainer here.');
    await pumpPlatform(tester, server, const RoleGate());
    await openClients(tester);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(find.text('This client already trains with another trainer here.'), findsOneWidget);
  });
}

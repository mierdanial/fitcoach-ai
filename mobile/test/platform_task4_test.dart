// Task 4: dashboards for gym admins, independent trainers, gym trainers and clients.

import 'package:fitcoach_ai/platform/platform_models.dart';
import 'package:fitcoach_ai/platform/screens/role_gate.dart';
import 'package:fitcoach_ai/state/fitcoach_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';
import 'support/platform_fake.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initialiseTestFirebase);

  test('relative days read naturally', () {
    final now = DateTime(2026, 12, 10, 12);
    expect(relativeDay(DateTime(2026, 12, 10, 8), now: now), 'today');
    expect(relativeDay(DateTime(2026, 12, 9, 23), now: now), 'yesterday');
    expect(relativeDay(DateTime(2026, 12, 6), now: now), '4 days ago');
    expect(relativeDay(DateTime(2026, 11, 2), now: now), '2 Nov');
  });

  testWidgets('gym admin dashboard shows business figures and jumps to tabs', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(
        accountType: 'gym_owner',
        home: 'gym_admin',
        homeWorkspaceId: 'w1',
        memberships: [membershipJson('owner')],
      );
    server.routes['GET /workspaces/w1/dashboard'] = (_) => dashboardJson(
          view: 'business',
          clients: 12,
          trainers: 3,
          managers: 1,
          unassigned: 2,
          pendingRequests: 1,
          pendingInvitations: 4,
          newClients: 5,
          trainerLoad: [
            {'member_id': 't1', 'name': 'Adam Trainer', 'clients': 7, 'pending_requests': 0},
            {'member_id': 't2', 'name': 'Bella Trainer', 'clients': 3, 'pending_requests': 1},
          ],
          activity: [
            {'text': 'Adam Trainer joined as trainer', 'at': DateTime.now().toIso8601String()},
          ],
        );
    await pumpPlatform(tester, server, const RoleGate(), size: const Size(390, 1400));

    expect(find.text('Here is Iron House today.'), findsOneWidget);
    expect(find.text('2 clients without a trainer'), findsOneWidget);
    expect(find.text('1 request waiting for approval'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('+5 in 30 days'), findsOneWidget);
    expect(find.text('1 manager'), findsOneWidget);
    expect(find.text('1 pending'), findsOneWidget); // Bella's request on the load bar
    expect(find.text('Adam Trainer joined as trainer'), findsOneWidget);
    expect(find.text('today'), findsOneWidget);

    await tester.tap(find.text('Assign'));
    await tester.pumpAndSettle();
    expect(find.text('Everyone training at this gym. Tap a client to choose their trainer.'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('independent trainer dashboard shows their own book', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(
        accountType: 'personal_trainer',
        home: 'solo_trainer',
        homeWorkspaceId: 'w1',
        memberships: [
          membershipJson('owner', name: 'Sam Strength', type: 'solo'),
          membershipJson('trainer', name: 'Sam Strength', type: 'solo', code: 'ABCD2345'),
        ],
      );
    server.routes['GET /workspaces/w1/dashboard'] = (_) => dashboardJson(
          name: 'Sam Strength',
          type: 'solo',
          clients: 2,
          newClients: 1,
          trainerCode: 'ABCD2345',
          recentClients: [
            {'member_id': 'c1', 'name': 'Dina Client', 'since': DateTime.now().toIso8601String()},
          ],
        );
    await pumpPlatform(tester, server, const RoleGate(), size: const Size(390, 1400));
    expect(find.text('Sam Strength'), findsWidgets);
    expect(find.text('My clients'), findsOneWidget);
    expect(find.text('Dina Client'), findsOneWidget);
    expect(find.text('Joined today'), findsOneWidget);
    expect(find.text('ABCD-2345'), findsOneWidget);
    expect(find.text('Team'), findsNothing); // no staff in a solo workspace
    expect(find.text('Trainer load'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('gym trainer dashboard names the gym and flags requests', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(
        accountType: 'gym_staff',
        home: 'gym_trainer',
        homeWorkspaceId: 'w1',
        memberships: [membershipJson('trainer', code: 'BBBB3333')],
      );
    server.routes['GET /workspaces/w1/dashboard'] =
        (_) => dashboardJson(pendingRequests: 2, trainerCode: 'BBBB3333');
    await pumpPlatform(tester, server, const RoleGate(), size: const Size(390, 1400));
    expect(find.text('Trainer at Iron House'), findsOneWidget);
    expect(find.text('2 client requests to review'), findsOneWidget);
    expect(find.text('No clients yet. Share your code or invite clients by email.'), findsOneWidget);
  });

  testWidgets('dashboard load failure can be retried', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(
        accountType: 'gym_staff',
        home: 'gym_trainer',
        homeWorkspaceId: 'w1',
        memberships: [membershipJson('trainer')],
      );
    var calls = 0;
    server.routes['GET /workspaces/w1/dashboard'] = (_) =>
        ++calls == 1 ? conflict('error', 'Temporary problem') : dashboardJson(clients: 3);
    await pumpPlatform(tester, server, const RoleGate());
    expect(find.text('Could not load your dashboard'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('client dashboard keeps personal progress and adds their trainer', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(
        accountType: 'client',
        home: 'client',
        homeWorkspaceId: 'w1',
        pendingInvitations: 1,
        memberships: [membershipJson('client')],
      );
    server.routes['GET /me/coaching'] = (_) => [
          {
            'workspace_id': 'w1',
            'workspace_name': 'Iron House',
            'workspace_type': 'gym',
            'client_member_id': 'c1',
            'trainer_member_id': 't1',
            'trainer_name': 'Adam Trainer',
            'trainer_email': 'adam@example.com',
            'since': DateTime.now().toIso8601String(),
          }
        ];
    await pumpPlatform(tester, server, const RoleGate(), overrides: [
      fitCoachProvider.overrideWith(() => TestCoachController(populatedState())),
    ]);
    expect(find.text('Coached by Adam Trainer'), findsOneWidget);
    expect(find.text('Iron House · since today'), findsOneWidget);
    expect(find.text('You have 1 invitation'), findsOneWidget);
    expect(find.text('Weekly progress'), findsOneWidget); // existing dashboard intact
    expect(tester.takeException(), isNull);
  });

  testWidgets('client dashboard still works when the server is unreachable', (tester) async {
    final server = FakePlatformServer()..me = meJson(accountType: 'client', home: 'client');
    server.routes['GET /me/coaching'] = (_) => conflict('error', 'down');
    await pumpPlatform(tester, server, const RoleGate(), overrides: [
      fitCoachProvider.overrideWith(() => TestCoachController(populatedState())),
    ]);
    expect(find.textContaining('Coached by'), findsNothing);
    expect(find.text('Weekly progress'), findsOneWidget);
  });
}

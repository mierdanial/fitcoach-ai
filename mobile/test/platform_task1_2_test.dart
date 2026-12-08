// Task 1 (roles and routing) and Task 2 (workspaces and staff) in the app.

import 'package:fitcoach_ai/platform/platform_api.dart';
import 'package:fitcoach_ai/platform/platform_models.dart';
import 'package:fitcoach_ai/platform/screens/business_shell.dart';
import 'package:fitcoach_ai/platform/screens/role_gate.dart';
import 'package:fitcoach_ai/state/fitcoach_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';
import 'support/platform_fake.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initialiseTestFirebase);

  group('MeData.homeFor', () {
    final me = MeData.fromJson(meJson(
      accountType: 'gym_staff',
      home: 'gym_admin',
      homeWorkspaceId: 'w1',
      memberships: [
        membershipJson('manager'),
        membershipJson('trainer', workspaceId: 'w2', name: 'Other Gym'),
        membershipJson('client', workspaceId: 'w3', name: 'Sam Coaching', type: 'solo'),
        membershipJson('owner', workspaceId: 'w4', name: 'Mine', type: 'solo'),
        membershipJson('trainer', workspaceId: 'w4', name: 'Mine', type: 'solo'),
      ],
    ));

    test('matches the server priority per workspace', () {
      expect(me.homeFor(null), HomeKind.gymAdmin);
      expect(me.homeFor('w1'), HomeKind.gymAdmin);
      expect(me.homeFor('w2'), HomeKind.gymTrainer);
      expect(me.homeFor('w3'), HomeKind.client);
      expect(me.homeFor('w4'), HomeKind.soloTrainer);
      expect(me.workspaces.map((w) => w.workspaceId), ['w1', 'w2', 'w3', 'w4']);
    });

    test('formats trainer codes for reading aloud', () {
      expect(formatTrainerCode('ABCD2345'), 'ABCD-2345');
    });
  });

  group('PlatformApi errors', () {
    test('surface the server message and code', () async {
      final server = FakePlatformServer()..routes.remove('GET /me');
      await expectLater(
        server.api().me(),
        throwsA(isA<PlatformApiException>()
            .having((e) => e.code, 'code', 'not_found')
            .having((e) => e.status, 'status', 404)),
      );
    });

    test('explains when the server is unreachable', () async {
      final server = FakePlatformServer()..failuresBeforeSuccess = 1;
      await expectLater(
        server.api().me(),
        throwsA(isA<PlatformApiException>().having((e) => e.code, 'code', 'offline')),
      );
    });
  });

  testWidgets('new user picks gym owner, creates a gym and lands on the team page',
      (tester) async {
    final server = FakePlatformServer();
    server.routes['PUT /me/account-type'] = (body) {
      expect(body, {'account_type': 'gym_owner'});
      return server.me = meJson(accountType: 'gym_owner', home: 'create_workspace');
    };
    server.routes['POST /workspaces'] = (body) {
      expect(body, {'type': 'gym', 'name': 'Iron House'});
      server.me = meJson(
        accountType: 'gym_owner',
        home: 'gym_admin',
        homeWorkspaceId: 'w1',
        memberships: [membershipJson('owner')],
      );
      return {'id': 'w1'};
    };
    server.routes['GET /workspaces/w1/dashboard'] =
        (_) => dashboardJson(view: 'business', trainers: 1, managers: 0, unassigned: 0);
    server.routes['GET /workspaces/w1/members'] = (_) => [
          memberJson('m1', 'Alex Tan', 'owner'),
          memberJson('m2', 'Adam Trainer', 'trainer', code: 'ABCD2345'),
        ];
    server.routes['GET /workspaces/w1/invitations'] = (_) => [];

    await pumpPlatform(tester, server, const RoleGate(), size: const Size(390, 1600));
    expect(find.text('How will you use CoachRing?'), findsOneWidget);

    await tester.tap(find.text('I own or run a gym'));
    await tester.pumpAndSettle();
    expect(find.text('Set up your gym'), findsOneWidget);

    await tester.tap(find.text('Create gym'));
    await tester.pumpAndSettle();
    expect(find.text('Enter at least 2 characters.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('workspace-name')), 'Iron House');
    await tester.tap(find.text('Create gym'));
    await tester.pumpAndSettle();

    expect(find.byType(BusinessShell), findsOneWidget);
    expect(find.text('Trainer load'), findsOneWidget); // gym dashboard first
    await openNav(tester, 'Team');
    await tester.pumpAndSettle();
    expect(find.text('Adam Trainer'), findsOneWidget);
    expect(server.requests, containsAllInOrder([
      'GET /me',
      'PUT /me/account-type',
      'POST /workspaces',
      'GET /me',
      'GET /workspaces/w1/dashboard',
      'GET /workspaces/w1/members',
    ]));
    expect(tester.takeException(), isNull);
  });

  testWidgets('gym trainer gets a business home without team management', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(
        accountType: 'gym_staff',
        home: 'gym_trainer',
        homeWorkspaceId: 'w1',
        memberships: [membershipJson('trainer', code: 'ABCD2345')],
      );
    server.routes['GET /workspaces/w1/dashboard'] = (_) => dashboardJson(trainerCode: 'ABCD2345');
    await pumpPlatform(tester, server, const RoleGate(), size: const Size(390, 1600));
    expect(find.byType(BusinessShell), findsOneWidget);
    expect(find.text('Trainer at Iron House'), findsOneWidget);
    expect(find.text('Team'), findsNothing);
    expect(find.text('ABCD-2345'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('invited staff member accepts and is routed to the gym', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(accountType: 'gym_staff', home: 'awaiting_invite', pendingInvitations: 1);
    server.routes['GET /me/invitations'] = (_) => [invitationJson('i1', 'trainer')];
    server.routes['POST /me/invitations/i1/accept'] = (_) => server.me = meJson(
          accountType: 'gym_staff',
          home: 'gym_trainer',
          homeWorkspaceId: 'w1',
          memberships: [membershipJson('trainer', code: 'ABCD2345')],
        );
    await pumpPlatform(tester, server, const RoleGate());
    expect(find.text('Join your gym'), findsOneWidget);
    expect(find.textContaining('Olivia Owner invited you to join as a trainer'), findsOneWidget);

    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(find.byType(BusinessShell), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('owner invites a manager from the team page', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(
        accountType: 'gym_owner',
        home: 'gym_admin',
        homeWorkspaceId: 'w1',
        memberships: [membershipJson('owner')],
      );
    server.routes['GET /workspaces/w1/dashboard'] = (_) => dashboardJson(view: 'business');
    final invitations = <Map<String, dynamic>>[];
    server.routes['GET /workspaces/w1/members'] = (_) => [memberJson('m1', 'Alex Tan', 'owner')];
    server.routes['GET /workspaces/w1/invitations'] = (_) => invitations;
    server.routes['POST /workspaces/w1/invitations'] = (body) {
      expect(body, {'email': 'mia@example.com', 'role': 'manager'});
      final created = invitationJson('i9', 'manager')..['email'] = 'mia@example.com';
      invitations.add(created);
      return created;
    };
    await pumpPlatform(tester, server, const RoleGate());
    await openNav(tester, 'Team');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Invite'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('invite-email')), 'mia@example.com');
    await tester.tap(find.text('Manager'));
    await tester.tap(find.text('Send invitation'));
    await tester.pumpAndSettle();
    expect(find.text('mia@example.com'), findsOneWidget);
    expect(find.text('Revoke'), findsOneWidget);
  });

  testWidgets('account load failure offers retry and the personal app', (tester) async {
    final server = FakePlatformServer()..failuresBeforeSuccess = 1;
    await pumpPlatform(tester, server, const RoleGate(), overrides: [
      fitCoachProvider.overrideWith(() => TestCoachController(populatedState())),
    ]);
    expect(find.text('We couldn\'t load your account'), findsOneWidget);
    expect(find.text('Continue to my personal training'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('How will you use CoachRing?'), findsOneWidget);
  });

  testWidgets('client keeps the existing app with coaching menu entries', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(accountType: 'client', home: 'client', pendingInvitations: 2);
    await pumpPlatform(tester, server, const RoleGate(), overrides: [
      fitCoachProvider.overrideWith(() => TestCoachController(populatedState())),
    ]);
    await tester.tap(find.byTooltip('Account menu'));
    await tester.pumpAndSettle();
    expect(find.text('Invitations'), findsOneWidget);
    expect(find.text('2'), findsWidgets); // on the menu entry and the avatar
    await tester.tapAt(const Offset(5, 400)); // close the menu
    await tester.pumpAndSettle();
    await openNav(tester, 'Workout log'); // existing feature kept
    expect(find.text('Workout log'), findsWidgets);
    await openNav(tester, 'Appointments'); // coaching pages in the same navigation
    expect(tester.takeException(), isNull);
    expect(tester.takeException(), isNull);
  });
}

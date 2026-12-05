// Booking phase 2 in the app: notifications, buffers, history, conflicts,
// trainer overview, today's sessions, trainer info and time zone.

import 'package:fitcoach_ai/platform/scheduling_models.dart';
import 'package:fitcoach_ai/platform/screens/appointment_widgets.dart';
import 'package:fitcoach_ai/platform/screens/availability_screen.dart';
import 'package:fitcoach_ai/platform/screens/client_booking_screens.dart';
import 'package:fitcoach_ai/platform/screens/notifications_screen.dart';
import 'package:fitcoach_ai/platform/screens/role_gate.dart';
import 'package:fitcoach_ai/platform/screens/schedule_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/fixtures.dart';
import 'support/platform_fake.dart';

DateTime _day(int offset) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + offset);
}

String _local(DateTime d, int hour) => '${isoDate(d)}T${hour.toString().padLeft(2, '0')}:00:00';

Map<String, dynamic> appt(String id, DateTime d, int hour,
        {String status = 'confirmed', bool canManage = true, String? conflict, String client = 'Dina Client'}) =>
    {
      'id': id,
      'workspace_id': 'w1',
      'workspace_name': 'Iron House',
      'timezone': 'Asia/Kuala_Lumpur',
      'trainer_member_id': 't1',
      'trainer_name': 'Adam Trainer',
      'trainer_email': 'adam@example.com',
      'client_member_id': 'c1',
      'client_name': client,
      'client_email': canManage ? 'dina@example.com' : null,
      'starts_at': '${_local(d, hour)}Z',
      'ends_at': '${_local(d, hour + 1)}Z',
      'local_start': _local(d, hour),
      'local_end': _local(d, hour + 1),
      'duration_minutes': 60,
      'status': status,
      'client_note': '',
      'trainer_notes': canManage ? '' : null,
      'change_request': null,
      'requested_local_start': null,
      'requested_local_end': null,
      'change_reason': '',
      'rescheduled_from_id': null,
      'can_manage': canManage,
      'created_at': '2026-12-01T00:00:00Z',
      'updated_at': '2026-12-02T03:00:00Z',
      'conflict': conflict,
      'history': [],
    };

Map<String, dynamic> note(String id, String title, {bool read = false, String? appointment}) => {
      'id': id,
      'kind': 'booking_requested',
      'title': title,
      'body': 'Dina Client requested Sat 6 Dec, 10:00.',
      'workspace_id': 'w1',
      'appointment_id': appointment,
      'read': read,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };

Widget host(Widget child) => Scaffold(body: child);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initialiseTestFirebase);

  testWidgets('bell shows unread count and the inbox opens the booking', (tester) async {
    final server = FakePlatformServer();
    var unread = 2;
    server.routes['GET /me/notifications/unread-count'] = (_) => {'count': unread};
    server.routes['GET /me/notifications'] = (_) => [
          note('n1', 'New booking request', appointment: 'a1', read: unread < 2),
          note('n2', 'Session confirmed', read: true),
        ];
    server.routes['POST /me/notifications/n1/read'] = (_) {
      unread = 1;
      return note('n1', 'New booking request', read: true);
    };
    server.routes['GET /workspaces/w1/appointments/a1'] = (_) => appt('a1', _day(2), 10, status: 'pending');
    await pumpPlatform(tester, server, host(const Center(child: NotificationBell())));
    expect(find.text('2'), findsOneWidget);

    await tester.tap(find.byType(NotificationBell));
    await tester.pumpAndSettle();
    expect(find.text('New booking request'), findsOneWidget);
    expect(find.byKey(const Key('unread-n1')), findsOneWidget);
    expect(find.byKey(const Key('unread-n2')), findsNothing);

    await tester.tap(find.text('New booking request'));
    await tester.pumpAndSettle();
    expect(server.requests, contains('POST /me/notifications/n1/read'));
    expect(find.text('Approve'), findsOneWidget); // the booking sheet opened
    expect(tester.takeException(), isNull);
  });

  testWidgets('mark all read', (tester) async {
    final server = FakePlatformServer();
    server.routes['GET /me/notifications'] = (_) => [note('n1', 'New booking request')];
    server.routes['POST /me/notifications/read-all'] = (_) => http.Response('', 204);
    await pumpPlatform(tester, server, const NotificationsScreen());
    await tester.tap(find.text('Mark all read'));
    await tester.pumpAndSettle();
    expect(server.requests, contains('POST /me/notifications/read-all'));
  });

  testWidgets('trainer sets a break between sessions', (tester) async {
    final server = FakePlatformServer();
    Map<String, dynamic>? saved;
    final availability = {
      'trainer_member_id': 't1',
      'trainer_name': 'Adam Trainer',
      'timezone': 'Asia/Kuala_Lumpur',
      'slot_minutes': 30,
      'durations': [60],
      'min_notice_minutes': 120,
      'max_days_ahead': 60,
      'buffer_minutes': 0,
      'weekly': [
        {'weekday': 0, 'start': '09:00', 'end': '12:00'}
      ],
      'blocks': [],
    };
    server.routes['GET /workspaces/w1/trainers/t1/availability'] = (_) => availability;
    server.routes['PUT /workspaces/w1/trainers/t1/availability'] = (body) {
      saved = body;
      return {...availability, 'buffer_minutes': body!['buffer_minutes']};
    };
    await pumpPlatform(tester, server, const AvailabilityScreen(workspaceId: 'w1', trainerMemberId: 't1'),
        size: const Size(420, 2400));
    await tester.tap(find.text('No break'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15 minutes').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save availability'));
    await tester.pumpAndSettle();
    expect(saved!['buffer_minutes'], 15);
  });

  testWidgets('history view lists past sessions, newest first', (tester) async {
    final server = FakePlatformServer();
    server.routes['GET /workspaces/w1/appointments'] = (_) => [
          appt('old', _day(-20), 9, status: 'completed', client: 'Older Client'),
          appt('recent', _day(-2), 9, status: 'cancelled', client: 'Recent Client'),
          appt('future', _day(3), 9, client: 'Future Client'),
        ];
    await pumpPlatform(tester, server,
        host(const ScheduleScreen(workspaceId: 'w1', isAdmin: false, ownTrainerMemberId: 't1')),
        size: const Size(420, 2400));
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('Last 90 days'), findsOneWidget);
    final recent = tester.getTopLeft(find.text('Recent Client')).dy;
    final older = tester.getTopLeft(find.text('Older Client')).dy;
    expect(recent, lessThan(older));
    expect(find.text('Future Client'), findsNothing);
  });

  testWidgets('gym admin sees trainer availability and conflicts', (tester) async {
    final server = FakePlatformServer();
    server.routes['GET /workspaces/w1/appointments'] =
        (_) => [appt('a1', _day(0), 10, conflict: 'blocked')];
    server.routes['GET /workspaces/w1/members?role=trainer'] = (_) => [memberJson('t1', 'Adam Trainer', 'trainer')];
    server.routes['GET /workspaces/w1/availability-overview'] = (_) => [
          {
            'trainer_member_id': 't1',
            'name': 'Adam Trainer',
            'weekly': [
              {'weekday': 0, 'start': '09:00', 'end': '12:00'},
              {'weekday': 0, 'start': '14:00', 'end': '18:00'},
            ],
            'durations': [60],
            'buffer_minutes': 10,
            'upcoming_blocks': [],
            'sessions_next_7d': 4,
            'open_requests': 1,
            'conflicts': 1,
          }
        ];
    await pumpPlatform(tester, server, host(const ScheduleScreen(workspaceId: 'w1', isAdmin: true)),
        size: const Size(420, 2600));
    expect(find.text('Trainer availability'), findsOneWidget);
    expect(find.text('Mon 09:00–12:00, 14:00–18:00'), findsOneWidget);
    expect(find.text('4 sessions this week'), findsOneWidget);
    expect(find.text('1 conflict'), findsOneWidget);
    expect(find.text('Conflict'), findsWidgets); // on the booking tile

    await tester.tap(find.textContaining('Dina Client').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('On a day the trainer has blocked'), findsOneWidget);
    expect(find.textContaining('dina@example.com'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard shows today and flags conflicts', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(accountType: 'gym_staff', home: 'gym_trainer', homeWorkspaceId: 'w1',
          memberships: [membershipJson('trainer', code: 'AAAA2222')]);
    server.routes['GET /workspaces/w1/dashboard'] = (_) => {...dashboardJson(), 'conflicts': 1};
    server.routes['GET /workspaces/w1/appointments'] = (_) => [
          appt('a1', _day(0), 15, client: 'Today Client'),
          appt('a2', _day(1), 9, client: 'Tomorrow Client'),
        ];
    await pumpPlatform(tester, server, const RoleGate(), size: const Size(420, 2200));
    expect(find.text('1 booking clash with your changed hours or days off'), findsOneWidget);
    expect(find.text('Today Client'), findsOneWidget);
    expect(find.text('Tomorrow Client'), findsNothing);
  });

  testWidgets('client sees their trainer on My appointments', (tester) async {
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
    server.routes['GET /me/appointments'] = (_) => [appt('a1', _day(2), 10, canManage: false)];
    await pumpPlatform(tester, server, const MyAppointmentsScreen(), size: const Size(420, 1600));
    expect(find.text('My appointments'), findsOneWidget);
    expect(find.text('Your trainer'), findsOneWidget);
    expect(find.text('adam@example.com'), findsOneWidget);

    await tester.tap(find.textContaining('with Adam Trainer').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('adam@example.com'), findsWidgets);
    expect(find.textContaining('dina@example.com'), findsNothing); // client email is staff-only
    expect(find.textContaining('Conflict'), findsNothing);
  });

  testWidgets('owner changes the workspace time zone', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(accountType: 'personal_trainer', home: 'solo_trainer', homeWorkspaceId: 'w1',
          memberships: [membershipJson('owner', type: 'solo'), membershipJson('trainer', type: 'solo')]);
    server.routes['GET /workspaces/w1'] = (_) => {
          'id': 'w1',
          'type': 'solo',
          'name': 'Iron House',
          'timezone': 'Asia/Kuala_Lumpur',
          'status': 'active',
          'my_roles': ['owner', 'trainer'],
          'allow_any_trainer_booking': false,
        };
    Map<String, dynamic>? patched;
    server.routes['PATCH /workspaces/w1'] = (body) => patched = body;
    await pumpPlatform(tester, server, const RoleGate(), size: const Size(420, 2000));
    await tester.tap(find.widgetWithText(NavigationDestination, 'Workspace'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('timezone')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Asia/Singapore').last);
    await tester.pumpAndSettle();
    expect(patched, {'timezone': 'Asia/Singapore'});
  });

  test('trainer hours summary reads like the spec example', () {
    final row = TrainerAvailabilityRow.fromJson({
      'trainer_member_id': 't1',
      'name': 'Adam',
      'weekly': [
        {'weekday': 0, 'start': '09:00', 'end': '12:00'},
        {'weekday': 0, 'start': '14:00', 'end': '18:00'},
        {'weekday': 1, 'start': '10:00', 'end': '17:00'},
      ],
      'buffer_minutes': 0,
      'upcoming_blocks': [],
      'sessions_next_7d': 0,
      'open_requests': 0,
      'conflicts': 0,
    });
    expect(row.hoursSummary, 'Mon 09:00–12:00, 14:00–18:00 · Tue 10:00–17:00');
    expect(AppointmentInfo.fromJson(appt('a', _day(1), 9, conflict: 'outside_hours')).conflict, 'outside_hours');
    expect(conflictLabel('outside_hours'), 'Outside the trainer\'s current working hours');
    expect(showAppointmentSheet, isNotNull);
  });
}

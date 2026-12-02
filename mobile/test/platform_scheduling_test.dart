// Appointment booking and availability in the app.

import 'package:fitcoach_ai/platform/scheduling_models.dart';
import 'package:fitcoach_ai/platform/screens/appointment_widgets.dart';
import 'package:fitcoach_ai/platform/screens/availability_screen.dart';
import 'package:fitcoach_ai/platform/screens/client_booking_screens.dart';
import 'package:fitcoach_ai/platform/screens/role_gate.dart';
import 'package:fitcoach_ai/platform/screens/schedule_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';
import 'support/platform_fake.dart';

DateTime _day(int offset) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + offset);
}

String _local(DateTime d, int hour, [int minute = 0]) =>
    '${isoDate(d)}T${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}:00';

Map<String, dynamic> appt(String id, DateTime d, int hour,
        {String status = 'pending',
        bool canManage = true,
        String? change,
        String client = 'Dina Client',
        String trainer = 'Sam Solo'}) =>
    {
      'id': id,
      'workspace_id': 'w1',
      'workspace_name': 'Iron House',
      'timezone': 'Asia/Kuala_Lumpur',
      'trainer_member_id': 't1',
      'trainer_name': trainer,
      'client_member_id': 'c1',
      'client_name': client,
      'starts_at': '${_local(d, hour)}Z',
      'ends_at': '${_local(d, hour + 1)}Z',
      'local_start': _local(d, hour),
      'local_end': _local(d, hour + 1),
      'duration_minutes': 60,
      'status': status,
      'client_note': 'Knee feels better',
      'trainer_notes': canManage ? '' : null,
      'change_request': change,
      'requested_local_start': null,
      'requested_local_end': null,
      'change_reason': change == null ? '' : 'Sick',
      'rescheduled_from_id': null,
      'can_manage': canManage,
      'created_at': '2026-12-01T00:00:00Z',
      'history': [
        {
          'action': 'requested',
          'from_status': null,
          'to_status': 'pending',
          'note': '',
          'actor_name': client,
          'at': '2026-12-01T00:00:00Z'
        }
      ],
    };

Map<String, dynamic> availabilityJson({List<Map<String, dynamic>>? weekly}) => {
      'trainer_member_id': 't1',
      'trainer_name': 'Sam Solo',
      'timezone': 'Asia/Kuala_Lumpur',
      'slot_minutes': 30,
      'durations': [60],
      'min_notice_minutes': 120,
      'max_days_ahead': 60,
      'weekly': weekly ??
          [
            {'weekday': 0, 'start': '09:00', 'end': '12:00'},
            {'weekday': 2, 'start': '14:00', 'end': '18:00'},
          ],
      'blocks': [
        {
          'id': 'b1',
          'starts_at': '2026-12-24T16:00:00Z',
          'ends_at': '2026-12-26T16:00:00Z',
          'local_start': '2026-12-25T00:00:00',
          'local_end': '2026-12-27T00:00:00',
          'reason': 'Holiday',
        }
      ],
      'affected_bookings': 0,
    };

Map<String, dynamic> slotJson(DateTime d, int hour, [int minute = 0]) => {
      'starts_at': '${_local(d, hour, minute)}+08:00',
      'ends_at': '${_local(d, hour + 1, minute)}+08:00',
      'local_start': _local(d, hour, minute),
      'local_end': _local(d, hour + 1, minute),
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initialiseTestFirebase);

  test('blocked whole days read as a date range', () {
    final info = AvailabilityInfo.fromJson(availabilityJson());
    expect(info.blocks.single.label, 'Fri 25 Dec – Sat 26 Dec');
    expect(durationLabel(90), '1 h 30 min');
  });

  testWidgets('trainer edits weekly hours, session lengths and saves', (tester) async {
    final server = FakePlatformServer();
    Map<String, dynamic>? saved;
    server.routes['GET /workspaces/w1/trainers/t1/availability'] = (_) => availabilityJson();
    server.routes['PUT /workspaces/w1/trainers/t1/availability'] = (body) {
      saved = body;
      return availabilityJson(weekly: [
        for (final w in body!['weekly'] as List) Map<String, dynamic>.from(w as Map)
      ]);
    };
    await pumpPlatform(tester, server,
        const AvailabilityScreen(workspaceId: 'w1', trainerMemberId: 't1'),
        size: const Size(420, 2400));

    expect(find.text('09:00–12:00'), findsOneWidget);
    expect(find.text('Rest day'), findsNWidgets(5));
    expect(find.text('Fri 25 Dec – Sat 26 Dec'), findsOneWidget);
    expect(find.text('Saved'), findsOneWidget); // nothing to save yet

    await tester.tap(find.byTooltip('Remove Monday 09:00–12:00'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilterChip, '45 min'));
    await tester.pump();
    await tester.tap(find.text('Save availability'));
    await tester.pumpAndSettle();

    expect(saved!['weekly'], [
      {'weekday': 2, 'start': '14:00', 'end': '18:00'}
    ]);
    expect(saved!['durations'], [45, 60]);
    expect(saved!['slot_minutes'], 30);
    expect(find.text('Availability saved.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('client books a free slot with their trainer', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(accountType: 'client', home: 'client', homeWorkspaceId: 'w1',
          memberships: [membershipJson('client')]);
    final d1 = _day(2), d2 = _day(3);
    Map<String, dynamic>? booked;
    server.routes['GET /workspaces/w1/bookable-trainers'] = (_) => [
          {'member_id': 't1', 'name': 'Sam Solo', 'durations': [60, 90], 'timezone': 'Asia/Kuala_Lumpur'}
        ];
    server.routes['GET /workspaces/w1/trainers/t1/slots'] =
        (_) => [slotJson(d1, 9), slotJson(d1, 10), slotJson(d2, 14, 30)];
    server.routes['POST /workspaces/w1/appointments'] = (body) {
      booked = body;
      return appt('a1', d2, 14, canManage: false);
    };
    await pumpPlatform(tester, server, const BookingScreen(), size: const Size(420, 1600));

    expect(find.text('With Sam Solo'), findsOneWidget);
    expect(find.text('1 h'), findsOneWidget);
    expect(find.text(longDate(d1)), findsOneWidget);
    expect(find.byKey(const Key('slot-09:00')), findsOneWidget);

    await tester.tap(find.byKey(Key('day-${isoDate(d2)}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('slot-14:30')));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Note for your trainer (optional)'), 'Legs please');
    await tester.tap(find.text('Request ${shortDate(d2)} at 14:30'));
    await tester.pumpAndSettle();

    expect(booked, {
      'trainer_member_id': 't1',
      'starts_at': '${_local(d2, 14, 30)}+08:00', // sent back exactly as the server gave it
      'duration_minutes': 60,
      'note': 'Legs please',
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('a slot taken at the last moment shows the reason and refreshes times', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(accountType: 'client', home: 'client', memberships: [membershipJson('client')]);
    final d = _day(2);
    var slotLoads = 0;
    server.routes['GET /workspaces/w1/bookable-trainers'] = (_) => [
          {'member_id': 't1', 'name': 'Sam Solo', 'durations': [60], 'timezone': 'Asia/Kuala_Lumpur'}
        ];
    server.routes['GET /workspaces/w1/trainers/t1/slots'] = (_) {
      slotLoads++;
      return [slotJson(d, 9), slotJson(d, 10)];
    };
    server.routes['POST /workspaces/w1/appointments'] =
        (_) => conflict('slot_taken', 'That time has just been booked. Choose another slot.');
    await pumpPlatform(tester, server, const BookingScreen(), size: const Size(420, 1600));
    await tester.tap(find.byKey(const Key('slot-09:00')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Request ${shortDate(d)} at 09:00'));
    await tester.pumpAndSettle();
    expect(find.text('That time has just been booked. Choose another slot.'), findsOneWidget);
    expect(slotLoads, 2);
    expect(find.text('Choose a time'), findsOneWidget);
  });

  testWidgets('trainer approves a request from the schedule', (tester) async {
    final server = FakePlatformServer();
    final d = _day(1);
    var current = appt('a1', d, 10);
    server.routes['GET /workspaces/w1/appointments'] = (_) => [current];
    server.routes['GET /workspaces/w1/appointments/a1'] = (_) => current;
    server.routes['POST /workspaces/w1/appointments/a1/approve'] =
        (_) => current = appt('a1', d, 10, status: 'confirmed');
    await pumpPlatform(tester, server,
        const Scaffold(body: ScheduleScreen(workspaceId: 'w1', isAdmin: false, ownTrainerMemberId: 't1')),
        size: const Size(420, 2400));

    expect(find.text('Needs your answer (1)'), findsOneWidget);
    expect(find.text('Pending'), findsWidgets);
    await tester.tap(find.text('Dina Client').first);
    await tester.pumpAndSettle();
    expect(find.text('Knee feels better'), findsOneWidget);
    expect(find.text('Dina Client requested this session'), findsOneWidget);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(find.text('Session confirmed.'), findsOneWidget);
    expect(server.requests, contains('POST /workspaces/w1/appointments/a1/approve'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('schedule switches between day, week and month views', (tester) async {
    final server = FakePlatformServer();
    final today = _day(0);
    server.routes['GET /workspaces/w1/appointments'] = (_) => [
          appt('a1', today, 9, status: 'confirmed'),
          appt('a2', today, 11, status: 'completed', client: 'Ben'),
        ];
    await pumpPlatform(tester, server,
        const Scaffold(body: ScheduleScreen(workspaceId: 'w1', isAdmin: false, ownTrainerMemberId: 't1')),
        size: const Size(420, 2600));
    expect(find.text('Dina Client'), findsOneWidget); // week view lists today
    expect(find.text('No sessions'), findsNWidgets(6));

    await tester.tap(find.text('Day'));
    await tester.pumpAndSettle();
    expect(find.text(longDate(today)), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);

    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('month-${isoDate(today)}')), findsOneWidget);
    expect(find.text('Ben'), findsOneWidget); // selected day (today) listed under the grid
    expect(tester.takeException(), isNull);
  });

  testWidgets('gym admin filters the schedule by trainer', (tester) async {
    final server = FakePlatformServer();
    server.routes['GET /workspaces/w1/appointments'] = (_) => [];
    server.routes['GET /workspaces/w1/members?role=trainer'] =
        (_) => [memberJson('t1', 'Adam Trainer', 'trainer'), memberJson('t2', 'Bella Trainer', 'trainer')];
    await pumpPlatform(tester, server, const Scaffold(body: ScheduleScreen(workspaceId: 'w1', isAdmin: true)),
        size: const Size(420, 2400));
    await tester.tap(find.byKey(const Key('trainer-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bella Trainer').last);
    await tester.pumpAndSettle();
    expect(server.requests.where((r) => r.contains('trainer_member_id=t2')), isNotEmpty);
    expect(find.text('Availability'), findsOneWidget);
  });

  testWidgets('client asks to cancel a confirmed session', (tester) async {
    final server = FakePlatformServer();
    final d = _day(3);
    var current = appt('a1', d, 10, status: 'confirmed', canManage: false);
    String? sentReason;
    server.routes['GET /workspaces/w1/appointments/a1'] = (_) => current;
    server.routes['POST /workspaces/w1/appointments/a1/cancel'] = (body) {
      sentReason = body!['reason'] as String;
      return current = appt('a1', d, 10, status: 'confirmed', canManage: false, change: 'cancel');
    };
    await pumpPlatform(
      tester,
      server,
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showAppointmentSheet(context, AppointmentInfo.fromJson(current)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      size: const Size(420, 1400),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Approve'), findsNothing); // clients cannot approve
    expect(find.text('Add notes'), findsNothing);
    await tester.tap(find.text('Request cancellation'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Sick');
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(sentReason, 'Sick');
    expect(find.text('Cancellation requested'), findsOneWidget);
    expect(find.text('Waiting for your trainer to confirm the cancellation.'), findsOneWidget);
  });

  testWidgets('trainer answers a client cancellation request', (tester) async {
    final server = FakePlatformServer();
    final d = _day(3);
    var current = appt('a1', d, 10, status: 'confirmed', change: 'cancel');
    server.routes['GET /workspaces/w1/appointments/a1'] = (_) => current;
    server.routes['POST /workspaces/w1/appointments/a1/respond'] = (body) {
      expect(body, {'accept': true, 'note': ''});
      return current = appt('a1', d, 10, status: 'cancelled');
    };
    await pumpPlatform(
      tester,
      server,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showAppointmentSheet(context, AppointmentInfo.fromJson(current)),
            child: const Text('open'),
          ),
        ),
      ),
      size: const Size(420, 1400),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Reason'), findsOneWidget);
    await tester.tap(find.text('Accept cancellation'));
    await tester.pumpAndSettle();
    expect(find.text('Cancelled'), findsOneWidget);
    expect(find.text('Reschedule'), findsNothing);
  });

  testWidgets('trainer dashboard sends booking requests to the schedule tab', (tester) async {
    final server = FakePlatformServer()
      ..me = meJson(accountType: 'personal_trainer', home: 'solo_trainer', homeWorkspaceId: 'w1',
          memberships: [membershipJson('owner', type: 'solo'), membershipJson('trainer', type: 'solo', code: 'ABCD2345')]);
    server.routes['GET /workspaces/w1/dashboard'] = (_) => {
          ...dashboardJson(type: 'solo', trainerCode: 'ABCD2345'),
          'pending_bookings': 2,
          'upcoming_sessions_7d': 5,
        };
    server.routes['GET /workspaces/w1/appointments'] = (_) => [];
    await pumpPlatform(tester, server, const RoleGate(), size: const Size(420, 1600));
    expect(find.text('2 bookings to answer'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('My availability'), findsOneWidget); // on the Schedule tab
  });
}

import 'dart:convert';

import 'package:fitcoach_ai/core/theme/app_theme.dart';
import 'package:fitcoach_ai/platform/platform_api.dart';
import 'package:fitcoach_ai/platform/platform_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:fitcoach_ai/ui/tutorial.dart';

/// Test double for the platform backend. Routes return JSON shaped exactly
/// like the FastAPI responses; each test sets the state it needs.
class FakePlatformServer {
  final requests = <String>[];
  final routes = <String, Object? Function(Map<String, dynamic>? body)>{};
  int failuresBeforeSuccess = 0;

  Map<String, dynamic> me = meJson();

  FakePlatformServer() {
    routes['GET /me'] = (_) => me;
    // Empty defaults for the workspace used in tests; tests override as needed.
    routes['GET /workspaces/w1/clients'] = (_) => [];
    routes['GET /workspaces/w1/connection-requests'] = (_) => [];
    routes['GET /workspaces/w1/members?role=trainer'] = (_) => [];
    routes['GET /workspaces/w1/members'] = (_) => [];
    routes['GET /workspaces/w1/invitations'] = (_) => [];
    routes['GET /workspaces/w1/dashboard'] = (_) => dashboardJson();
    routes['GET /workspaces/w1/entitlements'] = (_) => entitlementsJson();
    routes['GET /me/coaching'] = (_) => [];
    routes['GET /me/connections'] = (_) => [];
    routes['GET /me/appointments'] = (_) => [];
  }

  late final http.Client client = MockClient((request) async {
    final path = request.url.path.replaceFirst('/api/v1', '');
    final query = request.url.query.isEmpty ? '' : '?${request.url.query}';
    final key = '${request.method} $path$query';
    requests.add(key);
    if (failuresBeforeSuccess > 0) {
      failuresBeforeSuccess--;
      throw http.ClientException('offline');
    }
    final handler = routes[key] ?? routes['${request.method} $path'];
    if (handler == null) {
      return http.Response(
          jsonEncode({
            'detail': {'code': 'not_found', 'message': 'No route for $key'}
          }),
          404);
    }
    final body = request.body.isEmpty
        ? null
        : Map<String, dynamic>.from(jsonDecode(request.body) as Map);
    final result = handler(body);
    if (result is http.Response) return result;
    return http.Response(jsonEncode(result), request.method == 'POST' ? 201 : 200,
        headers: {'content-type': 'application/json'});
  });

  PlatformApi api() =>
      PlatformApi(client: client, serverUrl: 'http://test', tokenProvider: () async => 'token');
}

Map<String, dynamic> meJson({
  String? accountType,
  List<Map<String, dynamic>> memberships = const [],
  String home = 'onboarding',
  String? homeWorkspaceId,
  int pendingInvitations = 0,
}) =>
    {
      'user': {
        'id': 'u1',
        'email': 'alex@example.com',
        'display_name': 'Alex Tan',
        'account_type': accountType,
      },
      'memberships': memberships,
      'pending_invitations': pendingInvitations,
      'home': {'kind': home, 'workspace_id': homeWorkspaceId},
    };

Map<String, dynamic> membershipJson(String role,
        {String workspaceId = 'w1',
        String name = 'Iron House',
        String type = 'gym',
        String? code}) =>
    {
      'member_id': 'm-$role-$workspaceId',
      'workspace_id': workspaceId,
      'workspace_name': name,
      'workspace_type': type,
      'role': role,
      'trainer_code': code,
    };

Map<String, dynamic> memberJson(String id, String name, String role, {String? code}) => {
      'member_id': id,
      'user_id': 'user-$id',
      'display_name': name,
      'email': '${name.split(' ').first.toLowerCase()}@example.com',
      'role': role,
      'trainer_code': code,
      'joined_at': '2026-12-01T09:00:00Z',
    };

Map<String, dynamic> invitationJson(String id, String role,
        {String workspace = 'Iron House', String? trainer}) =>
    {
      'id': id,
      'workspace_id': 'w1',
      'workspace_name': workspace,
      'workspace_type': 'gym',
      'email': 'alex@example.com',
      'role': role,
      'trainer_member_id': trainer == null ? null : 'm-t',
      'trainer_name': trainer,
      'invited_by_name': 'Olivia Owner',
      'status': 'pending',
      'expires_at': '2026-12-20T00:00:00Z',
      'created_at': '2026-12-01T00:00:00Z',
    };

Future<ProviderContainer> pumpPlatform(
  WidgetTester tester,
  FakePlatformServer server,
  Widget child, {
  List overrides = const [],
  Size size = const Size(390, 844),
  TutorialStore? tutorials,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final container = ProviderContainer(overrides: [
    platformApiProvider.overrideWithValue(server.api()),
    // Tutorials count as seen unless a test asks for them.
    tutorialStoreProvider.overrideWithValue(tutorials ?? MemoryTutorialStore(seenAll: true)),
    ...overrides,
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(theme: FitCoachTheme.light, home: child),
  ));
  await tester.pumpAndSettle();
  return container;
}

/// A 409 response in the server's error shape.
http.Response conflict(String code, String message) => http.Response(
    jsonEncode({
      'detail': {'code': code, 'message': message}
    }),
    409,
    headers: {'content-type': 'application/json'});

Map<String, dynamic> dashboardJson({
  String view = 'trainer',
  String name = 'Iron House',
  String type = 'gym',
  int clients = 0,
  int pendingRequests = 0,
  int pendingInvitations = 0,
  int newClients = 0,
  int? trainers,
  int? managers,
  int? unassigned,
  List<Map<String, dynamic>> trainerLoad = const [],
  List<Map<String, dynamic>> activity = const [],
  String? trainerCode,
  List<Map<String, dynamic>> recentClients = const [],
}) =>
    {
      'view': view,
      'workspace_name': name,
      'workspace_type': type,
      'clients': clients,
      'pending_requests': pendingRequests,
      'pending_invitations': pendingInvitations,
      'new_clients_30d': newClients,
      'trainers': trainers,
      'managers': managers,
      'unassigned_clients': unassigned,
      'trainer_load': trainerLoad,
      'activity': activity,
      'trainer_code': trainerCode,
      'recent_clients': recentClients,
    };

/// Entitlements in the server's shape; defaults to a paid, unrestricted plan.
Map<String, dynamic> entitlementsJson({
  String status = 'active',
  String access = 'full',
  String reason = 'active',
  String planCode = 'gym_enterprise',
  String planName = 'Gym Enterprise',
  List<String> features = const [
    'appointments', 'training_sessions', 'basic_progression', 'progress_photos',
    'attendance_tracking', 'advanced_analytics',
  ],
  Map<String, int?> limits = const {'max_clients': 1000, 'max_trainers': 25, 'max_branches': 5},
  Map<String, int> usage = const {
    'clients': 0, 'trainers': 0, 'pending_clients': 0, 'pending_trainers': 0, 'branches': 1,
  },
  List<Map<String, dynamic>> overLimits = const [],
  String? trialEndsAt,
  String? accessUntil,
  String? graceEndsAt,
}) =>
    {
      'status': status,
      'access': access,
      'reason': reason,
      'plan': status == 'none' ? null : {'code': planCode, 'name': planName},
      'features': features,
      'limits': limits,
      'usage': usage,
      'over_limits': overLimits,
      'trial_ends_at': trialEndsAt,
      'access_until': accessUntil,
      'grace_ends_at': graceEndsAt,
    };

/// Opens a page from the app navigation, through "More" on phones when the
/// page is not in the bottom bar.
Future<void> openNav(WidgetTester tester, String label) async {
  final item = find.byKey(ValueKey('nav-$label'));
  if (item.evaluate().isEmpty) {
    await tester.tap(find.byKey(const ValueKey('nav-more')));
    await tester.pumpAndSettle();
  }
  await tester.tap(item);
  await tester.pumpAndSettle();
}

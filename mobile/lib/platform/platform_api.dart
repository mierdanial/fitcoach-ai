import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../core/network/api_client.dart';
import 'billing_models.dart';
import 'platform_models.dart';
import 'progress_models.dart';
import 'scheduling_models.dart';
import 'training_models.dart';

/// Error from the platform API, with the server's machine-readable code.
class PlatformApiException implements Exception {
  final int status;
  final String code;
  final String message;

  /// True when changing plan would fix this (only sent to workspace owners).
  final bool upgrade;

  PlatformApiException(this.status, this.code, this.message, {this.upgrade = false});

  /// The workspace's plan, not the request, is the problem.
  bool get isPlanIssue => const {
        'plan_limit_reached',
        'feature_not_in_plan',
        'subscription_required',
        'subscription_inactive',
      }.contains(code);

  @override
  String toString() => message;
}

/// Client for accounts, workspaces, invitations and relationships.
///
/// Separate from [FitCoachApi] because those AI calls need the model to be
/// configured, while these must work even when the AI is unavailable.
class PlatformApi {
  PlatformApi({
    http.Client? client,
    String serverUrl = FitCoachApi.baseUrl,
    Future<String> Function()? tokenProvider,
    Duration timeout = const Duration(seconds: 20),
  })  : _client = client ?? http.Client(),
        _serverUrl = serverUrl.replaceFirst(RegExp(r'/+$'), ''),
        _tokenProvider = tokenProvider ?? _firebaseToken,
        _timeout = timeout;

  final http.Client _client;
  final String _serverUrl;
  final Future<String> Function() _tokenProvider;
  final Duration _timeout;

  static Future<String> _firebaseToken() async {
    final user = FirebaseAuth.instance.currentUser;
    final token = await user?.getIdToken();
    if (token == null || token.isEmpty) {
      throw PlatformApiException(401, 'signed_out', 'Please sign in again.');
    }
    return token;
  }

  Future<dynamic> _request(String method, String path, [Object? body]) async {
    final request = http.Request(method, Uri.parse('$_serverUrl/api/v1$path'));
    request.headers.addAll({
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Authorization': 'Bearer ${await _tokenProvider()}',
    });
    if (body != null) request.body = jsonEncode(body);

    final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(_timeout);
    } on TimeoutException {
      throw PlatformApiException(0, 'timeout',
          'The CoachRing server took too long to respond. Try again.');
    } on http.ClientException {
      throw PlatformApiException(0, 'offline',
          'Cannot reach the CoachRing server. Check your connection and that the backend is running.');
    }

    dynamic decoded;
    if (response.body.isNotEmpty) {
      try {
        decoded = jsonDecode(response.body);
      } on FormatException {
        decoded = null;
      }
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded;
    }
    throw _error(response.statusCode, decoded);
  }

  static PlatformApiException _error(int status, dynamic decoded) {
    final detail = decoded is Map ? decoded['detail'] : null;
    if (detail is Map) {
      return PlatformApiException(status, detail['code']?.toString() ?? 'error',
          detail['message']?.toString() ?? 'Something went wrong.',
          upgrade: detail['upgrade'] == true);
    }
    if (detail is List && detail.isNotEmpty) {
      // FastAPI validation errors: name the first field that failed.
      final first = detail.first;
      final loc = first is Map ? (first['loc'] as List?)?.last : null;
      return PlatformApiException(
          status,
          'invalid',
          loc == null
              ? 'Please check the details you entered.'
              : 'Please check the $loc field.');
    }
    final message = switch (status) {
      401 => 'Your session has expired. Please sign in again.',
      403 => detail?.toString() ?? 'You do not have permission to do that.',
      404 => 'That item no longer exists or you no longer have access.',
      _ => detail?.toString() ?? 'Something went wrong. Please try again.',
    };
    return PlatformApiException(status, 'error', message);
  }

  Map<String, dynamic> _map(dynamic value) =>
      Map<String, dynamic>.from(value as Map);

  List<Map<String, dynamic>> _list(dynamic value) => [
        for (final item in value as List? ?? const [])
          Map<String, dynamic>.from(item as Map),
      ];

  // ------------------------------------------------------------- account

  Future<MeData> me() async =>
      MeData.fromJson(_map(await _request('GET', '/me')));

  Future<MeData> setAccountType(AccountType type,
          {String? displayName}) async =>
      MeData.fromJson(_map(await _request('PUT', '/me/account-type', {
        'account_type': accountTypeToWire(type),
        if (displayName != null && displayName.trim().isNotEmpty)
          'display_name': displayName.trim(),
      })));

  // ---------------------------------------------------------- workspaces

  Future<void> createWorkspace({required String type, required String name}) =>
      _request('POST', '/workspaces', {'type': type, 'name': name});

  /// Whether clients may book any trainer (gyms).
  Future<bool> allowsAnyTrainer(String workspaceId) async =>
      (_map(await _request('GET', '/workspaces/$workspaceId'))['allow_any_trainer_booking']) == true;

  Future<void> renameWorkspace(String workspaceId, String name) =>
      _request('PATCH', '/workspaces/$workspaceId', {'name': name});

  Future<List<WorkspaceMemberInfo>> members(String workspaceId,
          {String? role}) async =>
      _list(await _request('GET',
              '/workspaces/$workspaceId/members${role == null ? '' : '?role=$role'}'))
          .map(WorkspaceMemberInfo.fromJson)
          .toList();

  Future<void> removeMember(String workspaceId, String memberId) =>
      _request('DELETE', '/workspaces/$workspaceId/members/$memberId');

  // --------------------------------------------------------- invitations

  Future<InvitationInfo> invite(String workspaceId,
          {required String email,
          required String role,
          String? trainerMemberId}) async =>
      InvitationInfo.fromJson(
          _map(await _request('POST', '/workspaces/$workspaceId/invitations', {
        'email': email.trim(),
        'role': role,
        if (trainerMemberId != null) 'trainer_member_id': trainerMemberId,
      })));

  Future<List<InvitationInfo>> workspaceInvitations(String workspaceId) async =>
      _list(await _request('GET', '/workspaces/$workspaceId/invitations'))
          .map(InvitationInfo.fromJson)
          .toList();

  Future<void> revokeInvitation(String workspaceId, String invitationId) =>
      _request(
          'POST', '/workspaces/$workspaceId/invitations/$invitationId/revoke');

  Future<List<InvitationInfo>> myInvitations() async =>
      _list(await _request('GET', '/me/invitations'))
          .map(InvitationInfo.fromJson)
          .toList();

  Future<MeData> acceptInvitation(String invitationId) async => MeData.fromJson(
      _map(await _request('POST', '/me/invitations/$invitationId/accept')));

  Future<void> declineInvitation(String invitationId) =>
      _request('POST', '/me/invitations/$invitationId/decline');

  // ------------------------------------------ trainer-client relationships

  Future<ConnectionRequestInfo> requestConnection(String trainerCode,
          {String message = ''}) async =>
      ConnectionRequestInfo.fromJson(
          _map(await _request('POST', '/connections', {
        'trainer_code': trainerCode.trim(),
        'message': message.trim(),
      })));

  Future<List<ConnectionRequestInfo>> myConnectionRequests() async =>
      _list(await _request('GET', '/me/connections'))
          .map(ConnectionRequestInfo.fromJson)
          .toList();

  Future<void> cancelConnectionRequest(String requestId) =>
      _request('POST', '/me/connections/$requestId/cancel');

  Future<List<CoachingInfo>> myCoaching() async =>
      _list(await _request('GET', '/me/coaching'))
          .map(CoachingInfo.fromJson)
          .toList();

  Future<List<ConnectionRequestInfo>> workspaceRequests(
          String workspaceId) async =>
      _list(await _request(
              'GET', '/workspaces/$workspaceId/connection-requests'))
          .map(ConnectionRequestInfo.fromJson)
          .toList();

  Future<void> decideRequest(String workspaceId, String requestId,
          {required bool approve}) =>
      _request('POST',
          '/workspaces/$workspaceId/connection-requests/$requestId/${approve ? 'approve' : 'decline'}');

  Future<List<ClientInfo>> clients(String workspaceId) async =>
      _list(await _request('GET', '/workspaces/$workspaceId/clients'))
          .map(ClientInfo.fromJson)
          .toList();

  Future<void> setClientTrainer(
          String workspaceId, String clientMemberId, String? trainerMemberId) =>
      _request(
          'PUT',
          '/workspaces/$workspaceId/clients/$clientMemberId/trainer',
          {'trainer_member_id': trainerMemberId});

  /// Client leaves a trainer's or gym's workspace.
  Future<void> leaveWorkspace(String workspaceId) =>
      _request('POST', '/me/workspaces/$workspaceId/leave');

  /// Gym trainer stops coaching a client; the gym keeps the client.
  Future<void> releaseClient(String workspaceId, String clientMemberId) =>
      _request(
          'POST', '/workspaces/$workspaceId/clients/$clientMemberId/release');

  // ------------------------------------------------------------ scheduling

  String _trainer(String ws, String trainer) => '/workspaces/$ws/trainers/$trainer';

  Future<AvailabilityInfo> availability(String ws, String trainer) async =>
      AvailabilityInfo.fromJson(_map(await _request('GET', '${_trainer(ws, trainer)}/availability')));

  Future<AvailabilityInfo> saveAvailability(String ws, String trainer,
          {required int slotMinutes,
          required List<int> durations,
          required int minNoticeMinutes,
          required int maxDaysAhead,
          int bufferMinutes = 0,
          required List<WeeklyWindowInfo> weekly}) async =>
      AvailabilityInfo.fromJson(_map(await _request('PUT', '${_trainer(ws, trainer)}/availability', {
        'slot_minutes': slotMinutes,
        'durations': durations,
        'min_notice_minutes': minNoticeMinutes,
        'max_days_ahead': maxDaysAhead,
        'buffer_minutes': bufferMinutes,
        'weekly': [for (final w in weekly) w.toJson()],
      })));

  Future<AvailabilityInfo> addBlock(String ws, String trainer,
          {required DateTime startDate, DateTime? endDate, String? startTime, String? endTime, String reason = ''}) async =>
      AvailabilityInfo.fromJson(_map(await _request('POST', '${_trainer(ws, trainer)}/blocks', {
        'start_date': isoDate(startDate),
        if (endDate != null) 'end_date': isoDate(endDate),
        if (startTime != null) 'start_time': startTime,
        if (endTime != null) 'end_time': endTime,
        'reason': reason,
      })));

  Future<AvailabilityInfo> deleteBlock(String ws, String trainer, String blockId) async =>
      AvailabilityInfo.fromJson(
          _map(await _request('DELETE', '${_trainer(ws, trainer)}/blocks/$blockId')));

  Future<List<SlotInfo>> slots(String ws, String trainer,
          {required DateTime from, required DateTime to, required int duration}) async =>
      _list(await _request('GET',
              '${_trainer(ws, trainer)}/slots?from=${isoDate(from)}&to=${isoDate(to)}&duration=$duration'))
          .map(SlotInfo.fromJson)
          .toList();

  Future<List<BookableTrainer>> bookableTrainers(String ws) async =>
      _list(await _request('GET', '/workspaces/$ws/bookable-trainers'))
          .map(BookableTrainer.fromJson)
          .toList();

  Future<void> setBookingSetting(String ws, bool allowAnyTrainer) =>
      _request('PATCH', '/workspaces/$ws/booking-settings', {'allow_any_trainer_booking': allowAnyTrainer});

  Future<AppointmentInfo> book(String ws,
          {required String trainerMemberId,
          String? clientMemberId,
          required String startsAt,
          required int durationMinutes,
          String note = ''}) async =>
      AppointmentInfo.fromJson(_map(await _request('POST', '/workspaces/$ws/appointments', {
        'trainer_member_id': trainerMemberId,
        if (clientMemberId != null) 'client_member_id': clientMemberId,
        'starts_at': startsAt,
        'duration_minutes': durationMinutes,
        'note': note,
      })));

  /// [from]/[to] are UTC instants bounding the view (with a margin).
  Future<List<AppointmentInfo>> appointments(String ws,
      {required DateTime from, required DateTime to, String? trainerMemberId}) async {
    final query = 'from=${Uri.encodeQueryComponent(from.toUtc().toIso8601String())}'
        '&to=${Uri.encodeQueryComponent(to.toUtc().toIso8601String())}'
        '${trainerMemberId == null ? '' : '&trainer_member_id=$trainerMemberId'}';
    return _list(await _request('GET', '/workspaces/$ws/appointments?$query'))
        .map(AppointmentInfo.fromJson)
        .toList();
  }

  Future<AppointmentInfo> appointment(String ws, String id) async =>
      AppointmentInfo.fromJson(_map(await _request('GET', '/workspaces/$ws/appointments/$id')));

  Future<AppointmentInfo> appointmentAction(String ws, String id, String action,
          {String reason = ''}) async =>
      AppointmentInfo.fromJson(_map(await _request(
          'POST', '/workspaces/$ws/appointments/$id/$action', {'reason': reason})));

  Future<AppointmentInfo> reschedule(String ws, String id,
          {required String startsAt, required int durationMinutes, String reason = ''}) async =>
      AppointmentInfo.fromJson(_map(await _request('POST', '/workspaces/$ws/appointments/$id/reschedule', {
        'starts_at': startsAt,
        'duration_minutes': durationMinutes,
        'reason': reason,
      })));

  Future<AppointmentInfo> respondToChange(String ws, String id, {required bool accept, String note = ''}) async =>
      AppointmentInfo.fromJson(_map(await _request(
          'POST', '/workspaces/$ws/appointments/$id/respond', {'accept': accept, 'note': note})));

  Future<AppointmentInfo> saveNotes(String ws, String id, String notes) async =>
      AppointmentInfo.fromJson(
          _map(await _request('PUT', '/workspaces/$ws/appointments/$id/notes', {'notes': notes})));

  Future<List<AppointmentInfo>> myAppointments({bool upcoming = true}) async =>
      _list(await _request('GET', '/me/appointments?upcoming=$upcoming'))
          .map(AppointmentInfo.fromJson)
          .toList();

  Future<List<TrainerAvailabilityRow>> availabilityOverview(String ws) async =>
      _list(await _request('GET', '/workspaces/$ws/availability-overview'))
          .map(TrainerAvailabilityRow.fromJson)
          .toList();

  Future<String> workspaceTimezone(String ws) async =>
      _map(await _request('GET', '/workspaces/$ws'))['timezone']?.toString() ?? 'Asia/Kuala_Lumpur';

  Future<void> setWorkspaceTimezone(String ws, String timezone) =>
      _request('PATCH', '/workspaces/$ws', {'timezone': timezone});

  // ------------------------------------------------------------- training

  Future<List<ExerciseInfo>> exercises(String ws, {String? query, String? category}) async {
    final params = [
      if (query != null && query.trim().isNotEmpty) 'q=${Uri.encodeQueryComponent(query.trim())}',
      if (category != null) 'category=$category',
    ].join('&');
    return _list(await _request('GET', '/workspaces/$ws/exercises${params.isEmpty ? '' : '?$params'}'))
        .map(ExerciseInfo.fromJson)
        .toList();
  }

  Future<ExerciseInfo> createExercise(String ws,
          {required String name,
          required String category,
          required String measure,
          String muscleGroup = '',
          String equipment = '',
          String instructions = ''}) async =>
      ExerciseInfo.fromJson(_map(await _request('POST', '/workspaces/$ws/exercises', {
        'name': name.trim(),
        'category': category,
        'measure': measure,
        'muscle_group': muscleGroup.trim(),
        'equipment': equipment.trim(),
        'instructions': instructions.trim(),
      })));

  Future<TrainingSessionInfo> createSession(String ws,
          {String? appointmentId,
          String? clientMemberId,
          DateTime? startsAt,
          int? durationMinutes,
          String sessionType = 'personal_training'}) async =>
      TrainingSessionInfo.fromJson(_map(await _request('POST', '/workspaces/$ws/training-sessions', {
        if (appointmentId != null) 'appointment_id': appointmentId,
        if (clientMemberId != null) 'client_member_id': clientMemberId,
        if (startsAt != null) 'starts_at': startsAt.toUtc().toIso8601String(),
        if (durationMinutes != null) 'duration_minutes': durationMinutes,
        'session_type': sessionType,
      })));

  Future<List<TrainingSessionInfo>> sessions(String ws,
      {String? clientMemberId, String? trainerMemberId, String? status, DateTime? from, DateTime? to}) async {
    final params = [
      if (clientMemberId != null) 'client_member_id=$clientMemberId',
      if (trainerMemberId != null) 'trainer_member_id=$trainerMemberId',
      if (status != null) 'status=$status',
      if (from != null) 'from=${Uri.encodeQueryComponent(from.toUtc().toIso8601String())}',
      if (to != null) 'to=${Uri.encodeQueryComponent(to.toUtc().toIso8601String())}',
    ].join('&');
    return _list(await _request('GET', '/workspaces/$ws/training-sessions${params.isEmpty ? '' : '?$params'}'))
        .map(TrainingSessionInfo.fromJson)
        .toList();
  }

  Future<TrainingSessionInfo> session(String ws, String id) async =>
      TrainingSessionInfo.fromJson(_map(await _request('GET', '/workspaces/$ws/training-sessions/$id')));

  /// Saves the whole session: details, notes and the full ordered exercise list.
  Future<TrainingSessionInfo> saveSession(String ws, String id,
          {DateTime? startsAt,
          int? durationMinutes,
          String? sessionType,
          String? notes,
          String? trainerFeedback,
          String? privateNotes,
          List<SessionExerciseData>? exercises}) async =>
      TrainingSessionInfo.fromJson(_map(await _request('PUT', '/workspaces/$ws/training-sessions/$id', {
        if (startsAt != null) 'starts_at': startsAt.toUtc().toIso8601String(),
        if (durationMinutes != null) 'duration_minutes': durationMinutes,
        if (sessionType != null) 'session_type': sessionType,
        if (notes != null) 'notes': notes,
        if (trainerFeedback != null) 'trainer_feedback': trainerFeedback,
        if (privateNotes != null) 'private_notes': privateNotes,
        if (exercises != null) 'exercises': [for (final e in exercises) e.toJson()],
      })));

  Future<TrainingSessionInfo> sessionAction(String ws, String id, String action,
          {String? attendance}) async =>
      TrainingSessionInfo.fromJson(_map(await _request('POST', '/workspaces/$ws/training-sessions/$id/$action',
          attendance == null ? <String, dynamic>{} : {'attendance': attendance})));

  Future<TrainingSummaryInfo> trainingSummary(String ws) async =>
      TrainingSummaryInfo.fromJson(_map(await _request('GET', '/workspaces/$ws/training-summary')));

  Future<(ConsistencyInfo, List<TrainingSessionInfo>)> myTraining() async {
    final data = _map(await _request('GET', '/me/training'));
    return (
      ConsistencyInfo.fromJson(Map<String, dynamic>.from(data['consistency'] as Map)),
      [for (final s in data['sessions'] as List) TrainingSessionInfo.fromJson(Map<String, dynamic>.from(s as Map))],
    );
  }

  Future<bool> adminsSeePrivateNotes(String ws) async =>
      (_map(await _request('GET', '/workspaces/$ws'))['admins_see_private_notes']) == true;

  Future<void> setAdminsSeePrivateNotes(String ws, bool value) =>
      _request('PATCH', '/workspaces/$ws/training-settings', {'admins_see_private_notes': value});

  // ---------------------------------------------------------- progression

  String _progress(String ws, String client) => '/workspaces/$ws/clients/$client/progress';

  String _iso(DateTime d) => d.toIso8601String().substring(0, 10);

  Future<ProgressOverview> progressOverview(String ws, String client) async =>
      ProgressOverview.fromJson(_map(await _request('GET', '${_progress(ws, client)}/overview')));

  Future<List<MeasurementInfo>> measurements(String ws, String client, {DateTime? from, DateTime? to}) async {
    final q = [if (from != null) 'from=${_iso(from)}', if (to != null) 'to=${_iso(to)}'].join('&');
    return _list(await _request('GET', '${_progress(ws, client)}/measurements${q.isEmpty ? '' : '?$q'}'))
        .map(MeasurementInfo.fromJson)
        .toList();
  }

  Future<MeasurementInfo> saveMeasurement(String ws, String client,
          {String? id, required DateTime measuredOn, required Map<String, double?> values, String notes = ''}) async =>
      MeasurementInfo.fromJson(_map(await _request(id == null ? 'POST' : 'PUT',
          '${_progress(ws, client)}/measurements${id == null ? '' : '/$id'}', {
        'measured_on': _iso(measuredOn),
        for (final e in values.entries)
          if (e.value != null) e.key: e.value,
        'notes': notes,
      })));

  Future<void> deleteMeasurement(String ws, String client, String id) =>
      _request('DELETE', '${_progress(ws, client)}/measurements/$id');

  Future<List<ExerciseDone>> exercisesDone(String ws, String client) async =>
      _list(await _request('GET', '${_progress(ws, client)}/exercises')).map(ExerciseDone.fromJson).toList();

  Future<ExerciseHistory> exerciseHistory(String ws, String client, String exerciseId,
      {DateTime? from, DateTime? to}) async {
    final q = [if (from != null) 'from=${_iso(from)}', if (to != null) 'to=${_iso(to)}'].join('&');
    return ExerciseHistory.fromJson(
        _map(await _request('GET', '${_progress(ws, client)}/exercises/$exerciseId${q.isEmpty ? '' : '?$q'}')));
  }

  Future<List<GoalInfo>> goals(String ws, String client) async =>
      _list(await _request('GET', '${_progress(ws, client)}/goals')).map(GoalInfo.fromJson).toList();

  Future<GoalInfo> goal(String ws, String client, String id) async =>
      GoalInfo.fromJson(_map(await _request('GET', '${_progress(ws, client)}/goals/$id')));

  Future<GoalInfo> createGoal(String ws, String client, Map<String, dynamic> body) async =>
      GoalInfo.fromJson(_map(await _request('POST', '${_progress(ws, client)}/goals', body)));

  Future<GoalInfo> updateGoal(String ws, String client, String id, Map<String, dynamic> body) async =>
      GoalInfo.fromJson(_map(await _request('PATCH', '${_progress(ws, client)}/goals/$id', body)));

  Future<GoalInfo> addGoalNote(String ws, String client, String id, String note) async =>
      GoalInfo.fromJson(_map(await _request('POST', '${_progress(ws, client)}/goals/$id/notes', {'note': note})));

  Future<List<ProgressNoteInfo>> progressNotes(String ws, String client) async =>
      _list(await _request('GET', '${_progress(ws, client)}/notes')).map(ProgressNoteInfo.fromJson).toList();

  Future<void> addProgressNote(String ws, String client, String body, {bool visibleToClient = true}) =>
      _request('POST', '${_progress(ws, client)}/notes', {'body': body, 'visible_to_client': visibleToClient});

  Future<bool> photoConsent(String ws, String client) async =>
      (_map(await _request('GET', '${_progress(ws, client)}/consent'))['progress_photos']) == true;

  Future<bool> setPhotoConsent(String ws, String client, {required bool granted, bool deletePhotos = false}) async =>
      (_map(await _request('PUT', '${_progress(ws, client)}/consent',
              {'granted': granted, 'delete_photos': deletePhotos}))['progress_photos']) ==
          true;

  Future<List<PhotoInfo>> photos(String ws, String client) async =>
      _list(await _request('GET', '${_progress(ws, client)}/photos')).map(PhotoInfo.fromJson).toList();

  Future<PhotoInfo> uploadPhoto(String ws, String client,
          {required Uint8List bytes, required String view, required DateTime takenOn, String customLabel = '', String notes = ''}) async =>
      PhotoInfo.fromJson(_map(await _request('POST', '${_progress(ws, client)}/photos', {
        'view': view,
        'custom_label': customLabel,
        'taken_on': _iso(takenOn),
        'notes': notes,
        'image_base64': base64Encode(bytes),
      })));

  /// The image bytes, fetched with the user's login. Photos never have public URLs.
  Future<Uint8List> photoBytes(String ws, String client, String photoId) async {
    final request = http.Request('GET', Uri.parse('$_serverUrl/api/v1${_progress(ws, client)}/photos/$photoId/image'));
    request.headers['Authorization'] = 'Bearer ${await _tokenProvider()}';
    final http.Response response;
    try {
      response = await _client.send(request).then(http.Response.fromStream).timeout(_timeout);
    } on TimeoutException {
      throw PlatformApiException(0, 'timeout', 'The photo took too long to load.');
    } on http.ClientException {
      throw PlatformApiException(0, 'offline', 'Cannot reach the CoachRing server.');
    }
    if (response.statusCode != 200) {
      dynamic decoded;
      try {
        decoded = jsonDecode(response.body);
      } on FormatException {
        decoded = null;
      }
      throw _error(response.statusCode, decoded);
    }
    return response.bodyBytes;
  }

  Future<void> deletePhoto(String ws, String client, String photoId) =>
      _request('DELETE', '${_progress(ws, client)}/photos/$photoId');

  Future<GymProgressAnalytics> gymProgressAnalytics(String ws) async =>
      GymProgressAnalytics.fromJson(_map(await _request('GET', '/workspaces/$ws/progress-analytics')));

  // --------------------------------------------------------- notifications

  Future<List<NotificationInfo>> notifications() async =>
      _list(await _request('GET', '/me/notifications')).map(NotificationInfo.fromJson).toList();

  Future<int> unreadNotifications() async =>
      ((_map(await _request('GET', '/me/notifications/unread-count'))['count']) as num?)?.toInt() ?? 0;

  Future<void> markNotificationRead(String id) => _request('POST', '/me/notifications/$id/read');

  Future<void> markAllNotificationsRead() => _request('POST', '/me/notifications/read-all');

  // ------------------------------------------------------------ dashboards

  Future<DashboardInfo> dashboard(String workspaceId) async =>
      DashboardInfo.fromJson(
          _map(await _request('GET', '/workspaces/$workspaceId/dashboard')));

  // --------------------------------------------------------------- billing

  Future<PlanCatalog> plans({String? segment}) async => PlanCatalog.fromJson(
      _map(await _request('GET', '/billing/plans${segment == null ? '' : '?segment=$segment'}')));

  Future<Entitlements> entitlements(String workspaceId) async =>
      Entitlements.fromJson(_map(await _request('GET', '/workspaces/$workspaceId/entitlements')));

  Future<BillingOverview> billing(String workspaceId) async =>
      BillingOverview.fromJson(_map(await _request('GET', '/workspaces/$workspaceId/billing')));

  Future<BillingOverview> startTrial(String workspaceId, String planCode, String interval) async =>
      BillingOverview.fromJson(_map(await _request('POST', '/workspaces/$workspaceId/billing/trial',
          {'plan_code': planCode, 'interval': interval})));

  Future<PaymentRecord> checkout(String workspaceId, String planCode, String interval) async =>
      PaymentRecord.fromJson(_map(await _request('POST', '/workspaces/$workspaceId/billing/checkout',
          {'plan_code': planCode, 'interval': interval})));

  Future<PlanChangeResult> changePlan(String workspaceId, String planCode, String interval) async =>
      PlanChangeResult.fromJson(_map(await _request('POST',
          '/workspaces/$workspaceId/billing/change-plan', {'plan_code': planCode, 'interval': interval})));

  Future<BillingOverview> cancelSubscription(String workspaceId, {String reason = ''}) async =>
      BillingOverview.fromJson(_map(await _request(
          'POST', '/workspaces/$workspaceId/billing/cancel', {'reason': reason})));

  Future<BillingOverview> resumeSubscription(String workspaceId) async =>
      BillingOverview.fromJson(_map(await _request('POST', '/workspaces/$workspaceId/billing/resume')));

  Future<bool> setManagersSeeBilling(String workspaceId, bool value) async =>
      (_map(await _request('PUT', '/workspaces/$workspaceId/billing/access',
          {'managers_see_billing': value}))['managers_see_billing']) == true;

  Future<PaymentRecord> payment(String workspaceId, String transactionId) async =>
      PaymentRecord.fromJson(
          _map(await _request('GET', '/workspaces/$workspaceId/billing/transactions/$transactionId')));

  Future<List<PaymentRecord>> payments(String workspaceId) async =>
      _list(await _request('GET', '/workspaces/$workspaceId/billing/payments'))
          .map(PaymentRecord.fromJson)
          .toList();

  Future<List<InvoiceSummary>> invoices(String workspaceId) async =>
      _list(await _request('GET', '/workspaces/$workspaceId/billing/invoices'))
          .map(InvoiceSummary.fromJson)
          .toList();

  Future<InvoiceSummary> invoice(String workspaceId, String invoiceId) async => InvoiceSummary.fromJson(
      _map(await _request('GET', '/workspaces/$workspaceId/billing/invoices/$invoiceId')));

  Future<List<SubscriptionHistoryEntry>> billingHistory(String workspaceId) async =>
      _list(await _request('GET', '/workspaces/$workspaceId/billing/history'))
          .map(SubscriptionHistoryEntry.fromJson)
          .toList();

  /// Test checkout only: the server turns the outcome into a signed sandbox
  /// event and processes it like a real provider webhook.
  Future<PaymentRecord> completeSandboxPayment(
          String workspaceId, String transactionId, String outcome) async =>
      PaymentRecord.fromJson(_map(await _request('POST',
          '/workspaces/$workspaceId/billing/sandbox/$transactionId/complete', {'outcome': outcome})));

  // ----------------------------------------------------- platform admin

  Future<AdminOverview> adminBillingOverview() async =>
      AdminOverview.fromJson(_map(await _request('GET', '/admin/billing/overview')));

  Future<AdminPlanCatalog> adminPlans() async =>
      AdminPlanCatalog.fromJson(_map(await _request('GET', '/admin/plans')));

  Future<BillingPlan> adminUpdatePlan(String code, Map<String, Object?> changes) async =>
      BillingPlan.fromJson(_map(await _request('PATCH', '/admin/plans/$code', changes)));

  Future<BillingPlan> adminCreatePlan(Map<String, Object?> plan) async =>
      BillingPlan.fromJson(_map(await _request('POST', '/admin/plans', plan)));

  Future<Map<String, dynamic>> adminBillingSettings() async =>
      _map(await _request('GET', '/admin/billing/settings'));

  Future<Map<String, dynamic>> adminUpdateBillingSettings(Map<String, Object?> changes) async =>
      _map(await _request('PUT', '/admin/billing/settings', changes));

  Future<List<AdminSubscription>> adminSubscriptions({String? status}) async =>
      _list(await _request('GET', '/admin/subscriptions${status == null ? '' : '?status=$status'}'))
          .map(AdminSubscription.fromJson)
          .toList();

  Future<AdminSubscription> adminSuspend(String subscriptionId, String reason) async =>
      AdminSubscription.fromJson(_map(
          await _request('POST', '/admin/subscriptions/$subscriptionId/suspend', {'reason': reason})));

  Future<AdminSubscription> adminReinstate(String subscriptionId) async => AdminSubscription.fromJson(
      _map(await _request('POST', '/admin/subscriptions/$subscriptionId/reinstate')));

  Future<List<PaymentRecord>> adminTransactions({String? status}) async =>
      _list(await _request('GET', '/admin/transactions${status == null ? '' : '?status=$status'}'))
          .map(PaymentRecord.fromJson)
          .toList();

  Future<PaymentRecord> adminRefund(String transactionId, {int? amountCents}) async =>
      PaymentRecord.fromJson(_map(await _request('POST', '/admin/transactions/$transactionId/refund',
          {if (amountCents != null) 'amount_cents': amountCents})));

  Future<Map<String, int>> adminRunBillingCycle() async => {
        for (final e in _map(await _request('POST', '/admin/billing/run-cycle')).entries)
          e.key: (e.value as num?)?.toInt() ?? 0,
      };

  void dispose() => _client.close();
}

import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../../models/rag_source.dart';
import '../../models/training_plan.dart';
import '../../models/user_profile.dart';
import '../../models/workout_entry.dart';

class ApiException implements Exception {
  final String message;

  ApiException(this.message);

  @override
  String toString() => message;
}

class FitCoachApi {
  FitCoachApi({
    http.Client? client,
    String serverUrl = baseUrl,
    Future<String> Function()? tokenProvider,
    Duration connectionTimeout = const Duration(seconds: 8),
    Duration requestTimeout = const Duration(minutes: 5),
  })  : _client = client ?? http.Client(),
        _serverUrl = serverUrl.replaceFirst(RegExp(r'/+$'), ''),
        _tokenProvider = tokenProvider ?? _getFirebaseToken,
        _connectionTimeout = connectionTimeout,
        _requestTimeout = requestTimeout;

  final http.Client _client;
  final String _serverUrl;
  final Future<String> Function() _tokenProvider;
  final Duration _connectionTimeout;
  final Duration _requestTimeout;

  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );

  // ==================================================
  // FIREBASE AUTH TOKEN
  // ==================================================

  static Future<String> _getFirebaseToken() async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      throw ApiException(
        'You must be signed in to use FitCoach AI.',
      );
    }

    try {
      final token = await user.getIdToken();

      if (token == null || token.isEmpty) {
        throw ApiException(
          'Unable to authenticate your account.',
        );
      }

      return token;
    } on FirebaseAuthException catch (error) {
      throw ApiException(
        error.message ?? 'Unable to authenticate with Firebase.',
      );
    }
  }

  // ==================================================
  // AUTHENTICATED HEADERS
  // ==================================================

  Future<Map<String, String>> _authHeaders() async {
    final token = await _tokenProvider();

    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  // ==================================================
  // POST
  // ==================================================

  ApiException _connectionError() {
    final host = Uri.tryParse(_serverUrl)?.host;
    final String help;
    if (host == '10.0.2.2') {
      help = 'This address works only in the Android emulator. '
          'Use run_android.ps1 on your computer to connect an emulator or USB phone.';
    } else if (host == '127.0.0.1' || host == 'localhost') {
      help =
          'Reconnect the device and run run_android.ps1 on your computer again.';
    } else {
      help = 'Check your internet or Wi-Fi connection and the server address.';
    }
    return ApiException(
      'Cannot reach the AI server at $_serverUrl. '
      'Make sure the backend is running. $help',
    );
  }

  Future<http.Response> _send(
    String method,
    String path, {
    required Duration timeout,
    Map<String, String>? headers,
    String? body,
  }) async {
    final abort = Completer<void>();
    final request = http.AbortableRequest(
      method,
      Uri.parse('$_serverUrl/api/v1$path'),
      abortTrigger: abort.future,
    );
    if (headers != null) request.headers.addAll(headers);
    if (body != null) request.body = body;
    // Cancel the socket too: Future.timeout alone leaves the request running.
    try {
      return await _client.send(request).then(http.Response.fromStream).timeout(
        timeout,
        onTimeout: () {
          abort.complete();
          throw TimeoutException('The AI server did not respond in time.');
        },
      );
    } finally {
      if (!abort.isCompleted) abort.complete();
    }
  }

  Future<void> _ensureBackendReady() async {
    http.Response response;
    try {
      // Public endpoint: do not send a Firebase token or any profile data.
      response = await _send(
        'GET',
        '/health',
        timeout: _connectionTimeout,
        headers: const {'Accept': 'application/json'},
      );
    } on TimeoutException {
      throw _connectionError();
    } on http.ClientException {
      throw _connectionError();
    }

    dynamic health;
    try {
      health = jsonDecode(response.body);
    } on FormatException {
      health = null;
    }
    if (response.statusCode != 200 ||
        health is! Map ||
        health['status'] != 'ok' ||
        health['firebase_auth'] != true) {
      throw ApiException(
        'The FitCoach AI server is not ready at $_serverUrl. '
        'Check the backend terminal for startup errors and try again.',
      );
    }
    if (health['openrouter_configured'] != true) {
      throw ApiException(
        'The AI server is connected, but its OpenRouter API key is missing. '
        'Set OPENROUTER_API_KEY in backend/.env and restart the backend.',
      );
    }
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> payload,
  ) async {
    // Detect an unreachable host quickly without shortening AI generation time.
    await _ensureBackendReady();
    try {
      final headers = await _authHeaders();

      final response = await _send(
        'POST',
        path,
        headers: headers,
        body: jsonEncode(payload),
        timeout: _requestTimeout,
      );

      dynamic decoded;

      try {
        decoded = jsonDecode(
          response.body,
        );
      } catch (_) {
        decoded = null;
      }

      // ----------------------------------------------
      // UNAUTHORISED
      // ----------------------------------------------

      if (response.statusCode == 401) {
        String message = 'Your session is not authorised.';

        if (decoded is Map) {
          message = decoded['detail']?.toString() ?? message;
        }

        throw ApiException(
          message,
        );
      }

      // ----------------------------------------------
      // FORBIDDEN
      // ----------------------------------------------

      if (response.statusCode == 403) {
        String message = 'You do not have permission to perform this action.';

        if (decoded is Map) {
          message = decoded['detail']?.toString() ?? message;
        }

        throw ApiException(
          message,
        );
      }

      // ----------------------------------------------
      // OTHER SERVER ERRORS
      // ----------------------------------------------

      if (response.statusCode < 200 || response.statusCode >= 300) {
        String message = 'Server error';

        if (decoded is Map) {
          message = decoded['detail']?.toString() ?? message;
        }

        throw ApiException(
          message,
        );
      }

      // ----------------------------------------------
      // INVALID RESPONSE
      // ----------------------------------------------

      if (decoded is! Map) {
        throw ApiException(
          'Unexpected response from server.',
        );
      }

      return Map<String, dynamic>.from(
        decoded,
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw ApiException(
        'The AI server is taking too long to respond. '
        'Check the backend terminal before trying again.',
      );
    } on http.ClientException {
      throw _connectionError();
    }
  }

  // ==================================================
  // GENERATE TRAINING PLAN
  // ==================================================

  Future<PlanGenerationResult> generatePlan(
    UserProfile profile,
  ) async {
    final response = await _post(
      '/plans/generate',
      {
        'profile': profile.toJson(),
      },
    );

    final planData = Map<String, dynamic>.from(
      response['plan'] as Map,
    );

    final plan = TrainingPlan.fromJson(
      planData,
    );

    final sourcesData = response['sources'] as List? ?? [];

    final sources = sourcesData
        .map(
          (item) => RagSource.fromJson(
            Map<String, dynamic>.from(
              item as Map,
            ),
          ),
        )
        .toList();

    return PlanGenerationResult(
      plan: plan,
      sources: sources,
    );
  }

  // ==================================================
  // ADAPTIVE ANALYSIS
  // ==================================================

  Future<Map<String, dynamic>> generateAdaptiveReport({
    required UserProfile profile,
    required List<WorkoutEntry> workouts,
  }) async {
    return _post(
      '/adaptive/analyze',
      {
        'profile': profile.toJson(),
        'workouts': workouts
            .map(
              (item) => item.toJson(),
            )
            .toList(),
        'client_today': DateTime.now().toIso8601String().substring(
              0,
              10,
            ),
      },
    );
  }

  // ==================================================
  // AI COACH CHAT
  // ==================================================

  Future<ChatResult> chat({
    required String message,
    required List<Map<String, dynamic>> history,
    required UserProfile profile,
    required TrainingPlan? plan,
    required List<WorkoutEntry> workouts,
  }) async {
    final response = await _post(
      '/coach/chat',
      {
        'message': message,
        'history': history,
        'profile': profile.toJson(),
        'plan': plan?.toJson(),
        'workouts': workouts
            .map(
              (item) => item.toJson(),
            )
            .toList(),
        'client_today': DateTime.now().toIso8601String().substring(
              0,
              10,
            ),
      },
    );

    final sourcesData = response['sources'] as List? ?? [];

    final sources = sourcesData
        .map(
          (item) => RagSource.fromJson(
            Map<String, dynamic>.from(
              item as Map,
            ),
          ),
        )
        .toList();

    return ChatResult(
      reply: response['reply']?.toString() ?? '',
      sources: sources,
    );
  }

  // ==================================================
  // CLEANUP
  // ==================================================

  void dispose() {
    _client.close();
  }
}

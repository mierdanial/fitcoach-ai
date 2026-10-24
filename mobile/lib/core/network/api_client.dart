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
  }) : _client = client ?? http.Client();

  final http.Client _client;

  static const String baseUrl =
      String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );

  // ==================================================
  // FIREBASE AUTH TOKEN
  // ==================================================

  Future<String> _getFirebaseToken() async {
    final user =
        FirebaseAuth.instance.currentUser;

    if (user == null) {
      throw ApiException(
        'You must be signed in to use FitCoach AI.',
      );
    }

    try {
      final token =
          await user.getIdToken();

      if (token == null ||
          token.isEmpty) {
        throw ApiException(
          'Unable to authenticate your account.',
        );
      }

      return token;
    } on FirebaseAuthException catch (error) {
      throw ApiException(
        error.message ??
            'Unable to authenticate with Firebase.',
      );
    }
  }

  // ==================================================
  // AUTHENTICATED HEADERS
  // ==================================================

  Future<Map<String, String>>
      _authHeaders() async {
    final token =
        await _getFirebaseToken();

    return {
      'Content-Type':
          'application/json',

      'Accept':
          'application/json',

      'Authorization':
          'Bearer $token',
    };
  }

  // ==================================================
  // POST
  // ==================================================

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> payload,
  ) async {
    try {
      final headers =
          await _authHeaders();

      final response =
          await _client
              .post(
                Uri.parse(
                  '$baseUrl/api/v1$path',
                ),
                headers: headers,
                body: jsonEncode(
                  payload,
                ),
              )
              .timeout(
                const Duration(
                  minutes: 5,
                ),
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
        String message =
            'Your session is not authorised.';

        if (decoded is Map) {
          message =
              decoded['detail']
                      ?.toString() ??
                  message;
        }

        throw ApiException(
          message,
        );
      }

      // ----------------------------------------------
      // FORBIDDEN
      // ----------------------------------------------

      if (response.statusCode == 403) {
        String message =
            'You do not have permission to perform this action.';

        if (decoded is Map) {
          message =
              decoded['detail']
                      ?.toString() ??
                  message;
        }

        throw ApiException(
          message,
        );
      }

      // ----------------------------------------------
      // OTHER SERVER ERRORS
      // ----------------------------------------------

      if (response.statusCode < 200 ||
          response.statusCode >= 300) {
        String message =
            'Server error';

        if (decoded is Map) {
          message =
              decoded['detail']
                      ?.toString() ??
                  message;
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
    } catch (error) {
      throw ApiException(
        'Unable to connect to FitCoach backend: $error',
      );
    }
  }

  // ==================================================
  // GENERATE TRAINING PLAN
  // ==================================================

  Future<PlanGenerationResult>
      generatePlan(
    UserProfile profile,
  ) async {
    final response =
        await _post(
      '/plans/generate',
      {
        'profile':
            profile.toJson(),
      },
    );

    final planData =
        Map<String, dynamic>.from(
      response['plan']
          as Map,
    );

    final plan =
        TrainingPlan.fromJson(
      planData,
    );

    final sourcesData =
        response['sources']
                as List? ??
            [];

    final sources =
        sourcesData
            .map(
              (item) =>
                  RagSource.fromJson(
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

  Future<Map<String, dynamic>>
      generateAdaptiveReport({
    required UserProfile profile,
    required List<WorkoutEntry>
        workouts,
  }) async {
    return _post(
      '/adaptive/analyze',
      {
        'profile':
            profile.toJson(),

        'workouts':
            workouts
                .map(
                  (item) =>
                      item.toJson(),
                )
                .toList(),

        'client_today':
            DateTime.now()
                .toIso8601String()
                .substring(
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
    required List<
        Map<String, dynamic>>
        history,
    required UserProfile profile,
    required TrainingPlan? plan,
    required List<WorkoutEntry>
        workouts,
  }) async {
    final response =
        await _post(
      '/coach/chat',
      {
        'message':
            message,

        'history':
            history,

        'profile':
            profile.toJson(),

        'plan':
            plan?.toJson(),

        'workouts':
            workouts
                .map(
                  (item) =>
                      item.toJson(),
                )
                .toList(),

        'client_today':
            DateTime.now()
                .toIso8601String()
                .substring(
                  0,
                  10,
                ),
      },
    );

    final sourcesData =
        response['sources']
                as List? ??
            [];

    final sources =
        sourcesData
            .map(
              (item) =>
                  RagSource.fromJson(
                Map<String, dynamic>.from(
                  item as Map,
                ),
              ),
            )
            .toList();

    return ChatResult(
      reply:
          response['reply']
                  ?.toString() ??
              '',
      sources:
          sources,
    );
  }

  // ==================================================
  // CLEANUP
  // ==================================================

  void dispose() {
    _client.close();
  }
}
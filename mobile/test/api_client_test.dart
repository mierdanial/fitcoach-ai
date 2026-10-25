import 'dart:async';
import 'dart:convert';

import 'package:fitcoach_ai/core/network/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/fixtures.dart';

http.Response ready({bool configured = true}) => http.Response(
      jsonEncode({
        'status': 'ok',
        'firebase_auth': true,
        'openrouter_configured': configured,
        'knowledge_chunks': 100,
      }),
      200,
    );

http.Response generatedPlan() => http.Response(
      jsonEncode({'plan': plan.toJson(), 'sources': []}),
      200,
    );

Matcher apiError(String text) => isA<ApiException>().having(
      (error) => error.message,
      'message',
      contains(text),
    );

void main() {
  test(
      'plan request keeps authentication and profile after a public health check',
      () async {
    final requests = <http.Request>[];
    final api = FitCoachApi(
      serverUrl: 'http://127.0.0.1:8123/',
      tokenProvider: () async => 'test-firebase-token',
      client: MockClient((request) async {
        requests.add(request);
        return request.method == 'GET' ? ready() : generatedPlan();
      }),
    );
    addTearDown(api.dispose);
    final result = await api.generatePlan(profile);
    expect(requests.length, 2);
    expect(
        requests.first.url.toString(), 'http://127.0.0.1:8123/api/v1/health');
    expect(requests.first.headers.containsKey('authorization'), isFalse);
    expect(requests.first.body, isEmpty);
    expect(requests.last.url.path, '/api/v1/plans/generate');
    expect(
        requests.last.headers['authorization'], 'Bearer test-firebase-token');
    expect(jsonDecode(requests.last.body), {'profile': profile.toJson()});
    expect(result.plan.toJson(), plan.toJson());
  });

  test('unreachable backend fails before requesting a token or posting data',
      () async {
    var tokenRequests = 0;
    final requests = <String>[];
    final api = FitCoachApi(
      tokenProvider: () async {
        tokenRequests++;
        return 'token';
      },
      client: MockClient((request) async {
        requests.add(request.method);
        throw http.ClientException('Connection timed out', request.url);
      }),
    );
    addTearDown(api.dispose);
    await expectLater(api.generatePlan(profile),
        throwsA(apiError('Cannot reach the AI server')));
    expect(requests, ['GET']);
    expect(tokenRequests, 0);
  });

  test('health timeout aborts the pending connection and never sends a plan',
      () async {
    final client = HangingClient();
    final api = FitCoachApi(
      client: client,
      connectionTimeout: const Duration(milliseconds: 20),
      tokenProvider: () async => 'token',
    );
    addTearDown(api.dispose);
    await expectLater(api.generatePlan(profile),
        throwsA(apiError('Cannot reach the AI server')));
    await client.aborted.future;
    expect(client.methods, ['GET']);
  });

  for (final response in [
    http.Response('Not Found', 404),
    http.Response('<html>Different service</html>', 200),
    http.Response('{"status":"ok"}', 200),
    http.Response('{"status":"starting","firebase_auth":true}', 503),
  ]) {
    test('wrong or unready service is rejected (${response.body})', () async {
      final api = FitCoachApi(
        client: MockClient((request) async => response),
        tokenProvider: () async => throw StateError('Must not request token'),
      );
      addTearDown(api.dispose);
      await expectLater(
          api.generatePlan(profile), throwsA(apiError('server is not ready')));
    });
  }

  test('missing AI key is distinguished from a connection failure', () async {
    final api = FitCoachApi(
      client: MockClient((request) async => ready(configured: false)),
      tokenProvider: () async => throw StateError('Must not request token'),
    );
    addTearDown(api.dispose);
    await expectLater(api.generatePlan(profile),
        throwsA(apiError('OpenRouter API key is missing')));
  });

  test('short health timeout does not shorten the AI generation timeout',
      () async {
    final api = FitCoachApi(
      connectionTimeout: const Duration(milliseconds: 20),
      requestTimeout: const Duration(seconds: 2),
      tokenProvider: () async => 'token',
      client: MockClient((request) async {
        if (request.method == 'GET') return ready();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        return generatedPlan();
      }),
    );
    addTearDown(api.dispose);
    expect((await api.generatePlan(profile)).plan.toJson(), plan.toJson());
  });

  test('generation timeout is not reported as an offline server or retried',
      () async {
    final client = HangingClient(healthy: true);
    final api = FitCoachApi(
      client: client,
      requestTimeout: const Duration(milliseconds: 20),
      tokenProvider: () async => 'token',
    );
    addTearDown(api.dispose);
    await expectLater(
        api.generatePlan(profile), throwsA(apiError('taking too long')));
    await client.aborted.future;
    expect(client.methods, ['GET', 'POST']);
  });

  for (final status in [401, 403, 502]) {
    test('API error detail is preserved for status $status', () async {
      final api = FitCoachApi(
        tokenProvider: () async => 'token',
        client: MockClient((request) async => request.method == 'GET'
            ? ready()
            : http.Response('{"detail":"Actionable server message"}', status)),
      );
      addTearDown(api.dispose);
      await expectLater(api.generatePlan(profile),
          throwsA(apiError('Actionable server message')));
    });
  }
}

class HangingClient extends http.BaseClient {
  HangingClient({this.healthy = false});
  final bool healthy;
  final methods = <String>[];
  final aborted = Completer<void>();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    methods.add(request.method);
    if (healthy && request.method == 'GET') {
      return Future.value(http.StreamedResponse(
        Stream.value(utf8.encode(ready().body)),
        200,
      ));
    }
    final pending = Completer<http.StreamedResponse>();
    (request as http.Abortable).abortTrigger!.then((_) {
      aborted.complete();
      pending.completeError(http.RequestAbortedException(request.url));
    });
    return pending.future;
  }
}

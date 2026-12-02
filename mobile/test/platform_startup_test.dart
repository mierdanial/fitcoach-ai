import 'package:fitcoach_ai/core/startup/app_startup.dart';
import 'package:fitcoach_ai/core/theme/app_theme.dart';
import 'package:fitcoach_ai/platform/platform_controller.dart';
import 'package:fitcoach_ai/platform/screens/role_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';
import 'support/platform_fake.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initialiseTestFirebase);

  testWidgets('startup cover lifts once the account loads behind it', (tester) async {
    final server = FakePlatformServer();
    await tester.pumpWidget(ProviderScope(
      overrides: [platformApiProvider.overrideWithValue(server.api())],
      child: MaterialApp(
        theme: FitCoachTheme.dark,
        home: AppStartup(initialize: () async {}, child: const RoleGate()),
      ),
    ));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(server.requests, contains('GET /me'));
    expect(find.text('How will you use FitCoach?'), findsOneWidget);
    expect(find.text('Getting your coach ready…'), findsNothing);
  });
}

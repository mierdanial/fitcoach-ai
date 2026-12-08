import 'dart:async';

import 'package:fitcoach_ai/core/startup/app_startup.dart';
import 'package:fitcoach_ai/core/startup/startup_ready.dart';
import 'package:fitcoach_ai/core/theme/app_theme.dart';
import 'package:fitcoach_ai/screens/startup_screen.dart';
import 'package:fitcoach_ai/widgets/fc_animated_brand_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget startup({
  required Future<void> Function() initialize,
  Widget child = const Scaffold(body: Text('App ready')),
  bool reduceMotion = false,
  bool reportReady = true,
}) =>
    MaterialApp(
      theme: FitCoachTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: child!,
      ),
      home: AppStartup(
        initialize: initialize,
        child: reportReady ? StartupReady(child: child) : child,
      ),
    );

void main() {
  testWidgets(
    'initialization gates consumers while services are still starting',
    (tester) async {
      final initialization = Completer<void>();
      var childBuilds = 0;
      await tester.pumpWidget(
        startup(
          initialize: () => initialization.future,
          child: Builder(
            builder: (context) {
              childBuilds++;
              return const Scaffold(body: Text('App ready'));
            },
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Getting your coach ready…'), findsOneWidget);
      expect(childBuilds, 0);

      initialization.complete();
      await tester.pumpAndSettle();
      expect(find.text('App ready'), findsOneWidget);
      expect(find.byType(StartupScreen), findsNothing);
      expect(childBuilds, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ready content starts fading immediately without a forced intro',
    (tester) async {
      var calls = 0;
      Future<void> initialize() async => calls++;
      await tester.pumpWidget(startup(initialize: initialize));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        tester
            .widget<FadeTransition>(find.byKey(const ValueKey('startup-cover')))
            .opacity
            .value,
        inInclusiveRange(0.3, 0.7),
      );
      await tester.pump(const Duration(milliseconds: 270));
      await tester.pump();
      expect(find.byKey(const ValueKey('startup-cover')), findsNothing);
      expect(find.text('App ready'), findsOneWidget);

      await tester.pumpWidget(startup(initialize: initialize));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.byType(StartupScreen), findsNothing);
    },
  );

  testWidgets('reduced motion skips the fade but still awaits startup', (
    tester,
  ) async {
    final initialization = Completer<void>();
    await tester.pumpWidget(
      startup(initialize: () => initialization.future, reduceMotion: true),
    );
    await tester.pumpAndSettle();
    expect(find.byType(StartupScreen), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);

    initialization.complete();
    await tester.pumpAndSettle();
    expect(find.text('App ready'), findsOneWidget);
    expect(find.byType(StartupScreen), findsNothing);
  });

  testWidgets('one cover stays opaque until the destination has rendered', (
    tester,
  ) async {
    final destination = Completer<void>();
    await tester.pumpWidget(
      startup(
        initialize: () async {},
        reportReady: false,
        child: FutureBuilder<void>(
          future: destination.future,
          builder: (context, snapshot) =>
              snapshot.connectionState == ConnectionState.done
                  ? const StartupReady(
                      child: Scaffold(body: Text('Training ready')),
                    )
                  : const Scaffold(body: Text('Loading training data')),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    final cover = find.byKey(const ValueKey('startup-cover'));
    expect(tester.widget<FadeTransition>(cover).opacity.value, 1);
    expect(find.text('Training ready'), findsNothing);

    destination.complete();
    await tester.pump();
    await tester.pump();
    expect(find.text('Training ready'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      tester.widget<FadeTransition>(cover).opacity.value,
      inInclusiveRange(0.3, 0.7),
    );
    await tester.pumpAndSettle();
    expect(cover, findsNothing);
    expect(find.byType(StartupScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'ready content keeps its state and becomes tappable after the fade',
    (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        startup(
          initialize: () async {},
          child: Scaffold(
            body: FilledButton(
              onPressed: () => taps++,
              child: const Text('Start workout'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        tester
            .widget<IgnorePointer>(
              find.byKey(const ValueKey('startup-destination')),
            )
            .ignoring,
        isTrue,
      );
      await tester.tap(find.text('Start workout'), warnIfMissed: false);
      expect(taps, 0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start workout'));
      expect(taps, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'enabling reduced motion during the fade reveals the ready view',
    (tester) async {
      Future<void> initialize() async {}
      await tester.pumpWidget(startup(initialize: initialize));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('startup-cover')), findsOneWidget);
      await tester.pumpWidget(
        startup(initialize: initialize, reduceMotion: true),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('startup-cover')), findsNothing);
      expect(find.text('App ready'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed startup can retry without building consumers early', (
    tester,
  ) async {
    var calls = 0;
    final retry = Completer<void>();
    await tester.pumpWidget(
      startup(
        reduceMotion: true,
        initialize: () {
          calls++;
          if (calls == 1) throw StateError('Initialization failed');
          return retry.future;
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('CoachRing couldn’t start. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('App ready'), findsNothing);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Getting your coach ready…'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);

    retry.complete();
    await tester.pumpAndSettle();
    expect(find.text('App ready'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('disposing pending startup ignores initialization completion', (
    tester,
  ) async {
    final initialization = Completer<void>();
    await tester.pumpWidget(startup(initialize: () => initialization.future));
    await tester.pumpWidget(const SizedBox.shrink());
    initialization.complete();
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('logo pauses in background and resumes when the app returns', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: FcAnimatedBrandMark())),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.binding.hasScheduledFrame, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('turning on reduced motion stops an already moving logo', (
    tester,
  ) async {
    final initialization = Completer<void>();
    await tester.pumpWidget(startup(initialize: () => initialization.future));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpWidget(
      startup(initialize: () => initialization.future, reduceMotion: true),
    );
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    initialization.complete();
    await tester.pumpAndSettle();
    expect(find.text('App ready'), findsOneWidget);
  });

  testWidgets('startup error remains usable on small screens with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: FitCoachTheme.light,
        builder: (context, child) => MediaQuery(
          data:
              MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(2)),
          child: child!,
        ),
        home: StartupScreen(
          status: 'CoachRing couldn’t start. Please try again.',
          onRetry: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Try again'));
    expect(find.text('Try again').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

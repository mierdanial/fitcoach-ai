import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth/auth_gate.dart';
import 'core/startup/app_startup.dart';
import 'core/theme/app_theme.dart';
import 'firebase_options.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  runApp(
    const ProviderScope(
      child: FitCoachApp(),
    ),
  );
}

Future<void> _initializeFirebase() async {
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
}

class FitCoachApp extends StatelessWidget {
  const FitCoachApp({
    super.key,
  });

  @override
  Widget build(
    BuildContext context,
  ) {
    return MaterialApp(
      title: 'FitCoach AI',
      debugShowCheckedModeBanner: false,
      theme: FitCoachTheme.dark,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: FitCoachTheme.systemUiOverlay,
        child: child!,
      ),
      home: AppStartup(
        initialize: _initializeFirebase,
        child: const AuthGate(),
      ),
    );
  }
}

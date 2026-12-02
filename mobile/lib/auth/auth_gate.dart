import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../core/startup/startup_ready.dart';
import '../platform/screens/role_gate.dart';
import '../screens/auth/login_screen.dart';
import '../screens/auth/verify_email_screen.dart';
import '../screens/startup_screen.dart';

class AuthGate extends StatelessWidget {
  const AuthGate({
    super.key,
  });

  @override
  Widget build(
    BuildContext context,
  ) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.userChanges(),
      builder: (
        context,
        snapshot,
      ) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const StartupScreen(status: 'Restoring your session…');
        }

        final user = snapshot.data;

        // ------------------------------------------
        // NOT LOGGED IN
        // ------------------------------------------

        if (user == null) {
          return const StartupReady(child: LoginScreen());
        }

        // ------------------------------------------
        // LOGGED IN BUT EMAIL NOT VERIFIED
        // ------------------------------------------

        if (!user.emailVerified) {
          return const StartupReady(child: VerifyEmailScreen());
        }

        // ------------------------------------------
        // LOGGED IN + VERIFIED: route by role and workspace
        // ------------------------------------------

        return RoleGate(key: ValueKey(user.uid));
      },
    );
  }
}

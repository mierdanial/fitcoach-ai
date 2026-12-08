import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../ui/components.dart';
import '../../widgets/auth_frame.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';

class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({super.key});

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  bool _checking = false;
  bool _resending = false;
  bool _signingOut = false;

  String? _message;
  Color _tone = FitCoachColors.info;

  Future<void> _checkVerification() async {
    setState(() {
      _checking = true;
      _message = null;
    });

    try {
      final user = FirebaseAuth.instance.currentUser;

      if (user == null) {
        return;
      }

      await user.reload();

      final refreshedUser = FirebaseAuth.instance.currentUser;

      if (!mounted) {
        return;
      }

      if (refreshedUser?.emailVerified == true) {
        await refreshedUser!.getIdToken(true);

        if (!mounted) {
          return;
        }

        setState(() {
          _tone = FitCoachColors.success;
          _message = 'Email verified successfully.';
        });

        // userChanges() in AuthGate will
        // detect the refreshed Firebase user
        // and automatically open CoachRing.
      } else {
        setState(() {
          _tone = FitCoachColors.warning;
          _message = 'Your email is not verified yet. '
              'Please open the verification link '
              'sent to your email.';
        });
      }
    } on FirebaseAuthException catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _tone = FitCoachColors.danger;
        _message = error.message ?? 'Unable to check verification.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _checking = false;
        });
      }
    }
  }

  Future<void> _resendVerification() async {
    setState(() {
      _resending = true;
      _message = null;
    });

    try {
      final user = FirebaseAuth.instance.currentUser;

      if (user == null) {
        return;
      }

      await user.sendEmailVerification();

      if (!mounted) {
        return;
      }

      setState(() {
        _tone = FitCoachColors.info;
        _message = 'Verification email sent again. '
            'Please check your inbox and spam folder.';
      });
    } on FirebaseAuthException catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _tone = FitCoachColors.danger;
        _message = error.message ?? 'Unable to resend verification email.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _resending = false;
        });
      }
    }
  }

  Future<void> _signOut() async {
    setState(() {
      _signingOut = true;
    });

    try {
      await FirebaseAuth.instance.signOut();
    } finally {
      if (mounted) {
        setState(() {
          _signingOut = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final theme = Theme.of(context).textTheme;
    final message = _message;

    return AuthFrame(
      centered: true,
      child: FcCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Align(
              alignment: Alignment.centerLeft,
              child: FcIconTile(Icons.mail_outline, size: 44),
            ),
            const SizedBox(height: 14),
            Text('Verify your email', style: theme.headlineMedium?.copyWith(fontSize: 22)),
            const SizedBox(height: 6),
            Text.rich(TextSpan(style: theme.bodyMedium, children: [
              const TextSpan(text: 'We sent a verification link to '),
              TextSpan(
                  text: user?.email ?? 'your email address',
                  style: const TextStyle(fontWeight: FontWeight.w600, color: FitCoachColors.textPrimary)),
              const TextSpan(text: '. Open the link, then come back and continue.'),
            ])),
            if (message != null) ...[
              const SizedBox(height: 14),
              NoticeBanner(
                icon: _tone == FitCoachColors.success
                    ? Icons.check_circle_outline
                    : _tone == FitCoachColors.info
                        ? Icons.info_outline
                        : Icons.error_outline,
                color: _tone,
                title: message,
              ),
            ],
            const SizedBox(height: 16),
            FcPrimaryButton(
              label: _checking ? 'Checking…' : "I've verified — continue",
              loading: _checking,
              onPressed: _checking ? null : _checkVerification,
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _resending ? null : _resendVerification,
              child: Text(_resending ? 'Sending…' : 'Resend email'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _signingOut ? null : _signOut,
              style: TextButton.styleFrom(foregroundColor: FitCoachColors.textSecondary),
              child: const Text('Sign out'),
            ),
          ],
        ),
      ),
    );
  }
}

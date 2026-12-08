import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../auth/auth_service.dart';
import '../../widgets/auth_frame.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/fc_card.dart';
import '../../widgets/fc_ui.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _emailController = TextEditingController();

  final _authService = AuthService();

  bool _loading = false;
  String? _sentTo;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _sendReset() async {
    final email = _emailController.text.trim();

    if (email.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter your email address.')),
      );

      return;
    }

    setState(() {
      _loading = true;
    });

    try {
      await _authService.sendPasswordReset(email);

      if (!mounted) {
        return;
      }

      setState(() => _sentTo = email);
    } on FirebaseAuthException catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.message ?? 'Unable to send password reset email.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final sentTo = _sentTo;
    return AuthFrame(
      title: 'Reset password',
      subtitle: 'Enter your email and we’ll send you a link to choose a new password.',
      onBack: _loading ? null : () => Navigator.pop(context),
      child: FcCard(
        child: sentTo != null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FcIconTile(Icons.mark_email_read_outlined, color: FitCoachColors.success),
                  const SizedBox(height: 12),
                  Text('Check your inbox', style: theme.titleMedium),
                  const SizedBox(height: 4),
                  Text.rich(TextSpan(style: theme.bodyMedium, children: [
                    const TextSpan(text: 'We sent a reset link to '),
                    TextSpan(
                        text: sentTo,
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, color: FitCoachColors.textPrimary)),
                    const TextSpan(text: '. Check your spam folder if it does not arrive.'),
                  ])),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FcPrimaryButton(
                      label: 'Back to sign in',
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AuthField(
                    label: 'Email address',
                    child: TextField(
                      controller: _emailController,
                      enabled: !_loading,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      onSubmitted: (_) => _sendReset(),
                      decoration: const InputDecoration(hintText: 'you@example.com'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FcPrimaryButton(
                    label: _loading ? 'Sending link…' : 'Send reset link',
                    loading: _loading,
                    onPressed: _sendReset,
                  ),
                ],
              ),
      ),
    );
  }
}

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../auth/auth_service.dart';

class ForgotPasswordScreen
    extends StatefulWidget {
  const ForgotPasswordScreen({
    super.key,
  });

  @override
  State<ForgotPasswordScreen>
      createState() =>
          _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState
    extends State<
        ForgotPasswordScreen> {
  final _emailController =
      TextEditingController();

  final _authService =
      AuthService();

  bool _loading = false;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _sendReset() async {
    final email =
        _emailController.text.trim();

    if (email.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(
        const SnackBar(
          content: Text(
            'Enter your email address.',
          ),
        ),
      );

      return;
    }

    setState(() {
      _loading = true;
    });

    try {
      await _authService
          .sendPasswordReset(
        email,
      );

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context)
          .showSnackBar(
        const SnackBar(
          content: Text(
            'Password reset email sent.',
          ),
        ),
      );

      Navigator.pop(context);
    } on FirebaseAuthException catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context)
          .showSnackBar(
        SnackBar(
          content: Text(
            error.message ??
                'Unable to send password reset email.',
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
  Widget build(
    BuildContext context,
  ) {
    return Scaffold(
      appBar: AppBar(
        title:
            const Text(
          'Reset Password',
        ),
      ),
      body: Padding(
        padding:
            const EdgeInsets.all(
          24,
        ),
        child: Column(
          children: [
            const SizedBox(
              height: 30,
            ),

            const Icon(
              Icons.lock_reset,
              size: 70,
            ),

            const SizedBox(
              height: 24,
            ),

            const Text(
              'Enter your email and we will send you a password reset link.',
              textAlign:
                  TextAlign.center,
            ),

            const SizedBox(
              height: 24,
            ),

            TextField(
              controller:
                  _emailController,
              keyboardType:
                  TextInputType
                      .emailAddress,
              decoration:
                  const InputDecoration(
                labelText: 'Email',
                prefixIcon:
                    Icon(
                  Icons.email_outlined,
                ),
              ),
            ),

            const SizedBox(
              height: 24,
            ),

            SizedBox(
              width:
                  double.infinity,
              child: FilledButton(
                onPressed:
                    _loading
                        ? null
                        : _sendReset,
                child: _loading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child:
                            CircularProgressIndicator(
                          strokeWidth:
                              2,
                        ),
                      )
                    : const Text(
                        'Send Reset Email',
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../auth/auth_service.dart';
import '../../widgets/auth_frame.dart';
import '../../widgets/fc_ui.dart';
import '../../widgets/fc_card.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();

  final _emailController = TextEditingController();

  final _passwordController = TextEditingController();

  final _confirmPasswordController = TextEditingController();

  final _authService = AuthService();

  bool _loading = false;
  bool _hidePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();

    super.dispose();
  }

  String _firebaseMessage(FirebaseAuthException error) {
    switch (error.code) {
      case 'email-already-in-use':
        return 'An account already exists with this email.';

      case 'invalid-email':
        return 'Please enter a valid email address.';

      case 'weak-password':
        return 'Password is too weak.';

      default:
        return error.message ?? 'Registration failed.';
    }
  }

  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _loading = true;
    });

    try {
      await _authService.register(
        email: _emailController.text,
        password: _passwordController.text,
      );

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Account created. A verification email has been sent.'),
        ),
      );

      Navigator.pop(context);
    } on FirebaseAuthException catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_firebaseMessage(error))));
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AuthFrame(
        title: 'Create account',
        subtitle: 'Train with your AI coach, join a gym or run your coaching business.',
        onBack: _loading ? null : () => Navigator.pop(context),
        footer: AuthFooterLink(
          prompt: 'Already have an account?',
          action: 'Sign in',
          onPressed: _loading ? null : () => Navigator.pop(context),
        ),
        child: Form(
          key: _formKey,
          child: FcCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AuthField(
                  label: 'Email address',
                  child: TextFormField(
                    controller: _emailController,
                    enabled: !_loading,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(hintText: 'you@example.com'),
                    validator: (value) =>
                        value == null || !value.contains('@') ? 'Enter a valid email.' : null,
                  ),
                ),
                const SizedBox(height: 12),
                AuthField(
                  label: 'Password',
                  child: TextFormField(
                    controller: _passwordController,
                    enabled: !_loading,
                    obscureText: _hidePassword,
                    autofillHints: const [AutofillHints.newPassword],
                    decoration: InputDecoration(
                      hintText: 'At least 6 characters',
                      suffixIcon: IconButton(
                        tooltip: _hidePassword ? 'Show password' : 'Hide password',
                          iconSize: 18,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(width: 36, height: 36),
                        onPressed:
                            _loading ? null : () => setState(() => _hidePassword = !_hidePassword),
                        icon: Icon(
                          _hidePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    validator: (value) => value == null || value.isEmpty
                        ? 'Enter a password.'
                        : value.length < 6
                            ? 'Password must be at least 6 characters.'
                            : null,
                  ),
                ),
                const SizedBox(height: 12),
                AuthField(
                  label: 'Confirm password',
                  child: TextFormField(
                    controller: _confirmPasswordController,
                    enabled: !_loading,
                    obscureText: true,
                    decoration: const InputDecoration(hintText: 'Re-enter password'),
                    validator: (value) =>
                        value != _passwordController.text ? 'Passwords do not match.' : null,
                  ),
                ),
                const SizedBox(height: 16),
                FcPrimaryButton(
                  label: _loading ? 'Creating account…' : 'Create account',
                  loading: _loading,
                  onPressed: _register,
                ),
              ],
            ),
          ),
        ),
      );
}

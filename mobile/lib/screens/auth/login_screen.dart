import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../auth/auth_service.dart';
import '../../widgets/auth_frame.dart';
import '../../widgets/fc_ui.dart';
import '../../widgets/fc_card.dart';
import 'forgot_password_screen.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();

  final _emailController = TextEditingController();

  final _passwordController = TextEditingController();

  final _authService = AuthService();

  bool _loading = false;
  bool _googleLoading = false;
  bool _hidePassword = true;
  bool _showSignIn = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();

    super.dispose();
  }

  // ==================================================
  // FIREBASE ERROR MESSAGE
  // ==================================================

  String _firebaseMessage(FirebaseAuthException error) {
    switch (error.code) {
      case 'invalid-email':
        return 'Invalid email address.';

      case 'user-disabled':
        return 'This account has been disabled.';

      case 'invalid-credential':
        return 'Incorrect email or password.';

      case 'user-not-found':
        return 'No account exists with this email.';

      case 'wrong-password':
        return 'Incorrect password.';

      case 'too-many-requests':
        return 'Too many attempts. Try again later.';

      case 'account-exists-with-different-credential':
        return ('An account already exists with this '
            'email using another sign-in method.');

      case 'google-id-token-missing':
        return ('Google Sign-In did not return '
            'a valid authentication token.');

      default:
        return error.message ?? 'Unable to sign in.';
    }
  }

  // ==================================================
  // GOOGLE ERROR MESSAGE
  // ==================================================

  String _googleMessage(GoogleSignInException error) {
    switch (error.code) {
      case GoogleSignInExceptionCode.canceled:
        return 'Google Sign-In was cancelled.';

      case GoogleSignInExceptionCode.interrupted:
        return ('Google Sign-In was interrupted. '
            'Please try again.');

      case GoogleSignInExceptionCode.clientConfigurationError:
        return ('Google Sign-In configuration is '
            'incomplete. Check your SHA-1 and '
            'Firebase Android settings.');

      case GoogleSignInExceptionCode.providerConfigurationError:
        return ('Google authentication is not '
            'configured correctly.');

      case GoogleSignInExceptionCode.uiUnavailable:
        return ('Google Sign-In is currently unavailable.');

      default:
        return error.description ?? 'Unable to sign in with Google.';
    }
  }

  // ==================================================
  // EMAIL LOGIN
  // ==================================================

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _loading = true;
    });

    try {
      await _authService.login(
        email: _emailController.text,
        password: _passwordController.text,
      );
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

  // ==================================================
  // GOOGLE LOGIN
  // ==================================================

  Future<void> _googleLogin() async {
    setState(() {
      _googleLoading = true;
    });

    try {
      await _authService.signInWithGoogle();

      // No Navigator command is required.
      //
      // AuthGate listens to Firebase and
      // automatically opens CoachRing when
      // authentication succeeds.
    } on GoogleSignInException catch (error) {
      debugPrint(
        'GOOGLE SIGN-IN ERROR: '
        'code=${error.code}, '
        'description=${error.description}',
      );

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_googleMessage(error))));
    } on FirebaseAuthException catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_firebaseMessage(error))));
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Unable to sign in with Google.\n'
            '$error',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _googleLoading = false;
        });
      }
    }
  }

  // ==================================================
  // UI
  // ==================================================

  @override
  Widget build(BuildContext context) {
    final busy = _loading || _googleLoading;
    final theme = Theme.of(context).textTheme;
    if (!_showSignIn) {
      return AuthFrame(
        title: 'Train smarter. Progress better.',
        subtitle: 'Your AI coach, your trainer and your progress in one place.',
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FcPrimaryButton(
              label: 'Get started',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const RegisterScreen()),
              ),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => setState(() => _showSignIn = true),
              child: const Text('Already have an account? Sign in'),
            ),
          ],
        ),
        child: FcCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: const [
              _WelcomeFeature(
                Icons.psychology_outlined,
                'Personalised workouts',
                'Built for your goals and your life.',
              ),
              Divider(height: 1),
              _WelcomeFeature(
                Icons.bar_chart_rounded,
                'Smarter insights',
                'See your progress. Find your next step.',
              ),
              Divider(height: 1),
              _WelcomeFeature(
                Icons.groups_2_outlined,
                'Coaching that connects',
                'Book sessions and train with your trainer or gym.',
              ),
            ],
          ),
        ),
      );
    }
    return AuthFrame(
      title: 'Welcome back',
      subtitle: 'Sign in to your training, clients and workspace.',
      onBack: busy ? null : () => setState(() => _showSignIn = false),
      backTooltip: 'Back to welcome',
      footer: AuthFooterLink(
        prompt: 'New to CoachRing?',
        action: 'Create account',
        onPressed: busy
            ? null
            : () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const RegisterScreen()),
                ),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FcCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AuthField(
                    label: 'Email address',
                    child: TextFormField(
                      controller: _emailController,
                      enabled: !busy,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(hintText: 'you@example.com'),
                      validator: (value) => value == null || value.trim().isEmpty
                          ? 'Enter your email.'
                          : null,
                    ),
                  ),
                  const SizedBox(height: 12),
                  AuthField(
                    label: 'Password',
                    trailing: TextButton(
                      onPressed: busy
                          ? null
                          : () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const ForgotPasswordScreen(),
                                ),
                              ),
                      child: const Text('Forgot password?'),
                    ),
                    child: TextFormField(
                      controller: _passwordController,
                      enabled: !busy,
                      obscureText: _hidePassword,
                      autofillHints: const [AutofillHints.password],
                      onFieldSubmitted: (_) {
                        if (!busy) _login();
                      },
                      decoration: InputDecoration(
                        hintText: 'Your password',
                        suffixIcon: IconButton(
                          tooltip: _hidePassword ? 'Show password' : 'Hide password',
                          iconSize: 18,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(width: 36, height: 36),
                          onPressed: busy
                              ? null
                              : () => setState(() => _hidePassword = !_hidePassword),
                          icon: Icon(
                            _hidePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      validator: (value) => value == null || value.isEmpty
                          ? 'Enter your password.'
                          : null,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FcPrimaryButton(
                    label: _loading ? 'Signing in…' : 'Sign in',
                    loading: _loading,
                    onPressed: busy ? null : _login,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text('or', style: theme.bodySmall),
                ),
                const Expanded(child: Divider()),
              ],
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: busy ? null : _googleLogin,
              icon: _googleLoading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.login, size: 18),
              label: Text(_googleLoading ? 'Signing in…' : 'Continue with Google'),
            ),
          ],
        ),
      ),
    );
  }
}

class _WelcomeFeature extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  const _WelcomeFeature(this.icon, this.title, this.subtitle);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            FcIconTile(icon, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      );
}

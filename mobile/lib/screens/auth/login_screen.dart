import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../auth/auth_service.dart';
import '../../core/theme/app_theme.dart';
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
      // automatically opens FitCoach when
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
    if (!_showSignIn) {
      return AuthFrame(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            const Center(child: FcBrandMark(size: 120)),
            const SizedBox(height: 40),
            Text.rich(
              const TextSpan(
                children: [
                  TextSpan(text: 'FitCoach '),
                  TextSpan(
                    text: 'AI',
                    style: TextStyle(color: FitCoachColors.purple),
                  ),
                ],
              ),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 42,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.5,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Train smarter. Progress better.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                color: FitCoachColors.textSecondary,
              ),
            ),
            const SizedBox(height: 36),
            const _WelcomeFeature(
              Icons.psychology_outlined,
              'Personalised workouts',
              'Built for your goals and your life.',
            ),
            const _WelcomeFeature(
              Icons.bar_chart_rounded,
              'Smarter insights',
              'See your progress. Find your next step.',
            ),
            const _WelcomeFeature(
              Icons.favorite_border,
              'Healthier, stronger you',
              'One workout at a time.',
            ),
            const SizedBox(height: 28),
            FcPrimaryButton(
              label: 'Get started',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const RegisterScreen()),
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => setState(() => _showSignIn = true),
              child: const Text('Already have an account? Sign in'),
            ),
          ],
        ),
      );
    }
    return AuthFrame(
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                tooltip: 'Back to welcome',
                onPressed:
                    busy ? null : () => setState(() => _showSignIn = false),
                icon: const Icon(Icons.arrow_back),
              ),
            ),
            const Center(child: FcBrandMark(size: 64)),
            const SizedBox(height: 24),
            Text(
              'Welcome back.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 8),
            const Text(
              'Your next chapter starts here.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 28),
            FcCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _emailController,
                    enabled: !busy,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      prefixIcon: Icon(Icons.email_outlined),
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Enter your email.'
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _passwordController,
                    enabled: !busy,
                    obscureText: _hidePassword,
                    autofillHints: const [AutofillHints.password],
                    onFieldSubmitted: (_) {
                      if (!busy) _login();
                    },
                    decoration: InputDecoration(
                      labelText: 'Password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        tooltip:
                            _hidePassword ? 'Show password' : 'Hide password',
                        onPressed: busy
                            ? null
                            : () => setState(
                                  () => _hidePassword = !_hidePassword,
                                ),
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
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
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
                  ),
                  const SizedBox(height: 8),
                  FcPrimaryButton(
                    label: _loading ? 'Signing in…' : 'Sign in',
                    loading: _loading,
                    onPressed: busy ? null : _login,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const Row(
              children: [
                Expanded(child: Divider()),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text('or'),
                ),
                Expanded(child: Divider()),
              ],
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: busy ? null : _googleLogin,
              icon: _googleLoading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.login),
              label: Text(
                _googleLoading ? 'Signing in…' : 'Continue with Google',
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: busy
                  ? null
                  : () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const RegisterScreen()),
                      ),
              child: const Text('New here? Create an account'),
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
        padding: const EdgeInsets.only(bottom: 20),
        child: Row(
          children: [
            FcIconTile(icon),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      );
}

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../auth/auth_service.dart';
import 'forgot_password_screen.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
  });

  @override
  State<LoginScreen> createState() =>
      _LoginScreenState();
}

class _LoginScreenState
    extends State<LoginScreen> {
  final _formKey =
      GlobalKey<FormState>();

  final _emailController =
      TextEditingController();

  final _passwordController =
      TextEditingController();

  final _authService =
      AuthService();

  bool _loading = false;
  bool _googleLoading = false;
  bool _hidePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();

    super.dispose();
  }

  // ==================================================
  // FIREBASE ERROR MESSAGE
  // ==================================================

  String _firebaseMessage(
    FirebaseAuthException error,
  ) {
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
        return (
          'An account already exists with this '
          'email using another sign-in method.'
        );

      case 'google-id-token-missing':
        return (
          'Google Sign-In did not return '
          'a valid authentication token.'
        );

      default:
        return error.message ??
            'Unable to sign in.';
    }
  }

  // ==================================================
  // GOOGLE ERROR MESSAGE
  // ==================================================

  String _googleMessage(
    GoogleSignInException error,
  ) {
    switch (error.code) {
      case GoogleSignInExceptionCode.canceled:
        return 'Google Sign-In was cancelled.';

      case GoogleSignInExceptionCode.interrupted:
        return (
          'Google Sign-In was interrupted. '
          'Please try again.'
        );

      case GoogleSignInExceptionCode
            .clientConfigurationError:
        return (
          'Google Sign-In configuration is '
          'incomplete. Check your SHA-1 and '
          'Firebase Android settings.'
        );

      case GoogleSignInExceptionCode
            .providerConfigurationError:
        return (
          'Google authentication is not '
          'configured correctly.'
        );

      case GoogleSignInExceptionCode.uiUnavailable:
        return (
          'Google Sign-In is currently unavailable.'
        );

      default:
        return error.description ??
            'Unable to sign in with Google.';
    }
  }

  // ==================================================
  // EMAIL LOGIN
  // ==================================================

  Future<void> _login() async {
    if (!_formKey.currentState!
        .validate()) {
      return;
    }

    setState(() {
      _loading = true;
    });

    try {
      await _authService.login(
        email:
            _emailController.text,
        password:
            _passwordController.text,
      );
    } on FirebaseAuthException catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context)
          .showSnackBar(
        SnackBar(
          content: Text(
            _firebaseMessage(error),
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

  // ==================================================
  // GOOGLE LOGIN
  // ==================================================

  Future<void> _googleLogin() async {
    setState(() {
      _googleLoading = true;
    });

    try {
      await _authService
          .signInWithGoogle();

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
          .showSnackBar(
        SnackBar(
          content: Text(
            'Google error: ${error.code}\n'
            '${error.description ?? ''}',
          ),
        ),
      );
    } on FirebaseAuthException catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context)
          .showSnackBar(
        SnackBar(
          content: Text(
            _firebaseMessage(error),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context)
          .showSnackBar(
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
  Widget build(
    BuildContext context,
  ) {
    final busy =
        _loading ||
        _googleLoading;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child:
              SingleChildScrollView(
            padding:
                const EdgeInsets.all(
              24,
            ),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment
                        .stretch,
                children: [
                  const Icon(
                    Icons
                        .fitness_center,
                    size: 72,
                  ),

                  const SizedBox(
                    height: 20,
                  ),

                  Text(
                    'FitCoach AI',
                    textAlign:
                        TextAlign.center,
                    style:
                        Theme.of(context)
                            .textTheme
                            .headlineLarge,
                  ),

                  const SizedBox(
                    height: 8,
                  ),

                  const Text(
                    'Your intelligent fitness coach',
                    textAlign:
                        TextAlign.center,
                  ),

                  const SizedBox(
                    height: 40,
                  ),

                  TextFormField(
                    controller:
                        _emailController,
                    keyboardType:
                        TextInputType
                            .emailAddress,
                    enabled:
                        !busy,
                    decoration:
                        const InputDecoration(
                      labelText:
                          'Email',
                      prefixIcon:
                          Icon(
                        Icons
                            .email_outlined,
                      ),
                    ),
                    validator: (value) {
                      if (value == null ||
                          value
                              .trim()
                              .isEmpty) {
                        return 'Enter your email.';
                      }

                      return null;
                    },
                  ),

                  const SizedBox(
                    height: 16,
                  ),

                  TextFormField(
                    controller:
                        _passwordController,
                    obscureText:
                        _hidePassword,
                    enabled:
                        !busy,
                    decoration:
                        InputDecoration(
                      labelText:
                          'Password',
                      prefixIcon:
                          const Icon(
                        Icons
                            .lock_outline,
                      ),
                      suffixIcon:
                          IconButton(
                        onPressed:
                            busy
                                ? null
                                : () {
                                    setState(
                                      () {
                                        _hidePassword =
                                            !_hidePassword;
                                      },
                                    );
                                  },
                        icon: Icon(
                          _hidePassword
                              ? Icons
                                  .visibility_outlined
                              : Icons
                                  .visibility_off_outlined,
                        ),
                      ),
                    ),
                    validator: (value) {
                      if (value == null ||
                          value.isEmpty) {
                        return 'Enter your password.';
                      }

                      return null;
                    },
                  ),

                  Align(
                    alignment:
                        Alignment
                            .centerRight,
                    child:
                        TextButton(
                      onPressed:
                          busy
                              ? null
                              : () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder:
                                          (_) =>
                                              const ForgotPasswordScreen(),
                                    ),
                                  );
                                },
                      child:
                          const Text(
                        'Forgot Password?',
                      ),
                    ),
                  ),

                  const SizedBox(
                    height: 8,
                  ),

                  FilledButton(
                    onPressed:
                        busy
                            ? null
                            : _login,
                    child:
                        _loading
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
                                'Sign In',
                              ),
                  ),

                  const SizedBox(
                    height: 20,
                  ),

                  Row(
                    children: [
                      const Expanded(
                        child:
                            Divider(),
                      ),

                      Padding(
                        padding:
                            const EdgeInsets
                                .symmetric(
                          horizontal:
                              12,
                        ),
                        child:
                            Text(
                          'OR',
                          style:
                              Theme.of(
                                    context,
                                  )
                                  .textTheme
                                  .bodySmall,
                        ),
                      ),

                      const Expanded(
                        child:
                            Divider(),
                      ),
                    ],
                  ),

                  const SizedBox(
                    height: 20,
                  ),

                  OutlinedButton.icon(
                    onPressed:
                        busy
                            ? null
                            : _googleLogin,
                    icon:
                        _googleLoading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(
                                  strokeWidth:
                                      2,
                                ),
                              )
                            : const Icon(
                                Icons.login,
                              ),
                    label: Text(
                      _googleLoading
                          ? 'Signing in...'
                          : 'Continue with Google',
                    ),
                  ),

                  const SizedBox(
                    height: 16,
                  ),

                  OutlinedButton(
                    onPressed:
                        busy
                            ? null
                            : () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder:
                                        (_) =>
                                            const RegisterScreen(),
                                  ),
                                );
                              },
                    child:
                        const Text(
                      'Create an Account',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
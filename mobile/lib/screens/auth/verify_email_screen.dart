import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({
    super.key,
  });

  @override
  State<VerifyEmailScreen> createState() =>
      _VerifyEmailScreenState();
}

class _VerifyEmailScreenState
    extends State<VerifyEmailScreen> {
  bool _checking = false;
  bool _resending = false;
  bool _signingOut = false;

  String? _message;

  Future<void> _checkVerification() async {
    setState(() {
      _checking = true;
      _message = null;
    });

    try {
      final user =
          FirebaseAuth.instance.currentUser;

      if (user == null) {
        return;
      }

      await user.reload();

      final refreshedUser =
          FirebaseAuth.instance.currentUser;

      if (!mounted) {
        return;
      }

      if (refreshedUser?.emailVerified ==
          true) {

        await refreshedUser!
          .getIdToken(true);

        if (!mounted) {
          return;
        }

        
        setState(() {
          _message =
              'Email verified successfully.';
        });

        // userChanges() in AuthGate will
        // detect the refreshed Firebase user
        // and automatically open FitCoach.
      } else {
        setState(() {
          _message =
              'Your email is not verified yet. '
              'Please open the verification link '
              'sent to your email.';
        });
      }
    } on FirebaseAuthException catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _message =
            error.message ??
                'Unable to check verification.';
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
      final user =
          FirebaseAuth.instance.currentUser;

      if (user == null) {
        return;
      }

      await user.sendEmailVerification();

      if (!mounted) {
        return;
      }

      setState(() {
        _message =
            'Verification email sent again. '
            'Please check your inbox and spam folder.';
      });
    } on FirebaseAuthException catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _message =
            error.message ??
                'Unable to resend verification email.';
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
  Widget build(
    BuildContext context,
  ) {
    final user =
        FirebaseAuth.instance.currentUser;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Verify Email',
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding:
                const EdgeInsets.all(
              24,
            ),
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(
                maxWidth: 500,
              ),
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment
                        .stretch,
                children: [
                  const Icon(
                    Icons.mark_email_unread_outlined,
                    size: 80,
                  ),

                  const SizedBox(
                    height: 24,
                  ),

                  Text(
                    'Verify your email',
                    textAlign:
                        TextAlign.center,
                    style:
                        Theme.of(context)
                            .textTheme
                            .headlineMedium,
                  ),

                  const SizedBox(
                    height: 16,
                  ),

                  Text(
                    'We sent a verification link to:',
                    textAlign:
                        TextAlign.center,
                  ),

                  const SizedBox(
                    height: 8,
                  ),

                  Text(
                    user?.email ??
                        'your email address',
                    textAlign:
                        TextAlign.center,
                    style:
                        const TextStyle(
                      fontWeight:
                          FontWeight.bold,
                    ),
                  ),

                  const SizedBox(
                    height: 20,
                  ),

                  const Text(
                    'Open the email, click the verification '
                    'link, then return to FitCoach AI and '
                    'press the button below.',
                    textAlign:
                        TextAlign.center,
                  ),

                  const SizedBox(
                    height: 28,
                  ),

                  FilledButton.icon(
                    onPressed:
                        _checking
                            ? null
                            : _checkVerification,
                    icon:
                        _checking
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(
                                Icons.verified_outlined,
                              ),
                    label: Text(
                      _checking
                          ? 'Checking...'
                          : 'I\'ve Verified My Email',
                    ),
                  ),

                  const SizedBox(
                    height: 12,
                  ),

                  OutlinedButton.icon(
                    onPressed:
                        _resending
                            ? null
                            : _resendVerification,
                    icon:
                        const Icon(
                      Icons.refresh,
                    ),
                    label: Text(
                      _resending
                          ? 'Sending...'
                          : 'Resend Verification Email',
                    ),
                  ),

                  const SizedBox(
                    height: 12,
                  ),

                  TextButton.icon(
                    onPressed:
                        _signingOut
                            ? null
                            : _signOut,
                    icon:
                        const Icon(
                      Icons.logout,
                    ),
                    label: const Text(
                      'Sign Out',
                    ),
                  ),

                  if (_message != null) ...[
                    const SizedBox(
                      height: 20,
                    ),

                    Container(
                      padding:
                          const EdgeInsets.all(
                        16,
                      ),
                      decoration:
                          BoxDecoration(
                        borderRadius:
                            BorderRadius.circular(
                          12,
                        ),
                        border:
                            Border.all(
                          color:
                              Theme.of(
                                context,
                              )
                                  .colorScheme
                                  .outline,
                        ),
                      ),
                      child: Text(
                        _message!,
                        textAlign:
                            TextAlign.center,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
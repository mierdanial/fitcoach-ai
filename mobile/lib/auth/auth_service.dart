import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

class AuthService {
  final FirebaseAuth _auth =
      FirebaseAuth.instance;

  static final GoogleSignIn _googleSignIn =
      GoogleSignIn.instance;

  static Future<void>? _googleInitialization;

  static const String _googleServerClientId =
      '237863343165-g7ptkbji75489n8hjd31qdjv5imom8tp.apps.googleusercontent.com';

  Stream<User?> get authStateChanges {
    return _auth.authStateChanges();
  }

  User? get currentUser {
    return _auth.currentUser;
  }

  // ==================================================
  // GOOGLE INITIALISATION
  // ==================================================

  Future<void> _ensureGoogleInitialized() {
    _googleInitialization ??=
        _googleSignIn.initialize(
      serverClientId:
          _googleServerClientId,
    );

    return _googleInitialization!;
  }

  // ==================================================
  // EMAIL REGISTRATION
  // ==================================================

  Future<UserCredential> register({
    required String email,
    required String password,
  }) async {
    final credential =
        await _auth
            .createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );

    await credential.user
        ?.sendEmailVerification();

    return credential;
  }

  // ==================================================
  // EMAIL LOGIN
  // ==================================================

  Future<UserCredential> login({
    required String email,
    required String password,
  }) async {
    return _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  }

  // ==================================================
  // GOOGLE LOGIN
  // ==================================================

  Future<UserCredential>
      signInWithGoogle() async {
    await _ensureGoogleInitialized();

    if (!_googleSignIn
        .supportsAuthenticate()) {
      throw Exception(
        'Google Sign-In is not supported '
        'on this platform.',
      );
    }

    final GoogleSignInAccount googleUser =
        await _googleSignIn.authenticate();

    final GoogleSignInAuthentication
        googleAuth =
        googleUser.authentication;

    final String? idToken =
        googleAuth.idToken;

    if (idToken == null ||
        idToken.isEmpty) {
      throw FirebaseAuthException(
        code:
            'google-id-token-missing',
        message:
            'Google did not return a valid '
            'ID token.',
      );
    }

    final OAuthCredential credential =
        GoogleAuthProvider.credential(
      idToken: idToken,
    );

    final userCredential =
        await _auth
            .signInWithCredential(
      credential,
    );

    // Force-refresh Firebase token so our
    // FastAPI backend immediately receives
    // the latest Firebase claims.
    await userCredential.user
        ?.getIdToken(true);

    return userCredential;
  }

  // ==================================================
  // LOGOUT
  // ==================================================

  Future<void> logout() async {
    try {
      await _ensureGoogleInitialized();

      await _googleSignIn.signOut();
    } catch (_) {
      // Continue with Firebase logout even if
      // Google logout is not required.
    }

    await _auth.signOut();
  }

  // ==================================================
  // PASSWORD RESET
  // ==================================================

  Future<void> sendPasswordReset(
    String email,
  ) async {
    await _auth
        .sendPasswordResetEmail(
      email: email.trim(),
    );
  }

  // ==================================================
  // EMAIL VERIFICATION
  // ==================================================

  Future<void>
      resendVerification() async {
    final user =
        _auth.currentUser;

    if (user != null &&
        !user.emailVerified) {
      await user
          .sendEmailVerification();
    }
  }
}
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';


class GoogleOnlyAccountException implements Exception {
  const GoogleOnlyAccountException();
  @override
  String toString() => 'user-signed-up-with-google';
}

class AuthRepository {
  AuthRepository({FirebaseAuth? auth, FirebaseFirestore? firestore})
    : _auth = auth ?? FirebaseAuth.instance,
      _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  Stream<User?> watchAuthState() => _auth.authStateChanges();
  User? get currentUser => _auth.currentUser;

  Future<UserCredential> register({
    required String email,
    required String password,
  }) async {
    final methods = await _signInMethods(email);
    if (methods.contains('google.com') && !methods.contains('password')) {
      throw const GoogleOnlyAccountException();
    }
    final result = await _auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    await ensureUserProfile(result.user!, hasPassword: true);
    // Firebase drops the password of an unverified account when its owner first
    // uses Google. Verifying the email lets both sign-in methods coexist.
    try {
      await result.user!.sendEmailVerification();
    } on FirebaseAuthException catch (_) {
      // The account exists either way; signInWithGoogle can restore a password.
    }
    return result;
  }

  Future<UserCredential> signIn({
    required String email,
    required String password,
  }) async {
    final methods = await _signInMethods(email);
    if (methods.contains('google.com') && !methods.contains('password')) {
      throw const GoogleOnlyAccountException();
    }
    try {
      final result = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      await ensureUserProfile(result.user!, hasPassword: true);
      return result;
    } on FirebaseAuthException catch (error) {
      if (error.code == 'user-not-found' && methods.contains('google.com')) {
        throw const GoogleOnlyAccountException();
      }
      rethrow;
    }
  }

  Future<List<String>> _signInMethods(String email) async {
    // Firebase deprecated this client-side discovery API in favor of
    // provider-neutral errors, but it is still the only safe way to explain
    // the Google-only/password mismatch to the user in this flow.
    // ignore: deprecated_member_use
    return _auth.fetchSignInMethodsForEmail(email);
  }

  Future<void> sendPasswordReset(String email) =>
      _auth.sendPasswordResetEmail(email: email);
  Future<void> signOut() => _auth.signOut();

  static Future<void>? _googleInitialization;

  Future<UserCredential> signInWithGoogle() async {
    // Web: Firebase popup avoids google_sign_in_web ClientID assertion.
    final result = kIsWeb
        ? await _auth.signInWithPopup(GoogleAuthProvider())
        : await _auth.signInWithCredential(await _googleCredential());
    await ensureUserProfile(result.user!);
    return result;
  }

  /// Adds Google to the signed-in password account, keeping its password.
  Future<void> connectGoogle() async {
    final user = _auth.currentUser!;
    if (kIsWeb) {
      await user.linkWithPopup(GoogleAuthProvider());
    } else {
      await user.linkWithCredential(await _googleCredential());
    }
  }

  Future<AuthCredential> _googleCredential() async {
    _googleInitialization ??= GoogleSignIn.instance.initialize();
    await _googleInitialization;
    if (!GoogleSignIn.instance.supportsAuthenticate()) {
      throw UnsupportedError(
        'Google sign-in is not supported on this platform.',
      );
    }
    final account = await GoogleSignIn.instance.authenticate();
    return GoogleAuthProvider.credential(
      idToken: account.authentication.idToken,
    );
  }

  /// True when [user] signed up with a password that Firebase removed because
  /// the email was still unverified at their first Google sign-in.
  Future<bool> lostPassword(User user) async {
    if (user.providerData.any((p) => p.providerId == 'password')) return false;
    final profile = await _firestore.collection('users').doc(user.uid).get();
    return profile.data()?['hasPassword'] == true;
  }

  Future<void> restorePassword(User user, String password) =>
      user.linkWithCredential(
        EmailAuthProvider.credential(email: user.email!, password: password),
      );

  /// Accepts a Google-only account after the user declines to restore a password.
  Future<void> forgetPassword(User user) =>
      _firestore.collection('users').doc(user.uid).set({
        'hasPassword': false,
      }, SetOptions(merge: true));

  Future<void> ensureUserProfile(User user, {bool hasPassword = false}) {
    return _firestore.collection('users').doc(user.uid).set({
      'displayName': user.displayName ?? 'Story keeper',
      // For admins in the Firebase console; rules hide it from other users.
      'email': ?user.email,
      'preferredLanguage': 'en',
      'timeZone': DateTime.now().timeZoneName,
      'updatedAt': FieldValue.serverTimestamp(),
      if (hasPassword) 'hasPassword': true,
    }, SetOptions(merge: true));
  }
}

/// With email enumeration protection on, Firebase will not reveal whether an
/// account is Google-only, so failed password attempts point at both fixes.
String authErrorMessage(FirebaseAuthException error) => switch (error.code) {
  'invalid-credential' ||
  'INVALID_LOGIN_CREDENTIALS' ||
  'invalid-login-credentials' ||
  'wrong-password' ||
  'user-not-found' =>
    'Wrong email or password. If you signed up with Google, sign in with Google please.',
  'email-already-in-use' =>
    'This email already has an account. Sign in, or if you signed up with Google, sign in with Google please.',
  _ => error.message ?? error.code,
};

import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:logging/logging.dart';
import 'package:pod_cast_app/core/config/firebase_config.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/features/account/domain/auth_repository.dart';
import 'package:podcast_core/podcast_core.dart';

final _log = Logger('auth');

/// Google sign-in through Firebase Auth. The Google ID token is handed
/// straight to Firebase and never persisted by the app.
final class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository(
    this._prefs, {
    FirebaseAuth? auth,
    GoogleSignIn? google,
  }) : _auth = auth ?? FirebaseAuth.instance,
       _google = google ?? GoogleSignIn.instance;

  final AppPreferences _prefs;
  final FirebaseAuth _auth;
  final GoogleSignIn _google;
  Future<void>? _initialized;

  Future<void> _ensureInitialized() {
    final existing = _initialized;
    if (existing != null) return existing;
    final future = _google
        .initialize(
          serverClientId: kGoogleServerClientId,
          clientId: Platform.isIOS ? kGoogleIosClientId : null,
        )
        .catchError((Object e, StackTrace st) {
          _initialized = null;
          Error.throwWithStackTrace(e, st);
        });
    _initialized = future;
    return future;
  }

  static AppUser _map(User u) => AppUser(
    uid: u.uid,
    email: u.email,
    displayName: u.displayName,
    photoUrl: u.photoURL,
  );

  @override
  Stream<AppUser?> authStateChanges() =>
      _auth.userChanges().map((u) => u == null ? null : _map(u));

  @override
  Future<Result<AppUser>> signInWithGoogle() async {
    try {
      await _ensureInitialized();
      final account = await _google.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) {
        return const Err(UnexpectedFailure('missing id token'));
      }
      final cred = await _auth.signInWithCredential(
        GoogleAuthProvider.credential(idToken: idToken),
      );
      final user = cred.user;
      if (user == null) return const Err(UnexpectedFailure('no user'));
      return Ok(_map(user));
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return const Err(CanceledFailure());
      }
      _log.warning('Google sign-in failed: ${e.code.name}');
      return Err(UnexpectedFailure(e.code));
    } on FirebaseAuthException catch (e) {
      _log.warning('Firebase sign-in failed: ${e.code}');
      return Err(UnexpectedFailure(e.code));
    } on Object catch (e) {
      _log.warning('Sign-in failed: ${e.runtimeType}');
      return Err(UnexpectedFailure(e));
    }
  }

  @override
  Future<void> signOut() async {
    final uid = _auth.currentUser?.uid;
    try {
      await _auth.signOut();
    } finally {
      try {
        await _ensureInitialized();
        await _google.signOut();
      } on Object catch (e) {
        _log.warning('Google sign-out failed: ${e.runtimeType}');
      }
      if (uid != null) await _prefs.clearSyncCursors(uid);
    }
  }
}

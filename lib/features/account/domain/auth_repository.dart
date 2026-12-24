import 'package:flutter/foundation.dart' show immutable;
import 'package:podcast_core/podcast_core.dart';

/// The signed-in user. Never logged.
@immutable
final class AppUser {
  const AppUser({
    required this.uid,
    this.email,
    this.displayName,
    this.photoUrl,
  });

  final String uid;
  final String? email;
  final String? displayName;
  final String? photoUrl;

  @override
  bool operator ==(Object other) =>
      other is AppUser &&
      other.uid == uid &&
      other.email == email &&
      other.displayName == displayName &&
      other.photoUrl == photoUrl;

  @override
  int get hashCode => Object.hash(uid, email, displayName, photoUrl);

  @override
  String toString() => 'AppUser(…)';
}

/// Optional Google sign-in. The app never stores OAuth tokens itself.
abstract interface class AuthRepository {
  Stream<AppUser?> authStateChanges();

  /// `Err(CanceledFailure)` when the user dismisses the picker.
  Future<Result<AppUser>> signInWithGoogle();

  /// Signs out of Firebase and Google. Local data is kept.
  Future<void> signOut();
}

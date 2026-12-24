import 'package:pod_cast_app/features/account/domain/auth_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// Used when Firebase could not be initialized.
final class UnavailableAuthRepository implements AuthRepository {
  const UnavailableAuthRepository();

  @override
  Stream<AppUser?> authStateChanges() => Stream.value(null);

  @override
  Future<Result<AppUser>> signInWithGoogle() async => const Err(
    UnexpectedFailure('Sign-in is not available on this device right now.'),
  );

  @override
  Future<void> signOut() async {}
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/features/account/data/firebase_auth_repository.dart';
import 'package:pod_cast_app/features/account/data/unavailable_auth_repository.dart';
import 'package:pod_cast_app/features/account/domain/auth_repository.dart';

/// Whether `Firebase.initializeApp` succeeded; set in bootstrap.
final firebaseAvailableProvider = Provider<bool>((_) => false);

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => ref.watch(firebaseAvailableProvider)
      ? FirebaseAuthRepository(ref.watch(appPreferencesProvider))
      : const UnavailableAuthRepository(),
);

final authStateProvider = StreamProvider<AppUser?>(
  (ref) => ref.watch(authRepositoryProvider).authStateChanges(),
);

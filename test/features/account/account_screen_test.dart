import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/features/account/data/auth_providers.dart';
import 'package:pod_cast_app/features/account/domain/auth_repository.dart';
import 'package:pod_cast_app/features/sync/data/sync_providers.dart';
import 'package:pod_cast_app/features/sync/domain/sync_repository.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

Future<FakeAuthRepository> pumpAccount(
  WidgetTester tester, {
  AppUser? user,
  bool available = true,
  FakeSyncRepository? sync,
}) async {
  final auth = FakeAuthRepository(user: user);
  await pumpApp(
    tester,
    initialLocation: Routes.account,
    overrides: [
      firebaseAvailableProvider.overrideWithValue(available),
      authRepositoryProvider.overrideWithValue(auth),
      syncRepositoryProvider.overrideWithValue(sync ?? FakeSyncRepository()),
    ],
  );
  await settle(tester);
  return auth;
}

void main() {
  testWidgets('signed out: sign in shows the user', (tester) async {
    await pumpAccount(tester);
    expect(find.text('Back up your library'), findsOneWidget);
    await tester.tap(find.text('Sign in with Google'));
    await settle(tester);
    expect(find.text('Ada'), findsOneWidget);
    expect(find.text('a@example.com'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
  });

  testWidgets('signed in: sign out returns to signed-out state', (
    tester,
  ) async {
    final auth = await pumpAccount(
      tester,
      user: const AppUser(uid: 'u1', displayName: 'Ada'),
    );
    await tester.tap(find.text('Sign out'));
    await settle(tester);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(auth.signOuts, 0);

    await tester.tap(find.text('Sign out'));
    await settle(tester);
    expect(find.textContaining('stay on this device'), findsWidgets);
    await tester.tap(find.text('Sign out').last);
    await settle(tester);
    expect(auth.signOuts, 1);
    expect(find.text('Sign in with Google'), findsOneWidget);
  });

  testWidgets('shows the sync status and syncs on request', (tester) async {
    final sync = FakeSyncRepository(
      SyncStatus(
        SyncPhase.idle,
        lastSyncedAt: DateTime.now().subtract(const Duration(minutes: 5)),
      ),
    );
    await pumpAccount(
      tester,
      user: const AppUser(uid: 'u1'),
      sync: sync,
    );
    expect(find.text('Synced 5 min ago'), findsOneWidget);
    await tester.tap(find.text('Sync now'));
    expect(sync.syncs, 1);

    sync.current = const SyncStatus(SyncPhase.syncing);
    await settle(tester);
    expect(find.text('Syncing…'), findsOneWidget);
    sync.current = const SyncStatus(
      SyncPhase.error,
      failure: NetworkFailure('offline'),
    );
    await settle(tester);
    expect(find.text('Offline. Will sync when connected'), findsOneWidget);
    sync.current = const SyncStatus(
      SyncPhase.error,
      failure: UnexpectedFailure('permission-denied'),
    );
    await settle(tester);
    expect(find.text('Sync failed. Will try again'), findsOneWidget);
  });

  testWidgets('deleting cloud data asks first', (tester) async {
    final sync = FakeSyncRepository();
    await pumpAccount(
      tester,
      user: const AppUser(uid: 'u1'),
      sync: sync,
    );
    await tester.tap(find.text('Delete cloud data'));
    await settle(tester);
    expect(sync.deletes, 0);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(sync.deletes, 1);
    expect(find.text('Cloud data deleted'), findsOneWidget);
  });

  testWidgets('a failed deletion stays signed in and says so', (tester) async {
    final sync = FakeSyncRepository()
      ..deleteResult = const Err(NetworkFailure('offline'));
    final auth = await pumpAccount(
      tester,
      user: const AppUser(uid: 'u1'),
      sync: sync,
    );
    await tester.tap(find.text('Delete cloud data'));
    await settle(tester);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(auth.signOuts, 0);
    expect(find.textContaining("Couldn't delete"), findsOneWidget);
  });

  group('signing in with another account', () {
    Future<(FakeAuthRepository, FakeSyncRepository)> pumpSwitch(
      WidgetTester tester,
    ) async {
      final sync = FakeSyncRepository(
        const SyncStatus(SyncPhase.confirmAccount),
      );
      final auth = await pumpAccount(
        tester,
        user: const AppUser(uid: 'u2', email: 'b@example.com'),
        sync: sync,
      );
      expect(find.text('Combine with this account?'), findsOneWidget);
      expect(find.textContaining('combined with b@example.com'), findsOne);
      return (auth, sync);
    }

    testWidgets('continues once confirmed', (tester) async {
      final (auth, sync) = await pumpSwitch(tester);
      await tester.tap(find.text('Combine'));
      await settle(tester);
      expect(sync.confirmations, 1);
      expect(auth.signOuts, 0);
      expect(find.text('Combine with this account?'), findsNothing);
    });

    testWidgets('is asked again if the screen below goes away', (tester) async {
      final (auth, sync) = await pumpSwitch(tester);
      final context = tester.element(find.text('Combine with this account?'));
      GoRouter.of(context).go(Routes.inbox);
      await settle(tester);
      await settle(tester);
      expect(find.text('Combine with this account?'), findsOneWidget);
      expect(sync.confirmations + auth.signOuts, 0);
    });

    testWidgets('signs out when declined', (tester) async {
      final (auth, sync) = await pumpSwitch(tester);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(sync.confirmations, 0);
      expect(auth.signOuts, 1);
    });
  });

  testWidgets('sign-in error shows a snackbar', (tester) async {
    final auth = await pumpAccount(tester);
    auth.nextSignIn = const Err(UnexpectedFailure('boom'));
    await tester.tap(find.text('Sign in with Google'));
    await settle(tester);
    expect(find.text("Couldn't sign in. Try again later."), findsOneWidget);
  });

  testWidgets('canceled sign-in is silent', (tester) async {
    final auth = await pumpAccount(tester);
    auth.nextSignIn = const Err(CanceledFailure());
    await tester.tap(find.text('Sign in with Google'));
    await settle(tester);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Sign in with Google'), findsOneWidget);
  });

  testWidgets('without Firebase the button is disabled', (tester) async {
    await pumpAccount(tester, available: false);
    final button = tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text('Sign in with Google'),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    expect(button.onPressed, isNull);
  });
}

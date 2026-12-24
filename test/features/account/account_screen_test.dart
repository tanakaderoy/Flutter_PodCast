import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/features/account/data/auth_providers.dart';
import 'package:pod_cast_app/features/account/domain/auth_repository.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

Future<FakeAuthRepository> pumpAccount(
  WidgetTester tester, {
  AppUser? user,
  bool available = true,
}) async {
  final auth = FakeAuthRepository(user: user);
  await pumpApp(
    tester,
    initialLocation: Routes.account,
    overrides: [
      firebaseAvailableProvider.overrideWithValue(available),
      authRepositoryProvider.overrideWithValue(auth),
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
    expect(auth.signOuts, 1);
    expect(find.text('Sign in with Google'), findsOneWidget);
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

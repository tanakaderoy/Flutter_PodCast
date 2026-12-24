import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/features/account/data/auth_providers.dart';
import 'package:podcast_core/podcast_core.dart';

/// Runs Google sign-in; shows a snackbar on failure, nothing on cancel.
/// Returns true when signed in.
Future<bool> signInWithGoogle(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final accessible = MediaQuery.accessibleNavigationOf(context);
  final l10n = context.l10n;
  final result = await ref.read(authRepositoryProvider).signInWithGoogle();
  switch (result) {
    case Ok():
      return true;
    case Err(failure: CanceledFailure()):
      return false;
    case Err():
      showAppSnackBar(
        messenger,
        l10n.accountSignInFailed,
        accessible: accessible,
      );
      return false;
  }
}

/// Outlined "Sign in with Google" button.
class GoogleSignInButton extends StatelessWidget {
  const GoogleSignInButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onPressed,
    icon: const Icon(Icons.login_rounded),
    label: Text(context.l10n.accountSignInWithGoogle),
  );
}

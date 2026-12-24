import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/features/account/data/auth_providers.dart';
import 'package:pod_cast_app/ui/components/user_avatar.dart';

/// Top-app-bar entry to Settings; shows the avatar when signed in.
class AccountAction extends ConsumerWidget {
  const AccountAction({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider).value;
    return IconButton(
      tooltip: context.l10n.accountActionTooltip,
      icon: user == null
          ? const Icon(Icons.account_circle_outlined)
          : UserAvatar(user: user),
      onPressed: onPressed,
    );
  }
}

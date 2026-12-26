import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/features/account/data/auth_providers.dart';
import 'package:pod_cast_app/features/sync/data/sync_providers.dart';
import 'package:pod_cast_app/features/sync/domain/sync_repository.dart';
import 'package:pod_cast_app/ui/components/user_avatar.dart';

/// Top-app-bar entry to Settings; shows the avatar when signed in.
class AccountAction extends ConsumerWidget {
  const AccountAction({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider).value;
    final syncFailed =
        user != null &&
        ref.watch(
          syncStatusProvider.select((s) {
            final status = s.value;
            return status?.phase == SyncPhase.error && !status!.offline;
          }),
        );
    return IconButton(
      tooltip: context.l10n.accountActionTooltip,
      icon: user == null
          ? const Icon(Icons.account_circle_outlined)
          : Badge(
              isLabelVisible: syncFailed,
              smallSize: 10,
              child: UserAvatar(user: user),
            ),
      onPressed: onPressed,
    );
  }
}

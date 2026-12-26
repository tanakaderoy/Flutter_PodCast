import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/account/data/auth_providers.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_section_card.dart';
import 'package:pod_cast_app/features/sync/presentation/sync_status_line.dart';
import 'package:pod_cast_app/ui/components/user_avatar.dart';

/// Account entry card showing the signed-in user or a sign-in prompt.
class AccountSection extends ConsumerWidget {
  const AccountSection({super.key, this.compact = true});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final user = ref.watch(authStateProvider).value;
    final name = user?.displayName?.trim();
    final email = user?.email?.trim();
    final title = user == null
        ? l10n.settingsAccountSignInTitle
        : (name != null && name.isNotEmpty ? name : l10n.accountSignedIn);
    final subtitle = user == null
        ? l10n.settingsAccountSignInSubtitle
        : (email != null && email.isNotEmpty ? email : null);

    return SettingsSectionCard(
      title: l10n.settingsAccountTitle,
      compact: compact,
      children: [
        ListTile(
          leading: user == null
              ? const ExcludeSemantics(
                  child: SizedBox.square(
                    dimension: Sizes.minTouch,
                    child: Icon(Icons.account_circle_outlined, size: 40),
                  ),
                )
              : UserAvatar(user: user, radius: 24),
          title: Text(title),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (subtitle != null) Text(subtitle),
              if (user != null) const SyncStatusLine(),
            ],
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => context.push(Routes.account),
        ),
      ],
    );
  }
}

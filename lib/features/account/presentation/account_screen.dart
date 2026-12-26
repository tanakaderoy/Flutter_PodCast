import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/core/widgets/async_value_view.dart';
import 'package:pod_cast_app/features/account/data/auth_providers.dart';
import 'package:pod_cast_app/features/account/domain/auth_repository.dart';
import 'package:pod_cast_app/features/account/presentation/sign_in.dart';
import 'package:pod_cast_app/features/sync/data/sync_providers.dart';
import 'package:pod_cast_app/features/sync/presentation/sync_status_line.dart';
import 'package:pod_cast_app/ui/components/user_avatar.dart';

/// Settings > Account (DESIGN_SYSTEM 11.11). Signing in is optional.
class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key});

  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final available = ref.watch(firebaseAvailableProvider);
    final user = ref.watch(authStateProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.accountTitle)),
      body: AsyncValueView(
        value: user,
        data: (user) => ListView(
          padding: const EdgeInsets.all(Space.xl),
          children: user == null
              ? _signedOut(context, available)
              : _signedIn(context, user),
        ),
      ),
    );
  }

  List<Widget> _signedOut(BuildContext context, bool available) => [
    Semantics(
      header: true,
      child: Text(
        context.l10n.accountBackUpTitle,
        style: context.text.titleLarge,
      ),
    ),
    const SizedBox(height: Space.md),
    Text(
      available
          ? context.l10n.accountSignInAvailableBody
          : context.l10n.accountSignInUnavailableBody,
      style: context.text.bodyMedium,
    ),
    const SizedBox(height: Space.xl),
    GoogleSignInButton(
      onPressed: !available || _busy
          ? null
          : () => unawaited(_run(() => signInWithGoogle(context, ref))),
    ),
  ];

  List<Widget> _signedIn(BuildContext context, AppUser user) {
    final name = user.displayName?.trim();
    final display = (name != null && name.isNotEmpty)
        ? name
        : context.l10n.accountSignedIn;
    final email = user.email?.trim();
    return [
      Row(
        children: [
          UserAvatar(user: user, radius: 28),
          const SizedBox(width: Space.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(display, style: context.text.titleMedium),
                ),
                if (email != null && email.isNotEmpty)
                  Text(email, style: context.text.bodyMedium),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: Space.lg),
      const SyncStatusLine(),
      const SizedBox(height: Space.lg),
      Text(context.l10n.accountSyncNote, style: context.text.bodyMedium),
      const SizedBox(height: Space.xl),
      FilledButton.tonal(
        onPressed: _busy
            ? null
            : () => unawaited(ref.read(syncRepositoryProvider).syncNow()),
        child: Text(context.l10n.accountSyncNow),
      ),
      const SizedBox(height: Space.md),
      OutlinedButton(
        onPressed: _busy ? null : () => unawaited(_run(_signOut)),
        child: Text(context.l10n.accountSignOut),
      ),
      const SizedBox(height: Space.md),
      TextButton(
        style: TextButton.styleFrom(foregroundColor: context.colors.error),
        onPressed: _busy ? null : () => unawaited(_run(_deleteCloudData)),
        child: Text(context.l10n.accountDeleteCloud),
      ),
    ];
  }

  Future<void> _signOut() async {
    final auth = ref.read(authRepositoryProvider);
    final l10n = context.l10n;
    final confirmed = await _confirm(
      title: l10n.accountSignOutTitle,
      message: l10n.accountSignOutMessage,
      action: l10n.accountSignOut,
    );
    if (confirmed) await auth.signOut();
  }

  Future<void> _deleteCloudData() async {
    final auth = ref.read(authRepositoryProvider);
    final sync = ref.read(syncRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final accessible = MediaQuery.accessibleNavigationOf(context);
    final l10n = context.l10n;
    final confirmed = await _confirm(
      title: l10n.accountDeleteCloudTitle,
      message: l10n.accountDeleteCloudMessage,
      action: l10n.settingsDeleteAction,
      destructive: true,
    );
    if (!confirmed) return;
    final deleted = await sync.deleteCloudData();
    // Staying signed in would upload this device's library again.
    if (deleted.isOk) await auth.signOut();
    showAppSnackBar(
      messenger,
      deleted.isOk
          ? l10n.accountDeleteCloudDone
          : l10n.accountDeleteCloudFailed,
      accessible: accessible,
    );
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String action,
    bool destructive = false,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.l10n.settingsCancelAction),
          ),
          TextButton(
            style: destructive
                ? TextButton.styleFrom(
                    foregroundColor: dialogContext.colors.error,
                  )
                : null,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }
}

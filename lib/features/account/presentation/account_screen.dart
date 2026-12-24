import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/async_value_view.dart';
import 'package:pod_cast_app/features/account/data/auth_providers.dart';
import 'package:pod_cast_app/features/account/domain/auth_repository.dart';
import 'package:pod_cast_app/features/account/presentation/sign_in.dart';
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
      appBar: AppBar(title: const Text('Account')),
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
    Text('Back up your library', style: context.text.titleLarge),
    const SizedBox(height: Space.md),
    Text(
      available
          ? 'Sign in to keep your subscriptions and listening progress in '
                'sync across devices. Everything works without an account.'
          : 'Sign-in is not available right now. Everything else works '
                'without an account.',
      style: context.text.bodyMedium,
    ),
    const SizedBox(height: Space.xl),
    GoogleSignInButton(
      onPressed: !available || _busy
          ? null
          : () => unawaited(_run(() => signInWithGoogle(context, ref))),
    ),
  ];

  List<Widget> _signedIn(BuildContext context, AppUser user) => [
    Row(
      children: [
        UserAvatar(user: user, radius: 28),
        const SizedBox(width: Space.lg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                user.displayName ?? 'Signed in',
                style: context.text.titleMedium,
              ),
              if (user.email case final email?)
                Text(email, style: context.text.bodyMedium),
            ],
          ),
        ),
      ],
    ),
    const SizedBox(height: Space.xl),
    Text(
      'Sync arrives in a later update. Signing out keeps everything on this '
      'device.',
      style: context.text.bodyMedium,
    ),
    const SizedBox(height: Space.xl),
    OutlinedButton(
      onPressed: _busy
          ? null
          : () => unawaited(
              _run(() => ref.read(authRepositoryProvider).signOut()),
            ),
      child: const Text('Sign out'),
    ),
  ];
}

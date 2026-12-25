import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/account/data/auth_providers.dart';
import 'package:pod_cast_app/features/account/presentation/sign_in.dart';
import 'package:pod_cast_app/ui/components/brand_mark.dart';

/// First launch only, skippable (DESIGN_SYSTEM 11.1).
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  bool _busy = false;

  Future<void> _continue() async {
    await ref.read(appPreferencesProvider).setOnboardingDone(true);
    if (mounted) context.go(Routes.home);
  }

  Future<void> _signIn() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (await signInWithGoogle(context, ref) && mounted) {
        await _continue();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.all(Space.xl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Spacer(),
                    const TanakaCastMark.badge(
                      size: 96,
                      shape: BrandBadgeShape.circle,
                    ),
                    const SizedBox(height: Space.xl),
                    Semantics(
                      header: true,
                      child: Text(
                        context.l10n.appTitle,
                        style: context.text.displaySmall,
                      ),
                    ),
                    const SizedBox(height: Space.xs),
                    Text(
                      context.l10n.welcomeTagline,
                      style: context.text.titleMedium?.copyWith(
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(height: Space.md),
                    Text(
                      context.l10n.welcomeBody,
                      style: context.text.bodyLarge?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(flex: 2),
                    const SizedBox(height: Space.xl),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _busy ? null : _continue,
                        child: Text(context.l10n.welcomeContinue),
                      ),
                    ),
                    if (ref.watch(firebaseAvailableProvider)) ...[
                      const SizedBox(height: Space.md),
                      SizedBox(
                        width: double.infinity,
                        child: GoogleSignInButton(
                          onPressed: _busy ? null : _signIn,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/account/data/auth_providers.dart';
import 'package:pod_cast_app/features/account/presentation/sign_in.dart';

/// First launch only, skippable (DESIGN_SYSTEM 11.1).
class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  Future<void> _continue(BuildContext context, WidgetRef ref) async {
    await ref.read(appPreferencesProvider).setOnboardingDone(true);
    if (context.mounted) context.go(Routes.home);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Spacer(),
              Icon(Icons.podcasts_rounded, size: 64, color: colors.primary),
              const SizedBox(height: Space.xl),
              Text('Podcasts', style: context.text.displaySmall),
              const SizedBox(height: Space.md),
              Text(
                'Follow shows, play episodes in the background and pick up '
                'right where you left off. No account needed; sign in only '
                'if you want a backup.',
                style: context.text.bodyLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const Spacer(flex: 2),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => _continue(context, ref),
                  child: const Text('Continue'),
                ),
              ),
              if (ref.watch(firebaseAvailableProvider)) ...[
                const SizedBox(height: Space.md),
                SizedBox(
                  width: double.infinity,
                  child: GoogleSignInButton(
                    onPressed: () async {
                      if (await signInWithGoogle(context, ref) &&
                          context.mounted) {
                        await _continue(context, ref);
                      }
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

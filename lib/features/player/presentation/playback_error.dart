import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';

/// Replaces the scrubber on Now Playing after a playback error
/// (DESIGN_SYSTEM 11.6).
class PlaybackErrorCard extends ConsumerWidget {
  const PlaybackErrorCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Card(
        margin: EdgeInsets.zero,
        color: colors.errorContainer,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            Space.lg,
            Space.sm,
            Space.sm,
            Space.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  context.l10n.playbackErrorMessage,
                  style: context.text.bodyMedium?.copyWith(
                    color: colors.onErrorContainer,
                  ),
                ),
              ),
              const SizedBox(width: Space.sm),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: colors.onErrorContainer,
                  minimumSize: const Size(Sizes.minTouch, Sizes.minTouch),
                ),
                onPressed: () => unawaited(
                  ref.read(playerControllerProvider.notifier).retry(),
                ),
                child: Text(context.l10n.commonRetry),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows a snackbar with Retry when playback fails while Now Playing, which
/// has its own error card, is closed.
class PlaybackErrorListener extends ConsumerWidget {
  const PlaybackErrorListener({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(playbackFailedProvider, (_, failed) {
      if (!failed || (PlayerPanelScope.maybeOf(context)?.expanded ?? false)) {
        return;
      }
      showAppSnackBar(
        ScaffoldMessenger.of(context),
        context.l10n.playbackErrorMessage,
        accessible: MediaQuery.accessibleNavigationOf(context),
        bottomOffset: AppSnackBarScope.readBottomOffset(context),
        action: SnackBarAction(
          label: context.l10n.commonRetry,
          onPressed: () =>
              unawaited(ref.read(playerControllerProvider.notifier).retry()),
        ),
      );
    });
    return child;
  }
}

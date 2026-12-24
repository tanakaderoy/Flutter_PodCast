import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/presentation/play_pause_button.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';

/// Floating mini-player above the navigation bar (DESIGN_SYSTEM 8.8).
/// Slides up and fades in when an episode is first loaded.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowPlayingProvider).value;
    return AnimatedSwitcher(
      duration: context.motion(Durations.medium2),
      switchInCurve: Easing.emphasizedDecelerate,
      switchOutCurve: Easing.emphasizedAccelerate,
      transitionBuilder: (child, animation) => SizeTransition(
        sizeFactor: animation,
        alignment: Alignment.topCenter,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(animation),
          child: FadeTransition(opacity: animation, child: child),
        ),
      ),
      child: now == null
          ? const SizedBox.shrink(key: ValueKey('empty'))
          : _MiniPlayerCard(key: const ValueKey('mini'), now: now),
    );
  }
}

class _MiniPlayerCard extends ConsumerWidget {
  const _MiniPlayerCard({super.key, required this.now});

  final NowPlaying now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final skip = ref.watch(appPreferencesProvider).skipForwardSeconds;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.sm, 0, Space.sm, Space.sm),
      child: Material(
        color: colors.surfaceContainerHighest,
        elevation: 1,
        borderRadius: BorderRadius.circular(Radii.lg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push(Routes.player),
          child: RepaintBoundary(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: Sizes.miniPlayer,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.sm),
                    child: Row(
                      children: [
                        ArtworkImage(url: now.artworkUrl, size: 48),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                now.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.titleSmall,
                              ),
                              if (now.subtitle.isNotEmpty)
                                Text(
                                  now.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.text.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const PlayPauseButton(size: 48),
                        IconButton(
                          tooltip: context.l10n.playerSkipForwardTooltip(skip),
                          icon: const Icon(Icons.forward_30_rounded),
                          onPressed: () => ref
                              .read(playerControllerProvider.notifier)
                              .seekBy(Duration(seconds: skip)),
                        ),
                      ],
                    ),
                  ),
                ),
                const _MiniProgress(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniProgress extends ConsumerWidget {
  const _MiniProgress();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = ref.watch(positionProvider).value ?? Duration.zero;
    final duration = ref.watch(playerSnapshotProvider).value?.duration;
    final value = (duration == null || duration == Duration.zero)
        ? 0.0
        : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
    return LinearProgressIndicator(
      value: value,
      minHeight: 2,
      backgroundColor: context.podColors.progressTrack,
    );
  }
}

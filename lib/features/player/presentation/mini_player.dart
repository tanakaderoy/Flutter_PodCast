import 'dart:async';

import 'package:flutter/physics.dart';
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
    return _DragToExpand(
      child: Padding(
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
                          Hero(
                            tag: playerArtworkHeroTag,
                            child: ArtworkImage(url: now.artworkUrl, size: 48),
                          ),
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
                            tooltip: context.l10n.playerSkipForwardTooltip(
                              skip,
                            ),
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
      ),
    );
  }
}

/// Shared element between the mini-player and Now Playing artwork.
const playerArtworkHeroTag = 'player-artwork';

/// Release past this fraction of the screen height opens Now Playing.
const _openThreshold = 0.35;

/// Upward fling speed (dp/s) that opens Now Playing regardless of distance.
const _openVelocity = 300.0;

/// Lets a vertical drag on the mini-player pull it up toward Now Playing
/// (DESIGN_SYSTEM 9.3). The card follows the finger; releasing far enough, or
/// with an upward fling, opens the player, otherwise it springs back.
class _DragToExpand extends StatefulWidget {
  const _DragToExpand({required this.child});

  final Widget child;

  @override
  State<_DragToExpand> createState() => _DragToExpandState();
}

class _DragToExpandState extends State<_DragToExpand>
    with SingleTickerProviderStateMixin {
  /// Vertical offset in dp (<= 0 while pulled up).
  late final AnimationController _offset = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  void _update(DragUpdateDetails d) {
    _offset.stop();
    _offset.value = (_offset.value + d.delta.dy).clamp(
      double.negativeInfinity,
      0,
    );
  }

  void _end(DragEndDetails d) {
    final height = MediaQuery.sizeOf(context).height;
    final velocity = d.velocity.pixelsPerSecond.dy;
    final open =
        -_offset.value / height > _openThreshold || velocity < -_openVelocity;
    if (open) {
      unawaited(AppHaptics.lightImpact());
      unawaited(context.push(Routes.player));
    }
    if (context.reduceMotion) {
      _offset.value = 0;
      return;
    }
    _offset.animateWith(
      SpringSimulation(Motion.springSpatial, _offset.value, 0, velocity / 1000),
    );
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragUpdate: _update,
      onVerticalDragEnd: _end,
      onVerticalDragCancel: () => _end(DragEndDetails()),
      child: AnimatedBuilder(
        animation: _offset,
        child: widget.child,
        builder: (context, child) {
          final progress = (-_offset.value / height).clamp(0.0, 1.0);
          return Transform.translate(
            offset: Offset(0, _offset.value),
            child: Transform.scale(scale: 1 + 0.08 * progress, child: child),
          );
        },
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

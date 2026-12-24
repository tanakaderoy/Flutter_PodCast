import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart';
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
import 'package:pod_cast_app/features/player/presentation/skip_icon.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';

/// Floating mini-player above the navigation bar (DESIGN_SYSTEM 8.8).
/// Slides up and fades in when an episode is first loaded.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowPlayingProvider).value;
    final l10n = context.l10n;
    final switcher = AnimatedSwitcher(
      duration: context.motion(Durations.medium2),
      switchInCurve: Easing.emphasizedDecelerate,
      switchOutCurve: Easing.emphasizedAccelerate,
      transitionBuilder: (child, animation) => AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, child) {
          if (animation.status == AnimationStatus.completed) {
            return child!;
          }
          if (context.reduceMotion) {
            return FadeTransition(opacity: animation, child: child);
          }
          return SizeTransition(
            sizeFactor: animation,
            alignment: Alignment.topCenter,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 1),
                end: Offset.zero,
              ).animate(animation),
              child: FadeTransition(opacity: animation, child: child),
            ),
          );
        },
      ),
      child: now == null
          ? const SizedBox.shrink(key: ValueKey('empty'))
          : _MiniPlayerCard(key: const ValueKey('mini'), now: now),
    );
    if (now == null) return switcher;
    return Semantics(
      container: true,
      button: true,
      label: l10n.playerMiniLabel(now.title),
      hint: l10n.playerMiniHint,
      customSemanticsActions: {
        CustomSemanticsAction(label: l10n.playerPlayPauseAction): () {
          unawaited(AppHaptics.lightImpact());
          unawaited(ref.read(playerControllerProvider.notifier).toggle());
        },
      },
      child: switcher,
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
    final showSkip = MediaQuery.sizeOf(context).width >= 360;
    final reduceMotion = context.reduceMotion;
    final l10n = context.l10n;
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
                          HeroMode(
                            enabled: !reduceMotion,
                            child: Hero(
                              tag: playerArtworkHeroTag,
                              child: ArtworkImage(
                                url: now.artworkUrl,
                                size: 48,
                              ),
                            ),
                          ),
                          const SizedBox(width: Space.md),
                          Expanded(
                            child: ExcludeSemantics(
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
                          ),
                          const PlayPauseButton(size: 48),
                          if (showSkip)
                            IconButton(
                              tooltip: l10n.playerSkipForwardTooltip(skip),
                              icon: skipIcon(forward: true, seconds: skip),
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

/// Maximum upward pull distance (dp) that opens Now Playing.
const _openDistanceMax = 120.0;

/// Upward distance (dp) tracked 1:1 before rubber-band resistance kicks in.
const _rubberBandStart = 180.0;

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
  double _rawPull = 0;
  bool _opening = false;
  bool _canceled = false;
  int? _activePointer;
  Timer? _resetTimer;

  double _applyResistance(double pull) {
    if (pull <= _rubberBandStart) return -pull;
    return -(_rubberBandStart + (pull - _rubberBandStart) * 0.3);
  }

  double _invertResistance(double offset) {
    final abs = math.max(0.0, -offset);
    if (abs <= _rubberBandStart) return abs;
    return _rubberBandStart + (abs - _rubberBandStart) / 0.3;
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    _offset.dispose();
    super.dispose();
  }

  void _start(DragStartDetails d) {
    _resetTimer?.cancel();
    _offset.stop();
    _rawPull = _invertResistance(_offset.value);
  }

  void _update(DragUpdateDetails d) {
    if (_canceled) return;
    _resetTimer?.cancel();
    _offset.stop();
    _rawPull = math.max(0, _rawPull - d.delta.dy);
    _offset.value = _applyResistance(_rawPull);
  }

  void _cancel() {
    _rawPull = 0;
    if (context.reduceMotion) {
      _offset.value = 0;
      return;
    }
    _offset.animateWith(
      SpringSimulation(Motion.springSpatial, _offset.value, 0, 0),
    );
  }

  void _end(DragEndDetails d) {
    final wasCanceled = _canceled;
    _canceled = false;
    _activePointer = null;
    if (wasCanceled) {
      _cancel();
      return;
    }
    final height = MediaQuery.sizeOf(context).height;
    final velocity = d.velocity.pixelsPerSecond.dy;
    final openDistance = math.min(_openDistanceMax, height * 0.18);
    final open =
        !_opening &&
        (-_offset.value >= openDistance || velocity < -_openVelocity);
    _rawPull = 0;
    if (open) {
      _opening = true;
      unawaited(AppHaptics.lightImpact());
      _resetTimer?.cancel();
      // Reset only after the player route covers the screen so the mini-player
      // does not jump downward during the hero flight.
      _resetTimer = Timer(context.motion(Durations.medium4), () {
        if (mounted) _offset.value = 0;
      });
      unawaited(
        context.push(Routes.player).whenComplete(() {
          _resetTimer?.cancel();
          if (mounted) {
            _opening = false;
            _offset.value = 0;
          }
        }),
      );
      return;
    }
    if (context.reduceMotion) {
      _offset.value = 0;
      return;
    }
    _offset.animateWith(
      SpringSimulation(
        Motion.springSpatial,
        _offset.value,
        0,
        velocity.clamp(-2000.0, 2000.0),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final reduceMotion = context.reduceMotion;
    // Track PointerCancelEvent for the active pointer directly because
    // Flutter's drag recognizer calls onVerticalDragEnd (not onCancel) when an
    // accepted drag is canceled.
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        if (_activePointer == null) {
          _activePointer = e.pointer;
          _canceled = false;
        }
      },
      onPointerUp: (e) {
        if (e.pointer == _activePointer) {
          _activePointer = null;
        }
      },
      onPointerCancel: (e) {
        if (e.pointer == _activePointer) {
          _canceled = true;
          _activePointer = null;
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        dragStartBehavior: DragStartBehavior.down,
        onVerticalDragStart: _start,
        onVerticalDragUpdate: _update,
        onVerticalDragEnd: _end,
        onVerticalDragCancel: _cancel,
        child: AnimatedBuilder(
          animation: _offset,
          child: widget.child,
          builder: (context, child) {
            final progress = (-_offset.value / height).clamp(0.0, 1.0);
            final scale = reduceMotion ? 1.0 : 1 + 0.08 * progress;
            return Transform.translate(
              offset: Offset(0, _offset.value),
              child: Transform.scale(scale: scale, child: child),
            );
          },
        ),
      ),
    );
  }
}

class _MiniProgress extends ConsumerWidget {
  const _MiniProgress();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position =
        ref.watch(positionProvider).value ??
        ref.watch(playerSnapshotProvider).value?.position ??
        Duration.zero;
    final duration =
        ref.watch(playerSnapshotProvider).value?.duration ??
        ref.watch(nowPlayingProvider).value?.episode.duration;
    final value = (duration == null || duration == Duration.zero)
        ? 0.0
        : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
    return ExcludeSemantics(
      child: LinearProgressIndicator(
        value: value,
        minHeight: 2,
        backgroundColor: context.podColors.progressTrack,
      ),
    );
  }
}

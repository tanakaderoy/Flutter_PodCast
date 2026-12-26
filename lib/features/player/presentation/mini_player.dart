import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/presentation/play_pause_button.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/player/presentation/skip_icon.dart';

/// Side of the mini-player's artwork thumbnail.
const miniPlayerArtworkSize = 48.0;

/// Height of the progress line under the mini-player row.
const miniPlayerProgressHeight = 2.0;

/// Height of the mini-player row: 64dp, or taller when large text needs it
/// (two title lines plus the show name).
double miniPlayerRowHeight(BuildContext context) {
  final s = MediaQuery.textScalerOf(context);
  final text = s.scale(14) * (20 / 14) * 2 + s.scale(12) * (16 / 12);
  return math.max(Sizes.miniPlayer, text + Space.sm);
}

/// Collapsed content of the player panel (DESIGN_SYSTEM 8.8): artwork slot,
/// title, play/pause, skip and a progress line. Tap or drag up expands the
/// panel into Now Playing (9.3). The artwork itself is drawn by the panel so
/// it can grow into the Now Playing artwork.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key, required this.now, this.showSkipBack = false});

  final NowPlaying now;

  /// The control deck of a propped-up device has both skip buttons.
  final bool showSkipBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.colors;
    final playback = ref.watch(playbackSettingsProvider);
    final skip = playback.skipForwardSeconds;
    final skipBack = playback.skipBackSeconds;
    final showSkip = MediaQuery.sizeOf(context).width >= 360;
    final panel = PlayerPanelScope.maybeOf(context);
    final failed = ref.watch(playbackFailedProvider);
    return Semantics(
      container: true,
      button: true,
      expanded: false,
      label: l10n.playerMiniLabel(now.title),
      value: failed ? l10n.playbackErrorShort : null,
      hint: l10n.playerMiniHint,
      customSemanticsActions: {
        CustomSemanticsAction(label: l10n.playerPlayPauseAction): () {
          unawaited(AppHaptics.lightImpact());
          unawaited(ref.read(playerControllerProvider.notifier).toggle());
        },
      },
      child: _DragToExpand(
        panel: panel?.handle,
        child: InkWell(
          onTap: panel?.handle.expand,
          child: Column(
            children: [
              SizedBox(
                height: miniPlayerRowHeight(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.sm),
                  child: Row(
                    children: [
                      // The panel paints the artwork over this slot.
                      const SizedBox.square(dimension: miniPlayerArtworkSize),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: ExcludeSemantics(
                          child: OverflowBox(
                            maxHeight: double.infinity,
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
                                if (failed)
                                  Text(
                                    l10n.playbackErrorShort,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.text.bodySmall?.copyWith(
                                      color: colors.error,
                                    ),
                                  )
                                else if (now.subtitle.isNotEmpty)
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
                      ),
                      if (showSkip && showSkipBack)
                        IconButton(
                          tooltip: l10n.playerSkipBackTooltip(skipBack),
                          icon: skipIcon(forward: false, seconds: skipBack),
                          onPressed: () => ref
                              .read(playerControllerProvider.notifier)
                              .seekBy(Duration(seconds: -skipBack)),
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
    );
  }
}

/// Forwards vertical drags on the mini-player to the panel, which grows with
/// the finger (DESIGN_SYSTEM 9.3).
class _DragToExpand extends StatefulWidget {
  const _DragToExpand({required this.panel, required this.child});

  final PlayerPanelHandle? panel;
  final Widget child;

  @override
  State<_DragToExpand> createState() => _DragToExpandState();
}

class _DragToExpandState extends State<_DragToExpand> {
  bool _dragging = false;
  bool _canceled = false;
  int? _activePointer;

  void _update(DragUpdateDetails d) {
    if (_canceled) return;
    _dragging = true;
    widget.panel?.dragBy(d.delta.dy);
  }

  void _cancel() {
    if (!_dragging) return;
    _dragging = false;
    widget.panel?.dragCancel();
  }

  void _end(DragEndDetails d) {
    final wasCanceled = _canceled;
    _canceled = false;
    _activePointer = null;
    if (!_dragging) return;
    if (wasCanceled) {
      _cancel();
      return;
    }
    _dragging = false;
    widget.panel?.dragEnd(d.velocity.pixelsPerSecond.dy);
  }

  @override
  Widget build(BuildContext context) {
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
        if (e.pointer == _activePointer) _activePointer = null;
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
        onVerticalDragUpdate: _update,
        onVerticalDragEnd: _end,
        onVerticalDragCancel: _cancel,
        child: widget.child,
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
        minHeight: miniPlayerProgressHeight,
        backgroundColor: context.podColors.progressTrack,
      ),
    );
  }
}

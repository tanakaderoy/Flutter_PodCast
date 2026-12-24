import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/theme/typography.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:pod_cast_app/features/player/presentation/mini_player.dart';
import 'package:pod_cast_app/features/player/presentation/play_pause_button.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/presentation/share_button.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';

/// Full-screen player (#5 delivers the expanding panel; this is the
/// foundation version).
class NowPlayingScreen extends ConsumerWidget {
  const NowPlayingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowPlayingProvider).value;
    final prefs = ref.watch(appPreferencesProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: context.l10n.playerCloseTooltip,
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: [
          if (now != null)
            ShareButton(
              episode: now.episode,
              podcast: now.podcast,
              alwaysAtCurrentTime: true,
            ),
        ],
      ),
      body: now == null
          ? EmptyState(
              icon: Icons.headphones_rounded,
              title: context.l10n.playerNothingPlayingTitle,
              message: context.l10n.playerNothingPlayingMessage,
            )
          : SafeArea(
              child: LayoutBuilder(
                builder: (context, c) {
                  final art = (c.maxWidth - Space.xxl * 2).clamp(
                    120.0,
                    c.maxHeight * 0.45,
                  );
                  return _DragDownToDismiss(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(Space.xl),
                      child: Column(
                        children: [
                          Hero(
                            tag: playerArtworkHeroTag,
                            child: RepaintBoundary(
                              child: ArtworkImage(
                                url: now.artworkUrl,
                                size: art,
                                radius: Radii.xl,
                                semanticLabel: context.l10n
                                    .artworkSemanticLabel(now.subtitle),
                              ),
                            ),
                          ),
                          const SizedBox(height: Space.xl),
                          Text(
                            now.title,
                            textAlign: TextAlign.center,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.titleLarge,
                          ),
                          const SizedBox(height: Space.xs),
                          Text(
                            now.subtitle,
                            textAlign: TextAlign.center,
                            style: context.text.bodyMedium?.copyWith(
                              color: context.colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: Space.xl),
                          const _Scrubber(),
                          const SizedBox(height: Space.lg),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                tooltip: context.l10n.playerSkipBackTooltip(
                                  prefs.skipBackSeconds,
                                ),
                                iconSize: 32,
                                icon: const Icon(Icons.replay_10_rounded),
                                onPressed: () {
                                  unawaited(AppHaptics.selectionClick());
                                  unawaited(
                                    controller.seekBy(
                                      Duration(seconds: -prefs.skipBackSeconds),
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(width: Space.xl),
                              const PlayPauseButton(
                                size: Sizes.playButtonLarge,
                                large: true,
                              ),
                              const SizedBox(width: Space.xl),
                              IconButton(
                                tooltip: context.l10n.playerSkipForwardTooltip(
                                  prefs.skipForwardSeconds,
                                ),
                                iconSize: 32,
                                icon: const Icon(Icons.forward_30_rounded),
                                onPressed: () {
                                  unawaited(AppHaptics.selectionClick());
                                  unawaited(
                                    controller.seekBy(
                                      Duration(
                                        seconds: prefs.skipForwardSeconds,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}

/// Position slider; only this subtree rebuilds on position ticks.
class _Scrubber extends ConsumerStatefulWidget {
  const _Scrubber();

  @override
  ConsumerState<_Scrubber> createState() => _ScrubberState();
}

class _ScrubberState extends ConsumerState<_Scrubber> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final position = ref.watch(positionProvider).value ?? Duration.zero;
    final duration =
        ref.watch(playerSnapshotProvider).value?.duration ??
        ref.watch(nowPlayingProvider).value?.episode.duration;
    final totalMs = (duration?.inMilliseconds ?? 0).toDouble();
    final value = _dragValue ?? position.inMilliseconds.toDouble();
    final shown = Duration(milliseconds: value.round());
    final labelStyle = context.text.labelMedium?.copyWith(
      fontFeatures: tabular,
      color: context.colors.onSurfaceVariant,
    );
    return RepaintBoundary(
      child: Column(
        children: [
          Slider(
            value: totalMs <= 0 ? 0 : value.clamp(0, totalMs),
            max: totalMs <= 0 ? 1 : totalMs,
            onChangeStart: totalMs <= 0
                ? null
                : (v) {
                    unawaited(AppHaptics.selectionClick());
                    setState(() => _dragValue = v);
                  },
            onChanged: totalMs <= 0
                ? null
                : (v) => setState(() => _dragValue = v),
            onChangeEnd: totalMs <= 0
                ? null
                : (v) {
                    setState(() => _dragValue = null);
                    unawaited(
                      ref
                          .read(playerControllerProvider.notifier)
                          .seekTo(Duration(milliseconds: v.round())),
                    );
                  },
            semanticFormatterCallback: (v) =>
                context.l10n.playerPositionSemantics(
                  formatMinutes(
                    context.l10n,
                    Duration(milliseconds: v.round()),
                  ),
                  duration == null
                      ? context.l10n.playerDurationUnknown
                      : formatMinutes(context.l10n, duration),
                ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(formatClock(shown), style: labelStyle),
                Text(
                  duration == null ? '--:--' : formatClock(shown - duration),
                  style: labelStyle,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Pulling down while the content is at the top dismisses Now Playing back to
/// the mini-player (DESIGN_SYSTEM 9.3 collapse by drag).
class _DragDownToDismiss extends StatefulWidget {
  const _DragDownToDismiss({required this.child});

  final Widget child;

  @override
  State<_DragDownToDismiss> createState() => _DragDownToDismissState();
}

class _DragDownToDismissState extends State<_DragDownToDismiss> {
  static const _threshold = 96.0;
  double _pulled = 0;

  bool _onScroll(ScrollNotification n) {
    if (n is OverscrollNotification && n.overscroll < 0) {
      _pulled -= n.overscroll;
      if (_pulled > _threshold) {
        _pulled = 0;
        unawaited(Navigator.of(context).maybePop());
      }
    } else if (n is ScrollEndNotification) {
      _pulled = 0;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: widget.child,
      );
}

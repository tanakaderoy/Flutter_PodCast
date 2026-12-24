import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/theme/typography.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/presentation/mini_player.dart';
import 'package:pod_cast_app/features/player/presentation/play_pause_button.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/player/presentation/skip_icon.dart';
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
                  final compactLandscape =
                      c.maxHeight < 480 ||
                      (c.maxWidth > c.maxHeight && c.maxHeight < 520);
                  return _DragDownToDismiss(
                    child: compactLandscape
                        ? _LandscapeBody(
                            constraints: c,
                            now: now,
                            prefs: prefs,
                            controller: controller,
                          )
                        : _PortraitBody(
                            constraints: c,
                            now: now,
                            prefs: prefs,
                            controller: controller,
                          ),
                  );
                },
              ),
            ),
    );
  }
}

class _PortraitBody extends StatelessWidget {
  const _PortraitBody({
    required this.constraints,
    required this.now,
    required this.prefs,
    required this.controller,
  });

  final BoxConstraints constraints;
  final NowPlaying now;
  final AppPreferences prefs;
  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final upper = math.max(0.0, constraints.maxHeight * 0.45);
    final lower = math.min(120.0, upper);
    final art = (constraints.maxWidth - Space.xxl * 2).clamp(lower, upper);
    final artworkLabel = now.subtitle.trim().isEmpty
        ? null
        : context.l10n.artworkSemanticLabel(now.subtitle);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(Space.xl),
      child: Column(
        children: [
          HeroMode(
            enabled: !context.reduceMotion,
            child: Hero(
              tag: playerArtworkHeroTag,
              child: RepaintBoundary(
                child: ArtworkImage(
                  url: now.artworkUrl,
                  size: art,
                  radius: Radii.xl,
                  semanticLabel: artworkLabel,
                ),
              ),
            ),
          ),
          const SizedBox(height: Space.xl),
          Semantics(
            header: true,
            child: Text(
              now.title,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: context.text.titleLarge,
            ),
          ),
          if (now.subtitle.isNotEmpty) ...[
            const SizedBox(height: Space.xs),
            Text(
              now.subtitle,
              textAlign: TextAlign.center,
              style: context.text.bodyMedium?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: Space.xl),
          const _Scrubber(),
          const SizedBox(height: Space.lg),
          _TransportRow(
            prefs: prefs,
            controller: controller,
            playSize: Sizes.playButtonLarge,
            gap: Space.xl,
          ),
        ],
      ),
    );
  }
}

class _LandscapeBody extends StatelessWidget {
  const _LandscapeBody({
    required this.constraints,
    required this.now,
    required this.prefs,
    required this.controller,
  });

  final BoxConstraints constraints;
  final NowPlaying now;
  final AppPreferences prefs;
  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final veryShort = constraints.maxHeight < 260;
    final padding = veryShort ? Space.md : Space.lg;
    final maxArt = math.min(
      constraints.maxWidth * (veryShort ? 0.32 : 0.36),
      constraints.maxHeight - padding * 2,
    );
    final art = math.max(0.0, math.min(280.0, maxArt));
    final artworkLabel = now.subtitle.trim().isEmpty
        ? null
        : context.l10n.artworkSemanticLabel(now.subtitle);
    final playSize = veryShort ? 64.0 : Sizes.playButtonLarge;
    return Padding(
      padding: EdgeInsets.all(padding),
      child: Row(
        children: [
          HeroMode(
            enabled: !context.reduceMotion,
            child: Hero(
              tag: playerArtworkHeroTag,
              child: RepaintBoundary(
                child: ArtworkImage(
                  url: now.artworkUrl,
                  size: art,
                  radius: Radii.xl,
                  semanticLabel: artworkLabel,
                ),
              ),
            ),
          ),
          SizedBox(width: veryShort ? Space.md : Space.xl),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      now.title,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleLarge,
                    ),
                  ),
                  if (now.subtitle.isNotEmpty) ...[
                    const SizedBox(height: Space.xs),
                    Text(
                      now.subtitle,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyMedium?.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  SizedBox(height: veryShort ? Space.xs : Space.md),
                  const _Scrubber(),
                  SizedBox(height: veryShort ? Space.xs : Space.sm),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _TransportRow(
                      prefs: prefs,
                      controller: controller,
                      playSize: playSize,
                      gap: veryShort ? Space.md : Space.xl,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TransportRow extends StatelessWidget {
  const _TransportRow({
    required this.prefs,
    required this.controller,
    required this.playSize,
    required this.gap,
  });

  final AppPreferences prefs;
  final PlayerController controller;
  final double playSize;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: context.l10n.playerSkipBackTooltip(prefs.skipBackSeconds),
          iconSize: 32,
          icon: skipIcon(
            forward: false,
            seconds: prefs.skipBackSeconds,
            size: 32,
          ),
          onPressed: () {
            unawaited(AppHaptics.selectionClick());
            unawaited(
              controller.seekBy(Duration(seconds: -prefs.skipBackSeconds)),
            );
          },
        ),
        SizedBox(width: gap),
        PlayPauseButton(size: playSize, large: true),
        SizedBox(width: gap),
        IconButton(
          tooltip: context.l10n.playerSkipForwardTooltip(
            prefs.skipForwardSeconds,
          ),
          iconSize: 32,
          icon: skipIcon(
            forward: true,
            seconds: prefs.skipForwardSeconds,
            size: 32,
          ),
          onPressed: () {
            unawaited(AppHaptics.selectionClick());
            unawaited(
              controller.seekBy(Duration(seconds: prefs.skipForwardSeconds)),
            );
          },
        ),
      ],
    );
  }
}

/// Signals pointer activity on the scrubber so [_DragDownToDismiss] never
/// captures drags that begin on the seek slider.
class _ScrubbingNotification extends Notification {
  const _ScrubbingNotification(this.active);

  final bool active;
}

/// Position slider; only this subtree rebuilds on position ticks.
class _Scrubber extends ConsumerStatefulWidget {
  const _Scrubber();

  @override
  ConsumerState<_Scrubber> createState() => _ScrubberState();
}

class _ScrubberState extends ConsumerState<_Scrubber> {
  static const _step = Duration(seconds: 30);

  double? _dragValue;

  Duration _clampDuration(Duration value, Duration max) {
    if (value < Duration.zero) return Duration.zero;
    if (value > max) return max;
    return value;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final position =
        ref.watch(positionProvider).value ??
        ref.watch(playerSnapshotProvider).value?.position ??
        Duration.zero;
    final duration =
        ref.watch(playerSnapshotProvider).value?.duration ??
        ref.watch(nowPlayingProvider).value?.episode.duration;
    final totalMs = (duration?.inMilliseconds ?? 0).toDouble();
    final raw = _dragValue ?? position.inMilliseconds.toDouble();
    final clampedMs = totalMs <= 0
        ? math.max(0.0, raw)
        : raw.clamp(0.0, totalMs);
    final shown = Duration(milliseconds: clampedMs.round());
    final remaining = duration == null
        ? null
        : (duration - shown).isNegative
        ? Duration.zero
        : duration - shown;
    final enabled = totalMs > 0 && duration != null;
    final labelStyle = context.text.labelMedium?.copyWith(
      fontFeatures: tabular,
      color: context.colors.onSurfaceVariant,
    );
    final spokenShown = formatSpokenDuration(l10n, shown);
    final spokenTotal = duration == null
        ? l10n.playerDurationUnknown
        : formatSpokenDuration(l10n, duration);
    final spokenRemaining = remaining == null
        ? null
        : formatSpokenDuration(l10n, remaining);

    return RepaintBoundary(
      child: Column(
        children: [
          Listener(
            onPointerDown: (_) =>
                const _ScrubbingNotification(true).dispatch(context),
            onPointerUp: (_) =>
                const _ScrubbingNotification(false).dispatch(context),
            onPointerCancel: (_) =>
                const _ScrubbingNotification(false).dispatch(context),
            child: Semantics(
              slider: true,
              enabled: enabled,
              label: l10n.playerScrubberLabel,
              value: l10n.playerPositionSemantics(spokenShown, spokenTotal),
              increasedValue: enabled
                  ? formatSpokenDuration(
                      l10n,
                      _clampDuration(shown + _step, duration),
                    )
                  : null,
              decreasedValue: enabled
                  ? formatSpokenDuration(
                      l10n,
                      _clampDuration(shown - _step, duration),
                    )
                  : null,
              onIncrease: enabled
                  ? () => unawaited(
                      ref
                          .read(playerControllerProvider.notifier)
                          .seekTo(_clampDuration(shown + _step, duration)),
                    )
                  : null,
              onDecrease: enabled
                  ? () => unawaited(
                      ref
                          .read(playerControllerProvider.notifier)
                          .seekTo(_clampDuration(shown - _step, duration)),
                    )
                  : null,
              child: ExcludeSemantics(
                child: Slider(
                  value: totalMs <= 0 ? 0 : clampedMs,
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
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Semantics(
                      label: l10n.playerClockElapsed(spokenShown),
                      child: ExcludeSemantics(
                        child: Text(
                          formatClock(shown),
                          maxLines: 1,
                          style: labelStyle,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: Space.sm),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Semantics(
                      label: spokenRemaining == null
                          ? l10n.playerClockRemainingUnknown
                          : l10n.playerClockRemaining(spokenRemaining),
                      child: ExcludeSemantics(
                        child: Text(
                          remaining == null
                              ? '--:--'
                              : remaining == Duration.zero
                              ? '0:00'
                              : formatClock(-remaining),
                          maxLines: 1,
                          style: labelStyle,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum _DragLock { undecided, pullDown, ignored }

/// Pulling down while the content is at the top dismisses Now Playing back to
/// the mini-player (DESIGN_SYSTEM 9.3 collapse by drag). Uses raw pointer
/// tracking so it works on Android even when `maxScrollExtent == 0` and
/// `ClampingScrollPhysics` emits no overscroll notifications.
class _DragDownToDismiss extends StatefulWidget {
  const _DragDownToDismiss({required this.child});

  final Widget child;

  @override
  State<_DragDownToDismiss> createState() => _DragDownToDismissState();
}

class _DragDownToDismissState extends State<_DragDownToDismiss>
    with SingleTickerProviderStateMixin {
  static const _threshold = 96.0;
  static const _dismissVelocity = 300.0;

  late final AnimationController _offset = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  bool _atTop = true;
  bool _scrubbing = false;
  bool _dismissing = false;
  int? _pointerId;
  Offset? _startPos;
  _DragLock _lock = _DragLock.undecided;
  VelocityTracker? _tracker;

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    _atTop = n.metrics.pixels <= 0.5;
    return false;
  }

  bool _onScrubbing(_ScrubbingNotification n) {
    _scrubbing = n.active;
    if (n.active) _lock = _DragLock.ignored;
    return true;
  }

  void _onPointerDown(PointerDownEvent e) {
    if (_pointerId != null || _dismissing) return;
    _pointerId = e.pointer;
    _startPos = e.position;
    _lock = (_atTop && !_scrubbing) ? _DragLock.undecided : _DragLock.ignored;
    _tracker = VelocityTracker.withKind(e.kind)
      ..addPosition(e.timeStamp, e.position);
    _offset.stop();
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (e.pointer != _pointerId || _dismissing) return;
    _tracker?.addPosition(e.timeStamp, e.position);
    if (_lock == _DragLock.ignored || _scrubbing) return;
    if (_lock == _DragLock.undecided) {
      final start = _startPos;
      if (start == null) return;
      final total = e.position - start;
      if (total.distance < kTouchSlop) return;
      if (total.dx.abs() >= total.dy.abs() || total.dy <= 0 || !_atTop) {
        _lock = _DragLock.ignored;
        return;
      }
      _lock = _DragLock.pullDown;
    }
    _offset.value = math.max(0.0, _offset.value + e.delta.dy);
  }

  void _resetOrSpring(double velocity) {
    if (_offset.value == 0) return;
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

  void _onPointerUp(PointerUpEvent e) {
    if (e.pointer != _pointerId) return;
    _tracker?.addPosition(e.timeStamp, e.position);
    final velocity = _tracker?.getVelocityEstimate()?.pixelsPerSecond.dy ?? 0.0;
    final wasPull = _lock == _DragLock.pullDown;
    _pointerId = null;
    _startPos = null;
    _tracker = null;
    _lock = _DragLock.undecided;

    if (wasPull &&
        !_dismissing &&
        (_offset.value > _threshold || velocity > _dismissVelocity)) {
      _dismissing = true;
      unawaited(Navigator.of(context).maybePop());
      return;
    }
    _resetOrSpring(velocity);
  }

  void _onPointerCancel(PointerCancelEvent e) {
    if (e.pointer != _pointerId) return;
    _pointerId = null;
    _startPos = null;
    _tracker = null;
    _lock = _DragLock.undecided;
    _resetOrSpring(0);
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = context.reduceMotion;
    return NotificationListener<_ScrubbingNotification>(
      onNotification: _onScrubbing,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: AnimatedBuilder(
            animation: _offset,
            child: widget.child,
            builder: (context, child) {
              if (reduceMotion) return child!;
              return Transform.translate(
                offset: Offset(0, _offset.value),
                child: child,
              );
            },
          ),
        ),
      ),
    );
  }
}

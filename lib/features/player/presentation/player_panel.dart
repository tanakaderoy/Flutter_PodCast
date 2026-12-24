import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/presentation/mini_player.dart';
import 'package:pod_cast_app/features/player/presentation/now_playing_screen.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';

/// Key of the player panel surface (tests measure its geometry).
const playerPanelKey = ValueKey('player-panel');

/// An open request made while nothing is loaded yet is honored if an episode
/// loads within this window (e.g. the last episode restoring on launch).
const _pendingRequestWindow = Duration(seconds: 5);

/// Release speed (dp/s) that decides the outcome regardless of position.
const _flingVelocity = 300.0;

/// Hosts the shell (destinations, navigation bar or rail) and the player
/// panel on top of it: one widget, not a route, that grows from the 64dp
/// mini-player into full-screen Now Playing (DESIGN_SYSTEM 9.3).
///
/// Expansion `t` runs from 0 (mini) to 1 (full). Panel height, side insets,
/// corner radius, artwork rect, content opacity and the navigation bar's
/// offset are all derived from `t`, so drags, taps, back and external
/// requests ([playerPanelProvider]) share one source of truth.
///
/// With a rail (width >= 600) the panel docks in and expands over the content
/// pane, so the rail stays usable.
class PlayerPanelHost extends ConsumerStatefulWidget {
  const PlayerPanelHost({
    super.key,
    required this.content,
    this.rail,
    this.navigationBar,
  });

  /// The destinations' navigator.
  final Widget content;

  /// Navigation rail for wide layouts.
  final Widget? rail;

  /// Bottom navigation bar for compact layouts.
  final Widget? navigationBar;

  @override
  ConsumerState<PlayerPanelHost> createState() => _PlayerPanelHostState();
}

class _PlayerPanelHostState extends ConsumerState<PlayerPanelHost>
    with TickerProviderStateMixin
    implements PlayerPanelHandle {
  late final AnimationController _t = AnimationController(vsync: this);
  late final AnimationController _appear = AnimationController(
    vsync: this,
    duration: Durations.medium2,
  );
  late final CurvedAnimation _appearCurve = CurvedAnimation(
    parent: _appear,
    curve: Easing.emphasizedDecelerate,
    reverseCurve: Easing.emphasizedAccelerate,
  );
  final _scroll = ScrollController(keepScrollOffset: false);

  /// The loaded episode, kept while the mini-player animates away.
  NowPlaying? _now;
  DateTime? _pendingExpandAt;
  double _navHeight = 0;
  double _railWidth = 0;

  /// Distance (dp) the panel top travels between collapsed and expanded.
  double _travel = 1;
  bool _dragging = false;

  /// Where the panel is headed (or rests): expanded or collapsed.
  bool _target = false;

  /// `t > 0` (or a drag is active): Now Playing is built.
  bool _open = false;

  /// `t == 1` and at rest: the shell underneath is covered.
  bool _expanded = false;

  /// False while `initState` replays the current providers.
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      nowPlayingProvider,
      (_, next) => _onNowPlaying(next.value),
      fireImmediately: true,
    );
    ref.listenManual(
      playerPanelProvider,
      (_, next) => _onRequest(next),
      fireImmediately: true,
    );
    _initialized = true;
    _t.addListener(_sync);
  }

  @override
  void dispose() {
    _t.dispose();
    _appearCurve.dispose();
    _appear.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _reduceMotion => context.reduceMotion;

  bool _takePending() {
    final at = _pendingExpandAt;
    _pendingExpandAt = null;
    return at != null && DateTime.now().difference(at) < _pendingRequestWindow;
  }

  void _onNowPlaying(NowPlaying? now) {
    if (now != null) {
      final appearing =
          _now == null ||
          _appear.status == AnimationStatus.reverse ||
          _appear.isDismissed;
      final openNow = _takePending();
      if (!_initialized) {
        _now = now;
        _appear.value = 1;
        if (openNow) _setExpandedImmediately();
        return;
      }
      setState(() => _now = now);
      if (appearing) {
        if (openNow) {
          _appear.value = 1;
        } else {
          _appear.duration = context.motion(Durations.medium2);
          unawaited(_appear.forward());
        }
      }
      if (openNow) _animateTo(true);
      return;
    }
    if (!_initialized || _now == null) return;
    // Playback stopped: drop straight to the mini-player, then let it leave.
    _dragging = false;
    _target = false;
    _t.stop();
    _t.value = 0;
    _appear.duration = context.motion(Durations.short3);
    _appear.reverse().whenCompleteOrCancel(() {
      if (mounted && ref.read(nowPlayingProvider).value == null) {
        setState(() => _now = null);
      }
    });
  }

  void _onRequest(PlayerPanelRequest request) {
    if (request.serial == 0) return;
    if (!request.expanded) {
      _pendingExpandAt = null;
      if (_initialized) collapse();
      return;
    }
    if (_now == null || _appear.status == AnimationStatus.reverse) {
      _pendingExpandAt = request.at;
      return;
    }
    if (!_initialized) {
      if (DateTime.now().difference(request.at) < _pendingRequestWindow) {
        _setExpandedImmediately();
      }
      return;
    }
    expand();
  }

  /// Before the first frame: start expanded without animating.
  void _setExpandedImmediately() {
    _target = true;
    _open = true;
    _expanded = true;
    _t.value = 1;
  }

  void _sync() {
    final open = _t.value > 0 || _dragging;
    final expanded = _t.value >= 1 && !_t.isAnimating && !_dragging;
    if (open == _open && expanded == _expanded) return;
    setState(() {
      _open = open;
      _expanded = expanded;
    });
  }

  void _settle() {
    if (!mounted) return;
    if (!_t.isAnimating && !_dragging) {
      final rest = _target ? 1.0 : 0.0;
      // Springs stop within tolerance of the target; snap the last bit.
      if ((_t.value - rest).abs() < 0.02) _t.value = rest;
    }
    _sync();
  }

  void _animateTo(bool expanded, {double velocity = 0}) {
    _target = expanded;
    final to = expanded ? 1.0 : 0.0;
    if (_t.value == to) {
      _t.stop();
      _sync();
      return;
    }
    // Reduced motion: no spring, a short linear settle (DESIGN_SYSTEM 9.8).
    final run = _reduceMotion
        ? _t.animateTo(to, duration: Durations.short3, curve: Curves.linear)
        : _t.animateWith(
            SpringSimulation(
              Motion.springSpatial,
              _t.value,
              to,
              velocity.clamp(-20.0, 20.0),
            ),
          );
    run.whenCompleteOrCancel(_settle);
    _sync();
  }

  @override
  void expand() {
    if (_now == null) {
      _pendingExpandAt = DateTime.now();
      return;
    }
    _animateTo(true);
  }

  @override
  void collapse() {
    _pendingExpandAt = null;
    _animateTo(false);
  }

  @override
  void dragBy(double dy) {
    if (_now == null) return;
    if (!_dragging) {
      _dragging = true;
      _t.stop();
    }
    _t.value = (_t.value - dy / _travel).clamp(0.0, 1.0);
    _sync();
  }

  @override
  void dragEnd(double velocity) {
    if (!_dragging) return;
    _dragging = false;
    final expand = velocity.abs() >= _flingVelocity
        ? velocity < 0
        : _t.value > 0.5;
    if (expand && _t.value < 1) unawaited(AppHaptics.lightImpact());
    _animateTo(expand, velocity: -velocity / _travel);
  }

  @override
  void dragCancel() {
    if (!_dragging) return;
    _dragging = false;
    _animateTo(_target);
  }

  Future<bool> _onBack() async {
    if (!_open && !_target) return false;
    if (ModalRoute.of(context)?.isCurrent == false) return false;
    collapse();
    return true;
  }

  void _setNavHeight(Size size) {
    if (mounted && size.height != _navHeight) {
      setState(() => _navHeight = size.height);
    }
  }

  void _setRailWidth(Size size) {
    if (mounted && size.width != _railWidth) {
      setState(() => _railWidth = size.width);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = context.reduceMotion;
    final now = _now;
    final bar = widget.navigationBar;
    final rail = widget.rail;
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;
    final dock = bar != null ? _navHeight : safeBottom;
    final collapsedHeight =
        miniPlayerRowHeight(context) + miniPlayerProgressHeight;
    // Space the content leaves free for the docked mini-player.
    final slot = collapsedHeight + Space.sm + (bar != null ? 0 : safeBottom);
    final covered = _expanded;

    final scaffold = Scaffold(
      body: Row(
        children: [
          if (rail != null) _SizeReporter(onSize: _setRailWidth, child: rail),
          Expanded(
            key: const ValueKey('content'),
            child: Column(
              children: [
                Expanded(
                  child: _Covered(
                    covered: covered,
                    offstage: true,
                    child: AppSnackBarScope(
                      bottomOffset: now == null ? 0 : slot,
                      child: widget.content,
                    ),
                  ),
                ),
                AnimatedBuilder(
                  animation: _appearCurve,
                  builder: (context, _) {
                    final shown = now == null
                        ? 0.0
                        : reduceMotion
                        ? (_appear.value > 0 ? 1.0 : 0.0)
                        : _appearCurve.value;
                    return SizedBox(height: slot * shown);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: bar == null
          ? null
          : _SizeReporter(
              onSize: _setNavHeight,
              child: _Covered(
                covered: covered,
                child: AnimatedBuilder(
                  animation: _t,
                  child: bar,
                  // Slides down and fades as the panel expands.
                  builder: (context, child) => Transform.translate(
                    offset: Offset(0, _t.value * _navHeight),
                    child: Opacity(
                      opacity: (1 - _t.value).clamp(0.0, 1.0),
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
    );

    final layer = now == null
        ? const SizedBox.shrink()
        : LayoutBuilder(
            builder: (context, c) =>
                _buildPanel(context, c.biggest, now, dock, collapsedHeight),
          );

    return PlayerPanelScope(
      handle: this,
      expanded: _expanded,
      child: PopScope(
        canPop: !(_open || _target),
        child: BackButtonListener(
          onBackButtonPressed: _onBack,
          child: Stack(
            children: [
              Positioned.fill(child: scaffold),
              PositionedDirectional(
                start: bar != null ? 0 : _railWidth,
                top: 0,
                end: 0,
                bottom: 0,
                child: layer,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPanel(
    BuildContext context,
    Size size,
    NowPlaying now,
    double dock,
    double collapsedHeight,
  ) {
    final reduceMotion = context.reduceMotion;
    final direction = Directionality.of(context);
    final padding = MediaQuery.paddingOf(context);
    final colors = context.colors;
    final rowHeight = collapsedHeight - miniPlayerProgressHeight;
    final collapsed = Rect.fromLTWH(
      Space.sm,
      size.height - dock - Space.sm - collapsedHeight,
      math.max(0.0, size.width - Space.sm * 2),
      collapsedHeight,
    );
    _travel = math.max(1.0, collapsed.top);
    final full = Offset.zero & size;
    // Built once per layout so animation ticks do not rebuild them.
    final mini = MiniPlayer(now: now);
    final nowPlaying = _open
        ? NowPlayingScreen(scrollController: _scroll)
        : null;

    return AnimatedBuilder(
      animation: Listenable.merge([_t, _appear]),
      builder: (context, _) {
        final t = _t.value;
        final rect = Rect.lerp(collapsed, full, t)!;
        final radius = lerpDouble(Radii.lg, 0, t)!;
        final appear = _appearCurve.value;
        final slide = reduceMotion
            ? 0.0
            : (1 - appear) * (collapsedHeight + Space.sm);
        final miniOpacity = (1 - t / 0.25).clamp(0.0, 1.0);
        final content = ((t - 0.35) / 0.65).clamp(0.0, 1.0);

        // Shared artwork: one widget flying from the mini thumbnail to the
        // Now Playing artwork, on the emphasized curve.
        final e = Curves.easeInOutCubicEmphasized.transform(t);
        final miniArt = Rect.fromLTWH(
          direction == TextDirection.ltr
              ? Space.sm
              : rect.width - Space.sm - miniPlayerArtworkSize,
          (rowHeight - miniPlayerArtworkSize) / 2,
          miniPlayerArtworkSize,
          miniPlayerArtworkSize,
        );
        final fullArt = nowPlayingArtworkRect(
          size,
          padding,
          direction,
          scrollOffset: _scroll.hasClients ? _scroll.offset : 0,
        ).shift(Offset(-rect.left, 0));
        final art = Rect.lerp(miniArt, fullArt, e)!;
        final artRadius = lerpDouble(Radii.sm, Radii.xl, e)!;
        final artBase = math.max(fullArt.width, miniPlayerArtworkSize);
        final artScale = art.width / artBase;

        final surface = ColoredBox(
          color: Color.lerp(colors.surfaceContainerHighest, colors.surface, t)!,
          child: Material(
            type: MaterialType.transparency,
            child: Stack(
              children: [
                if (nowPlaying != null)
                  Positioned(
                    key: const ValueKey('now-playing'),
                    left: -rect.left,
                    top: 0,
                    width: size.width,
                    height: size.height,
                    child: IgnorePointer(
                      ignoring: !_expanded,
                      child: ExcludeSemantics(
                        excluding: !_expanded,
                        child: Opacity(
                          opacity: content,
                          child: Transform.translate(
                            offset: Offset(0, 24 * (1 - content)),
                            child: nowPlaying,
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  key: const ValueKey('mini'),
                  left: 0,
                  top: 0,
                  right: 0,
                  height: collapsedHeight,
                  child: Offstage(
                    offstage: _expanded,
                    child: IgnorePointer(
                      ignoring: t > 0.25,
                      child: ExcludeSemantics(
                        excluding: t > 0,
                        child: Opacity(opacity: miniOpacity, child: mini),
                      ),
                    ),
                  ),
                ),
                if (!_expanded && artScale > 0)
                  Positioned.fromRect(
                    key: const ValueKey('artwork'),
                    rect: art,
                    child: IgnorePointer(
                      child: FittedBox(
                        fit: BoxFit.fill,
                        child: ArtworkImage(
                          url: now.artworkUrl,
                          size: artBase,
                          radius: artRadius / artScale,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );

        return ClipRect(
          // While appearing, the mini-player rises from behind the dock.
          clipper: _AboveDock(appear < 1 ? dock : null),
          clipBehavior: appear < 1 ? Clip.hardEdge : Clip.none,
          child: Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.32 * t),
                  ),
                ),
              ),
              Positioned.fromRect(
                rect: rect.shift(Offset(0, slide)),
                child: Opacity(
                  opacity: _appear.value,
                  child: DecoratedBox(
                    key: playerPanelKey,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(radius),
                      boxShadow: t < 1 ? kElevationToShadow[1] : null,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(radius),
                      child: surface,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Clips to the area above the bottom [dock] (nav bar), or not at all.
class _AboveDock extends CustomClipper<Rect> {
  const _AboveDock(this.dock);

  final double? dock;

  @override
  Rect getClip(Size size) {
    final d = dock;
    if (d == null) return Offset.zero & size;
    return Rect.fromLTRB(0, 0, size.width, math.max(0.0, size.height - d));
  }

  @override
  bool shouldReclip(_AboveDock old) => old.dock != dock;
}

/// Hides shell chrome from semantics, focus, pointers and tickers while the
/// expanded panel covers it ([offstage] also skips painting).
class _Covered extends StatelessWidget {
  const _Covered({
    required this.covered,
    required this.child,
    this.offstage = false,
  });

  final bool covered;
  final bool offstage;
  final Widget child;

  @override
  Widget build(BuildContext context) => Offstage(
    offstage: offstage && covered,
    child: ExcludeSemantics(
      excluding: covered,
      child: IgnorePointer(
        ignoring: covered,
        child: ExcludeFocus(
          excluding: covered,
          child: TickerMode(enabled: !covered, child: child),
        ),
      ),
    ),
  );
}

/// Reports layout size changes without clipping or forcing a `GlobalKey`.
class _SizeReporter extends SingleChildRenderObjectWidget {
  const _SizeReporter({required this.onSize, super.child});

  final ValueChanged<Size> onSize;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSizeReporter(onSize);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSizeReporter renderObject,
  ) {
    renderObject.onSize = onSize;
  }
}

class _RenderSizeReporter extends RenderProxyBox {
  _RenderSizeReporter(this.onSize);

  ValueChanged<Size> onSize;
  Size? _last;

  @override
  void performLayout() {
    super.performLayout();
    if (size != _last) {
      final reported = _last = size;
      WidgetsBinding.instance.addPostFrameCallback((_) => onSize(reported));
    }
  }
}

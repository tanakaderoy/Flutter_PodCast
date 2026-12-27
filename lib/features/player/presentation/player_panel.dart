import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/panes.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/features/chapters/presentation/chapter_artwork.dart';
import 'package:pod_cast_app/features/chapters/presentation/chapter_providers.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/presentation/mini_player.dart';
import 'package:pod_cast_app/features/player/presentation/now_playing_screen.dart';
import 'package:pod_cast_app/features/player/presentation/playback_error.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/player/presentation/sleep_timer_button.dart';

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
/// pane, so the rail stays usable. Beside a vertical fold it docks in the list
/// pane with the navigation bar and expands over the detail pane, so the list
/// stays usable (DESIGN_SYSTEM 7.1). The host also tells the pages which panes
/// they get ([PaneScope]).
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
    with TickerProviderStateMixin, WidgetsBindingObserver
    implements PlayerPanelHandle {
  /// Reduced motion already picks its own short durations (DESIGN_SYSTEM
  /// 9.8), so the controller must not shorten them further.
  late final AnimationController _t = AnimationController(
    vsync: this,
    animationBehavior: AnimationBehavior.preserve,
  );
  late final AnimationController _appear = AnimationController(
    vsync: this,
    duration: Durations.medium2,
  );
  late final CurvedAnimation _appearCurve = CurvedAnimation(
    parent: _appear,
    curve: Easing.emphasizedDecelerate,
    reverseCurve: Easing.emphasizedAccelerate,
  );

  /// Predictive back progress (0 to 1) while the expanded panel is being
  /// swiped back (DESIGN_SYSTEM 9.3.5).
  late final AnimationController _back = AnimationController(vsync: this);
  final _scroll = ScrollController(keepScrollOffset: false);

  /// Moves the panel's resting places when the posture changes.
  late final AnimationController _relayout = AnimationController(
    vsync: this,
    duration: Durations.medium4,
    value: 1,
  );
  Posture? _posture;

  /// The collapsed and expanded rects last shown, and those a posture change
  /// started from.
  (Rect, Rect)? _shownRects;
  (Rect, Rect)? _fromRects;

  /// Entering tabletop opened the player, so leaving it closes it again.
  bool _autoExpanded = false;

  /// Whether Now Playing has a chapter bar, which changes its artwork size.
  bool _chapterBar = false;

  /// Parents of the Now Playing and mini-player focus trees, used to move
  /// focus between them when the panel settles.
  final _nowPlayingFocus = FocusNode(
    debugLabel: 'now-playing',
    canRequestFocus: false,
    skipTraversal: true,
  );
  final _miniFocus = FocusNode(
    debugLabel: 'mini-player',
    canRequestFocus: false,
    skipTraversal: true,
  );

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

  /// Reduced motion, tap or programmatic: the two states crossfade instead
  /// of morphing (DESIGN_SYSTEM 9.8).
  bool _crossfade = false;

  /// Focus was inside Now Playing when it started to collapse.
  bool _restoreMiniFocus = false;

  /// A predictive back gesture on the expanded panel is in progress.
  bool _backActive = false;
  bool _backFromLeft = true;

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
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final posture = WindowLayout.of(context).posture;
    final before = _posture;
    if (posture == before) return;
    _posture = posture;
    if (before == null) return;
    if (_reduceMotion) {
      _relayout.value = 1;
    } else {
      _fromRects = _shownRects;
      unawaited(_relayout.forward(from: 0));
    }
    // After the new layout: opening starts from its mini-player.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onPosture(before, posture);
    });
  }

  /// Propping the device up while audio plays opens the player; it closes with
  /// the posture unless the listener opened it.
  void _onPosture(Posture before, Posture after) {
    if (after == Posture.tabletop) {
      final playing = ref.read(playerSnapshotProvider).value?.playing ?? false;
      if (!playing || _target || _now == null) return;
      if (ModalRoute.of(context)?.isCurrent == false) return;
      expand();
      _autoExpanded = true;
    } else if (before == Posture.tabletop && _autoExpanded) {
      collapse();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _relayout.dispose();
    _t.dispose();
    _back.dispose();
    _appearCurve.dispose();
    _appear.dispose();
    _scroll.dispose();
    _nowPlayingFocus.dispose();
    _miniFocus.dispose();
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
    // Playback stopped: collapse into the mini-player, then let it leave.
    _pendingExpandAt = null;
    void leave() {
      if (!mounted || ref.read(nowPlayingProvider).value != null) return;
      _appear.duration = context.motion(Durations.short3);
      _appear.reverse().whenCompleteOrCancel(() {
        if (mounted && ref.read(nowPlayingProvider).value == null) {
          setState(() => _now = null);
        }
      });
    }

    final collapsing = _animateTo(false);
    if (collapsing == null) {
      leave();
    } else {
      collapsing.whenCompleteOrCancel(leave);
    }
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
    _focusAfterSettle();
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
      if (_t.value == rest) {
        _crossfade = false;
        _focusAfterSettle();
      }
    }
    _sync();
  }

  /// After the frame that shows the settled state, moves focus to Now
  /// Playing's first control (expanded) or back to the mini-player
  /// (collapsed, if focus was in Now Playing).
  void _focusAfterSettle() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _t.isAnimating || _dragging) return;
      if (_target && _expanded) {
        if (!_nowPlayingFocus.hasFocus) {
          _firstFocusable(_nowPlayingFocus)?.requestFocus();
        }
      } else if (!_target && _restoreMiniFocus) {
        _restoreMiniFocus = false;
        _firstFocusable(_miniFocus)?.requestFocus();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// The top, then start-most, focusable node under [parent].
  FocusNode? _firstFocusable(FocusNode parent) {
    final ltr = Directionality.of(context) == TextDirection.ltr;
    FocusNode? best;
    for (final node in parent.traversalDescendants) {
      if (node.context == null) continue;
      final b = best;
      if (b == null) {
        best = node;
        continue;
      }
      final r = node.rect;
      final br = b.rect;
      if (r.top < br.top - 0.5 ||
          ((r.top - br.top).abs() <= 0.5 &&
              (ltr ? r.left < br.left : r.right > br.right))) {
        best = node;
      }
    }
    return best;
  }

  /// Starts the settle animation toward [expanded]. Returns null if the
  /// panel is already there.
  TickerFuture? _animateTo(
    bool expanded, {
    double velocity = 0,
    bool fromDrag = false,
  }) {
    // Any settle ends a drag, even one whose pointer-up never arrived.
    _dragging = false;
    if (!expanded) _autoExpanded = false;
    if (!expanded && _nowPlayingFocus.hasFocus) _restoreMiniFocus = true;
    if (_target != expanded) setState(() => _target = expanded);
    final to = expanded ? 1.0 : 0.0;
    if (_t.value == to) {
      _t.stop();
      _crossfade = false;
      _sync();
      _focusAfterSettle();
      return null;
    }
    final reduceMotion = _reduceMotion;
    // Reduced motion: taps and requests crossfade between the two states;
    // drags settle with a short linear tween, no spring (DESIGN_SYSTEM 9.8).
    _crossfade =
        reduceMotion &&
        !fromDrag &&
        (_crossfade || _t.value == 0 || _t.value == 1);
    final run = reduceMotion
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
    return run;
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
      _crossfade = false;
      _t.stop();
    }
    _t.value = (_t.value - dy / _travel).clamp(0.0, 1.0);
    _sync();
  }

  @override
  void dragEnd(double velocity) {
    if (!_dragging) return;
    final expand = velocity.abs() >= _flingVelocity
        ? velocity < 0
        : _t.value > 0.5;
    if (expand && _t.value < 1) unawaited(AppHaptics.tap());
    _animateTo(expand, velocity: -velocity / _travel, fromDrag: true);
  }

  @override
  void dragCancel() {
    if (!_dragging) return;
    _animateTo(_target, fromDrag: true);
  }

  Future<bool> _onBack() async {
    // Only an expanded (or expanding) panel takes back; a second back while
    // it collapses goes on to the navigator.
    if (!_target) return false;
    if (ModalRoute.of(context)?.isCurrent == false) return false;
    collapse();
    return true;
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (!mounted || !_expanded || !_target) return false;
    if (ModalRoute.of(context)?.isCurrent == false) return false;
    _backActive = true;
    _backFromLeft = backEvent.swipeEdge == SwipeEdge.left;
    _back.value = backEvent.progress;
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    if (_backActive) _back.value = backEvent.progress;
  }

  @override
  void handleCommitBackGesture() {
    if (!_backActive) return;
    _backActive = false;
    collapse();
    _releaseBack();
  }

  @override
  void handleCancelBackGesture() {
    if (!_backActive) return;
    _backActive = false;
    _releaseBack();
  }

  void _releaseBack() {
    if (!mounted || _reduceMotion) {
      _back.value = 0;
      return;
    }
    unawaited(
      _back.animateTo(
        0,
        duration: Durations.short4,
        curve: Easing.emphasizedDecelerate,
      ),
    );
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
    // Until the bar reports its size, assume the themed height so a restored
    // mini-player starts in place instead of jumping on the next frame.
    final navHeight = _navHeight > 0
        ? _navHeight
        : (NavigationBarTheme.of(context).height ?? Sizes.navBar) +
              MediaQuery.paddingOf(context).bottom;
    final window = WindowLayout.of(context);
    final book = window.isBook;
    final dock = bar != null ? navHeight : safeBottom;
    final collapsedHeight =
        miniPlayerRowHeight(context) + miniPlayerProgressHeight;
    // Space the content leaves free for the docked mini-player.
    final slot = collapsedHeight + Space.sm + (bar != null ? 0 : safeBottom);
    // Over the detail pane the player leaves the shell usable.
    final covered = _expanded && !book;
    final panes = _paneLayout(
      window,
      // The navigation bar and mini-player lie over the list pane, which ends
      // above them, or above the keyboard.
      listBottomInset: math.max(
        0,
        navHeight +
            (now == null || _target ? 0 : slot) -
            MediaQuery.viewInsetsOf(context).bottom,
      ),
    );
    _chapterBar = ref.watch(chapterBarVisibleProvider);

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
                      child: PlaybackErrorListener(
                        child: PaneScope(layout: panes, child: widget.content),
                      ),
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
                    return SizedBox(height: book ? 0 : slot * shown);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: bar == null || book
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
                    offset: Offset(0, _t.value * navHeight),
                    child: Opacity(
                      opacity: (1 - _t.value).clamp(0.0, 1.0),
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
    );

    Widget layer = now == null
        ? const SizedBox.shrink()
        : LayoutBuilder(
            builder: (context, c) => _buildPanel(
              context,
              c.biggest,
              now,
              dock,
              collapsedHeight,
              panes,
            ),
          );
    if (rail != null) {
      // The rail already pads for the start-side inset.
      final ltr = Directionality.of(context) == TextDirection.ltr;
      layer = MediaQuery.removePadding(
        context: context,
        removeLeft: ltr,
        removeRight: !ltr,
        child: layer,
      );
    }

    return PlayerPanelScope(
      handle: this,
      expanded: _expanded,
      coversPages: _target || ModalRoute.isCurrentOf(context) == false,
      child: PopScope(
        canPop: !_target,
        child: BackButtonListener(
          onBackButtonPressed: _onBack,
          child: Stack(
            children: [
              Positioned.fill(child: scaffold),
              if (bar != null && book)
                Positioned(
                  key: const ValueKey('list-pane-bar'),
                  left: 0,
                  bottom: 0,
                  width: window.fold.bounds!.left,
                  child: MediaQuery.removePadding(
                    context: context,
                    removeRight: true,
                    child: _SizeReporter(onSize: _setNavHeight, child: bar),
                  ),
                ),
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

  PaneLayout _paneLayout(
    WindowLayout window, {
    required double listBottomInset,
  }) {
    final fold = window.fold.bounds;
    switch (window.posture) {
      case Posture.tabletop:
        return PaneLayout(mode: PaneMode.tabletop, topHeight: fold!.top);
      case Posture.book:
        return PaneLayout(
          mode: PaneMode.book,
          listWidth: fold!.left,
          gap: fold.width,
          listBottomInset: listBottomInset,
          detailCovered: _expanded,
        );
      case Posture.flat:
        if (!window.fitsListDetail || widget.rail == null) {
          return const PaneLayout(mode: PaneMode.single);
        }
        // The list starts after the rail; the divider sits on the crease.
        final rail = _railWidth > 0 ? _railWidth : 80.0;
        final crease = window.creaseForDivider;
        return PaneLayout(
          mode: PaneMode.split,
          listWidth: crease == null ? Sizes.listPane : crease.left - rail,
          gap: crease?.width ?? 0,
        );
    }
  }

  Widget _buildPanel(
    BuildContext context,
    Size size,
    NowPlaying now,
    double dock,
    double collapsedHeight,
    PaneLayout panes,
  ) {
    final reduceMotion = context.reduceMotion;
    final direction = Directionality.of(context);
    final media = MediaQuery.of(context);
    final window = WindowLayout.of(context);
    final book = panes.mode == PaneMode.book;
    // Beside a hinge: collapsed in the left pane, expanded in the right one.
    final listPane = book
        ? Rect.fromLTWH(0, 0, panes.listWidth, size.height)
        : Offset.zero & size;
    final detailPane = book
        ? Rect.fromLTRB(panes.listWidth + panes.gap, 0, size.width, size.height)
        : Offset.zero & size;
    final miniMedia = book ? paneMediaQuery(media, size, listPane) : media;
    final fullMedia = book ? paneMediaQuery(media, size, detailPane) : media;
    final padding = fullMedia.padding;
    final colors = context.colors;
    final rowHeight = collapsedHeight - miniPlayerProgressHeight;
    final collapsedAt = Rect.fromLTWH(
      Space.sm,
      size.height - dock - Space.sm - collapsedHeight,
      math.max(0.0, listPane.width - Space.sm * 2),
      collapsedHeight,
    );
    _travel = math.max(1.0, collapsedAt.top);
    // Built once per layout so animation ticks do not rebuild them.
    final mini = MediaQuery(
      data: miniMedia,
      child: RepaintBoundary(
        child: MiniPlayer(now: now, showSkipBack: window.isTabletop),
      ),
    );
    final nowPlaying = _open
        ? Actions(
            actions: {
              DismissIntent: CallbackAction<DismissIntent>(
                onInvoke: (_) {
                  collapse();
                  return null;
                },
              ),
            },
            child: Focus(
              focusNode: _nowPlayingFocus,
              child: MediaQuery(
                data: fullMedia,
                child: RepaintBoundary(
                  child: NowPlayingScreen(scrollController: _scroll),
                ),
              ),
            ),
          )
        : null;
    final nowPlayingLabel = context.l10n.playerNowPlayingTitle;

    /// The panel surface drawn at geometry [g] (0 mini, 1 full) between
    /// [collapsed] and [full].
    Widget surfaceAt(
      double g,
      Rect collapsed,
      Rect full, {
      required bool main,
    }) {
      final rect = Rect.lerp(collapsed, full, g)!;
      final miniOpacity = (1 - g / 0.25).clamp(0.0, 1.0);
      final content = ((g - 0.35) / 0.65).clamp(0.0, 1.0);

      // Shared artwork: one widget flying from the mini thumbnail to the
      // Now Playing artwork, on the emphasized curve.
      final e = Curves.easeInOutCubicEmphasized.transform(g);
      final miniArt = Rect.fromLTWH(
        direction == TextDirection.ltr
            ? Space.sm
            : rect.width - Space.sm - miniPlayerArtworkSize,
        (rowHeight - miniPlayerArtworkSize) / 2,
        miniPlayerArtworkSize,
        miniPlayerArtworkSize,
      );
      final fullArt = nowPlayingArtworkRect(
        full.size,
        padding,
        direction,
        fold: window.isTabletop ? window.fold.bounds : null,
        scrollOffset: _scroll.hasClients ? _scroll.offset : 0,
        chapterBar: _chapterBar,
        textScaler: MediaQuery.textScalerOf(context),
      ).shift(Offset(full.left - rect.left, 0));
      final art = Rect.lerp(miniArt, fullArt, e)!;
      final artRadius = lerpDouble(Radii.sm, Radii.xl, e)!;
      final artBase = math.max(fullArt.width, miniPlayerArtworkSize);
      final artScale = art.width / artBase;
      final np = main ? nowPlaying : null;

      return ColoredBox(
        color: Color.lerp(colors.surfaceContainerHighest, colors.surface, g)!,
        child: Material(
          type: MaterialType.transparency,
          child: Stack(
            children: [
              if (np != null)
                Positioned(
                  key: const ValueKey('now-playing'),
                  left: full.left - rect.left,
                  top: 0,
                  width: full.width,
                  height: full.height,
                  child: IgnorePointer(
                    ignoring: !_expanded,
                    child: ExcludeSemantics(
                      excluding: !_expanded,
                      child: Semantics(
                        scopesRoute: true,
                        namesRoute: true,
                        explicitChildNodes: true,
                        label: nowPlayingLabel,
                        child: Opacity(
                          opacity: content,
                          child: Transform.translate(
                            offset: Offset(0, 24 * (1 - content)),
                            child: np,
                          ),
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
                  offstage: _expanded || (main && g >= 1),
                  child: IgnorePointer(
                    ignoring: g > 0.25,
                    child: ExcludeSemantics(
                      excluding: g > 0,
                      child: Opacity(
                        opacity: miniOpacity,
                        child: main
                            ? Focus(focusNode: _miniFocus, child: mini)
                            : mini,
                      ),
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
                      child: ChapterArtwork(
                        url: now.artworkUrl,
                        size: artBase,
                        radius: artRadius / artScale,
                      ),
                    ),
                  ),
                ),
              if (!_expanded && miniOpacity > 0)
                Positioned.fromRect(
                  key: const ValueKey('sleep-badge'),
                  rect: miniArt,
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: miniOpacity,
                      child: const SleepTimerBadge(),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return AnimatedBuilder(
      animation: Listenable.merge([_t, _appear, _back, _relayout]),
      builder: (context, _) {
        final t = _t.value;
        var collapsed = collapsedAt;
        var full = detailPane;
        final from = _fromRects;
        if (from != null && !_relayout.isCompleted) {
          final m = Easing.emphasizedDecelerate.transform(_relayout.value);
          collapsed = Rect.lerp(from.$1, collapsed, m)!;
          full = Rect.lerp(from.$2, full, m)!;
        }
        _shownRects = (collapsed, full);
        final appear = _appearCurve.value;
        final slide = reduceMotion
            ? 0.0
            : (1 - appear) * (collapsedHeight + Space.sm);
        final crossfade = _crossfade && t > 0 && t < 1;
        // Geometry of the main panel: crossfades show it full size.
        final g = crossfade ? 1.0 : t;
        final rect = Rect.lerp(collapsed, full, g)!;
        final back = reduceMotion ? 0.0 : _back.value;
        final radius = math.max(lerpDouble(Radii.lg, 0, g)!, back * Radii.xl);
        final edge = _backFromLeft ? -1.0 : 1.0;

        Widget card(
          Widget child, {
          required double radius,
          required bool shadow,
          Key? key,
        }) => DecoratedBox(
          key: key,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            boxShadow: shadow ? kElevationToShadow[1] : null,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: child,
          ),
        );

        return ClipRect(
          // While appearing, the mini-player rises from behind the dock.
          clipper: _AboveDock(appear < 1 ? dock : null),
          clipBehavior: appear < 1 ? Clip.hardEdge : Clip.none,
          child: Stack(
            children: [
              // Scrim: also swallows taps meant for the shell while the
              // panel is anywhere above the mini-player.
              Positioned.fromRect(
                key: const ValueKey('scrim'),
                rect: full,
                child: IgnorePointer(
                  ignoring: t == 0 && !_dragging,
                  child: AbsorbPointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.32 * t),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
              if (crossfade)
                Positioned.fromRect(
                  key: const ValueKey('panel-fade-out'),
                  rect: collapsed.shift(Offset(0, slide)),
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: ((1 - t) * _appear.value).clamp(0.0, 1.0),
                      child: card(
                        surfaceAt(0, collapsed, full, main: false),
                        radius: Radii.lg,
                        shadow: true,
                      ),
                    ),
                  ),
                ),
              Positioned.fromRect(
                key: const ValueKey('panel'),
                rect: rect.shift(Offset(0, slide)),
                child: Transform.translate(
                  offset: Offset(edge * 8 * back, 0),
                  child: Transform.scale(
                    scale: 1 - 0.1 * back,
                    child: Opacity(
                      opacity: crossfade ? t : _appear.value,
                      child: card(
                        surfaceAt(g, collapsed, full, main: true),
                        radius: radius,
                        shadow: g < 1,
                        key: playerPanelKey,
                      ),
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

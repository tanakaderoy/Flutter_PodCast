import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/theme/typography.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:pod_cast_app/features/chapters/presentation/chapter_artwork.dart';
import 'package:pod_cast_app/features/chapters/presentation/chapter_bar.dart';
import 'package:pod_cast_app/features/chapters/presentation/chapter_providers.dart';
import 'package:pod_cast_app/features/chapters/presentation/chapter_ticks.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/presentation/now_playing_notes.dart';
import 'package:pod_cast_app/features/player/presentation/play_pause_button.dart';
import 'package:pod_cast_app/features/player/presentation/playback_error.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/player/presentation/skip_button.dart';
import 'package:pod_cast_app/features/player/presentation/sleep_timer_button.dart';
import 'package:pod_cast_app/features/player/presentation/speed_button.dart';
import 'package:pod_cast_app/features/podcast/presentation/share_button.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_button.dart';
import 'package:pod_cast_app/features/transcripts/presentation/transcript_button.dart';
import 'package:pod_cast_app/features/transcripts/presentation/transcript_pane.dart';
import 'package:pod_cast_app/features/transcripts/presentation/transcript_state.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';
import 'package:podcast_core/podcast_core.dart';

/// Height of the bar holding the collapse button.
const _topBarHeight = kToolbarHeight;

bool _useLandscape(Size body) =>
    body.height < 480 || (body.width > body.height && body.height < 520);

/// Gaps tighten on short portrait windows that also hold the chapter bar.
bool _tightPortrait(Size body) => body.height < 560;

/// The artwork shrinks as far as it takes to keep the play button in the
/// window (down to 120dp), below a [chapterBar] too if there is one.
double _portraitArtSize(
  Size body, {
  required bool chapterBar,
  required TextScaler textScaler,
}) {
  final upper = math.max(0.0, body.height * 0.45);
  final lower = math.min(120.0, upper);
  final art = (body.width - Space.xxl * 2).clamp(lower, upper);
  final tight = chapterBar && _tightPortrait(body);
  final gap = tight ? Space.md : Space.xl;
  final belowArt =
      gap +
      (chapterBar ? Sizes.minTouch + Space.sm : 0) +
      // Two title lines (three without the bar) and the show name.
      textScaler.scale(chapterBar ? 80 : 108) +
      gap +
      68 + // Scrubber and clocks.
      (tight ? Space.md : Space.lg) +
      Sizes.playButtonLarge;
  return math.min(
    art,
    math.max(math.min(120.0, art), body.height - Space.xl - belowArt),
  );
}

/// Heights under which the landscape column tightens for the chapter bar, and
/// under which the bar moves below the transport controls.
const _tightLandscapeHeight = 340.0;
const _barBelowHeight = 272.0;

bool _veryShort(Size body) => body.height < 260;

double _landscapePadding(Size body) => _veryShort(body) ? Space.md : Space.lg;

double _landscapeArtSize(Size body) {
  final padding = _landscapePadding(body);
  final maxArt = math.min(
    body.width * (_veryShort(body) ? 0.32 : 0.36),
    body.height - padding * 2,
  );
  return math.max(0.0, math.min(280.0, maxArt));
}

/// The artwork above the fold in tabletop, in a pane of size [pane]. It is
/// left of the titles when there is little height, above them otherwise.
({bool beside, double size}) _tabletopArt(Size pane, TextScaler textScaler) {
  final stacked =
      pane.height - Space.lg * 3 - textScaler.scale(80); // Two title lines.
  if (stacked < 160) {
    final size = math.min(pane.height - Space.lg * 2, pane.width * 0.4);
    return (beside: true, size: size.clamp(0.0, 280.0));
  }
  final size = math.min(stacked, pane.width - Space.xxl * 2);
  return (beside: false, size: size.clamp(0.0, 280.0));
}

/// Where [NowPlayingScreen] lays out its artwork when it fills [size] with
/// [padding] as the safe-area insets. The player panel flies the mini-player
/// artwork to this rect while it expands. [fold] is the horizontal fold of a
/// tabletop window.
Rect nowPlayingArtworkRect(
  Size size,
  EdgeInsets padding,
  TextDirection direction, {
  double scrollOffset = 0,
  bool chapterBar = false,
  TextScaler textScaler = TextScaler.noScaling,
  Rect? fold,
}) {
  final body = Size(
    math.max(0, size.width - padding.horizontal),
    math.max(0, size.height - padding.vertical - _topBarHeight),
  );
  final top = padding.top + _topBarHeight;
  if (fold != null) {
    final pane = Size(body.width, math.max(0, fold.top - top));
    final (:beside, size: art) = _tabletopArt(pane, textScaler);
    if (!beside) {
      return Rect.fromLTWH(
        padding.left + (pane.width - art) / 2,
        top + Space.lg,
        art,
        art,
      );
    }
    return Rect.fromLTWH(
      direction == TextDirection.ltr
          ? padding.left + Space.lg
          : size.width - padding.right - Space.lg - art,
      top + (pane.height - art) / 2,
      art,
      art,
    );
  }
  if (_useLandscape(body)) {
    final p = _landscapePadding(body);
    final art = _landscapeArtSize(body);
    final y = top + p + math.max(0.0, (body.height - p * 2 - art) / 2);
    final x = direction == TextDirection.ltr
        ? padding.left + p
        : size.width - padding.right - p - art;
    return Rect.fromLTWH(x, y, art, art);
  }
  final art = _portraitArtSize(
    body,
    chapterBar: chapterBar,
    textScaler: textScaler,
  );
  return Rect.fromLTWH(
    padding.left + (body.width - art) / 2,
    top + Space.xl - scrollOffset,
    art,
    art,
  );
}

/// Expanded content of the player panel (DESIGN_SYSTEM 11.6). The panel
/// (`PlayerPanelHost`) owns expansion; this widget only lays out the player.
class NowPlayingScreen extends ConsumerWidget {
  const NowPlayingScreen({super.key, this.scrollController});

  /// Controller for the portrait scroll view, so the panel can find the
  /// artwork when the content is scrolled.
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowPlayingProvider).value;
    final playback = ref.watch(playbackSettingsProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final panel = PlayerPanelScope.maybeOf(context);
    final showArtwork = panel?.expanded ?? true;
    final chapterBar = ref.watch(chapterBarVisibleProvider);
    final window = WindowLayout.of(context);
    final fold = window.isTabletop ? window.fold.bounds : null;
    return Material(
      type: MaterialType.transparency,
      child: _DragDownToCollapse(
        panel: panel?.handle,
        child: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: _topBarHeight,
                child: Row(
                  children: [
                    SizedBox.square(
                      dimension: _topBarHeight,
                      child: Center(
                        child: IconButton(
                          tooltip: context.l10n.playerCloseTooltip,
                          icon: const Icon(Icons.keyboard_arrow_down_rounded),
                          onPressed: () {
                            if (panel != null) {
                              panel.handle.collapse();
                            } else {
                              unawaited(Navigator.of(context).maybePop());
                            }
                          },
                        ),
                      ),
                    ),
                    const Spacer(),
                    // Tabletop has its own toggle in the touch half.
                    if (fold == null) const TranscriptButton(),
                    if (now != null)
                      ShareButton(
                        episode: now.episode,
                        podcast: now.podcast,
                        alwaysAtCurrentTime: true,
                      ),
                  ],
                ),
              ),
              Expanded(
                child: now == null
                    ? EmptyState(
                        icon: Icons.headphones_rounded,
                        title: context.l10n.playerNothingPlayingTitle,
                        message: context.l10n.playerNothingPlayingMessage,
                      )
                    : _FadeOnFold(
                        folded: fold != null,
                        child: LayoutBuilder(
                          builder: (context, c) {
                            final body = c.biggest;
                            if (fold != null) {
                              final top =
                                  MediaQuery.paddingOf(context).top +
                                  _topBarHeight;
                              return _TabletopBody(
                                topHeight: math.max(0, fold.top - top),
                                gap: fold.height,
                                now: now,
                                playback: playback,
                                controller: controller,
                                showArtwork: showArtwork,
                              );
                            }
                            return _useLandscape(body)
                                ? _LandscapeBody(
                                    body: body,
                                    now: now,
                                    playback: playback,
                                    controller: controller,
                                    showArtwork: showArtwork,
                                    chapterBar: chapterBar,
                                  )
                                : _PortraitBody(
                                    body: body,
                                    now: now,
                                    playback: playback,
                                    controller: controller,
                                    showArtwork: showArtwork,
                                    scrollController: scrollController,
                                    chapterBar: chapterBar,
                                  );
                          },
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The in-layout artwork. Hidden (but keeping its space) while the panel
/// animates, when the panel draws the flying artwork instead.
class _Artwork extends StatelessWidget {
  const _Artwork({required this.now, required this.size, required this.show});

  final NowPlaying now;
  final double size;
  final bool show;

  @override
  Widget build(BuildContext context) {
    final artworkLabel = now.subtitle.trim().isEmpty
        ? null
        : context.l10n.artworkSemanticLabel(now.subtitle);
    return Visibility(
      visible: show,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: RepaintBoundary(
        child: ChapterArtwork(
          url: now.artworkUrl,
          size: size,
          radius: Radii.xl,
          semanticLabel: artworkLabel,
        ),
      ),
    );
  }
}

/// The episode title and show name. Tapping either closes the player and
/// opens the show.
class _ShowLink extends StatelessWidget {
  const _ShowLink({
    required this.now,
    required this.titleMaxLines,
    this.subtitleMaxLines,
  });

  final NowPlaying now;
  final int titleMaxLines;
  final int? subtitleMaxLines;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        button: true,
        onTapHint: context.l10n.playerOpenShowHint,
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.md),
          onTap: () => _openShow(context, now.episode.feedUrl),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: double.infinity,
              minHeight: Sizes.minTouch,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    now.title,
                    textAlign: TextAlign.center,
                    maxLines: titleMaxLines,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleLarge,
                  ),
                ),
                if (now.subtitle.isNotEmpty) ...[
                  const SizedBox(height: Space.xs),
                  Text(
                    now.subtitle,
                    textAlign: TextAlign.center,
                    maxLines: subtitleMaxLines,
                    overflow: subtitleMaxLines == null
                        ? null
                        : TextOverflow.ellipsis,
                    style: context.text.bodyMedium?.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Collapses the panel and shows [feedUrl]'s podcast screen on the current
/// tab, so back returns to the page that was under the player. Nothing is
/// pushed if that show is already on top.
void _openShow(BuildContext context, String feedUrl) {
  PlayerPanelScope.maybeOf(context)?.handle.collapse();
  final router = GoRouter.of(context);
  final config = router.routerDelegate.currentConfiguration;
  // A pushed page's location is not in `config.uri`.
  final top = config.last;
  final uri = top is ImperativeRouteMatch ? top.matches.uri : config.uri;
  final tab = '/${uri.pathSegments.firstOrNull}';
  final base = shellDestinations.any((d) => d.path == tab) ? tab : Routes.home;
  final shown =
      uri.path == '$base${Routes.podcastPath}' &&
      SafeUrl.canonicalFeedUrl(uri.queryParameters['feedUrl'] ?? '') ==
          SafeUrl.canonicalFeedUrl(feedUrl);
  if (!shown) {
    unawaited(router.push(Routes.podcast(feedUrl, base: base)));
  }
}

/// Keeps drags that start on [child] from collapsing the panel.
class _BlockPanelDrag extends StatelessWidget {
  const _BlockPanelDrag({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) =>
        _BlockDragNotification(e.pointer, true).dispatch(context),
    onPointerUp: (e) =>
        _BlockDragNotification(e.pointer, false).dispatch(context),
    onPointerCancel: (e) =>
        _BlockDragNotification(e.pointer, false).dispatch(context),
    child: child,
  );
}

class _PortraitBody extends StatelessWidget {
  const _PortraitBody({
    required this.body,
    required this.now,
    required this.playback,
    required this.controller,
    required this.showArtwork,
    required this.chapterBar,
    this.scrollController,
  });

  final Size body;
  final NowPlaying now;
  final PlaybackSettings playback;
  final PlayerController controller;
  final bool showArtwork;
  final ScrollController? scrollController;
  final bool chapterBar;

  @override
  Widget build(BuildContext context) {
    final tight = chapterBar && _tightPortrait(body);
    final gap = tight ? Space.md : Space.xl;
    return SingleChildScrollView(
      controller: scrollController,
      padding: const EdgeInsets.all(Space.xl),
      child: Column(
        children: [
          _Artwork(
            now: now,
            size: _portraitArtSize(
              body,
              chapterBar: chapterBar,
              textScaler: MediaQuery.textScalerOf(context),
            ),
            show: showArtwork,
          ),
          SizedBox(height: gap),
          const ChapterBar(padding: EdgeInsets.only(bottom: Space.sm)),
          _ShowLink(now: now, titleMaxLines: chapterBar ? 2 : 3),
          SizedBox(height: gap),
          const _ScrubberOrError(),
          SizedBox(height: tight ? Space.md : Space.lg),
          _TransportRow(
            playback: playback,
            controller: controller,
            playSize: Sizes.playButtonLarge,
            gap: Space.xl,
          ),
          const SizedBox(height: Space.md),
          const _SecondaryRow(),
          SizedBox(
            width: double.infinity,
            child: _BlockPanelDrag(
              child: NowPlayingNotes(
                episode: now.episode,
                padding: const EdgeInsets.only(top: Space.xxl),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LandscapeBody extends StatelessWidget {
  const _LandscapeBody({
    required this.body,
    required this.now,
    required this.playback,
    required this.controller,
    required this.showArtwork,
    required this.chapterBar,
  });

  final Size body;
  final NowPlaying now;
  final PlaybackSettings playback;
  final PlayerController controller;
  final bool showArtwork;
  final bool chapterBar;

  @override
  Widget build(BuildContext context) {
    final veryShort = _veryShort(body);
    final tight = chapterBar && body.height < _tightLandscapeHeight;
    final barBelow = chapterBar && body.height < _barBelowHeight;
    final playSize = veryShort || tight ? 64.0 : Sizes.playButtonLarge;
    return Padding(
      padding: EdgeInsets.all(_landscapePadding(body)),
      child: Row(
        children: [
          _Artwork(now: now, size: _landscapeArtSize(body), show: showArtwork),
          SizedBox(width: veryShort ? Space.md : Space.xl),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!barBelow) const ChapterBar(),
                  _ShowLink(
                    now: now,
                    titleMaxLines: tight ? 1 : 2,
                    subtitleMaxLines: 1,
                  ),
                  SizedBox(height: veryShort || tight ? Space.xs : Space.md),
                  const _ScrubberOrError(),
                  SizedBox(height: veryShort || tight ? Space.xs : Space.sm),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _TransportRow(
                      playback: playback,
                      controller: controller,
                      playSize: playSize,
                      gap: veryShort ? Space.md : Space.xl,
                    ),
                  ),
                  if (barBelow) const ChapterBar(),
                  SizedBox(height: veryShort ? 0 : Space.sm),
                  const _SecondaryRow(),
                  SizedBox(
                    width: double.infinity,
                    child: _BlockPanelDrag(
                      child: NowPlayingNotes(
                        episode: now.episode,
                        padding: const EdgeInsets.only(top: Space.xl),
                      ),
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

/// Fades [child] in when it starts or stops being split over a fold, which
/// swaps the whole player layout.
class _FadeOnFold extends StatefulWidget {
  const _FadeOnFold({required this.folded, required this.child});

  final bool folded;
  final Widget child;

  @override
  State<_FadeOnFold> createState() => _FadeOnFoldState();
}

class _FadeOnFoldState extends State<_FadeOnFold>
    with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(vsync: this, value: 1);

  @override
  void didUpdateWidget(_FadeOnFold old) {
    super.didUpdateWidget(old);
    if (old.folded == widget.folded) return;
    _fade.duration = context.motion(Durations.medium4);
    unawaited(_fade.forward(from: 0));
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _fade, child: widget.child);
}

/// Propped up half open: what to look at above the fold, what to touch below
/// it (DESIGN_SYSTEM 7.1).
class _TabletopBody extends ConsumerStatefulWidget {
  const _TabletopBody({
    required this.topHeight,
    required this.gap,
    required this.now,
    required this.playback,
    required this.controller,
    required this.showArtwork,
  });

  /// Height left above the fold.
  final double topHeight;

  /// Thickness of the hinge.
  final double gap;
  final NowPlaying now;
  final PlaybackSettings playback;
  final PlayerController controller;
  final bool showArtwork;

  @override
  ConsumerState<_TabletopBody> createState() => _TabletopBodyState();
}

class _TabletopBodyState extends ConsumerState<_TabletopBody> {
  bool _transcript = false;

  @override
  Widget build(BuildContext context) {
    final now = widget.now;
    final hasTranscript = ref.watch(nowPlayingTranscriptSourceProvider) != null;
    return Column(
      children: [
        SizedBox(
          height: widget.topHeight,
          child: _transcript && hasTranscript
              ? const _BlockPanelDrag(child: TranscriptPane())
              : LayoutBuilder(
                  builder: (context, c) => _view(context, c.biggest),
                ),
        ),
        SizedBox(height: widget.gap),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.xl,
              vertical: Space.md,
            ),
            child: Column(
              children: [
                const ChapterBar(padding: EdgeInsets.only(bottom: Space.sm)),
                const _ScrubberOrError(),
                const SizedBox(height: Space.md),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: _TransportRow(
                    playback: widget.playback,
                    controller: widget.controller,
                    playSize: Sizes.playButtonLarge,
                    gap: Space.xl,
                  ),
                ),
                const SizedBox(height: Space.md),
                _SecondaryRow(
                  children: [
                    if (hasTranscript)
                      IconButton(
                        tooltip: context.l10n.transcriptTitle,
                        isSelected: _transcript,
                        icon: const Icon(Icons.subtitles_outlined),
                        selectedIcon: const Icon(Icons.subtitles_rounded),
                        onPressed: () =>
                            setState(() => _transcript = !_transcript),
                      ),
                  ],
                ),
                SizedBox(
                  width: double.infinity,
                  child: _BlockPanelDrag(
                    child: NowPlayingNotes(
                      episode: now.episode,
                      padding: const EdgeInsets.only(top: Space.xl),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Artwork and titles; [nowPlayingArtworkRect] knows where the artwork is.
  Widget _view(BuildContext context, Size pane) {
    final (:beside, :size) = _tabletopArt(
      pane,
      MediaQuery.textScalerOf(context),
    );
    final artwork = _Artwork(
      now: widget.now,
      size: size,
      show: widget.showArtwork,
    );
    final titles = Center(
      child: SingleChildScrollView(
        child: _ShowLink(
          now: widget.now,
          titleMaxLines: 2,
          subtitleMaxLines: 1,
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.lg),
      child: beside
          ? Row(
              children: [
                artwork,
                const SizedBox(width: Space.xl),
                Expanded(child: titles),
              ],
            )
          : Column(
              children: [
                const SizedBox(height: Space.lg),
                artwork,
                Expanded(child: titles),
              ],
            ),
    );
  }
}

/// Speed, sleep timer, Up next and what else [children] adds, below the transport controls.
class _SecondaryRow extends StatelessWidget {
  const _SecondaryRow({this.children = const []});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => FilledButtonTheme(
    // Narrower than usual, so the three buttons share a line on most phones.
    data: FilledButtonThemeData(
      style: (FilledButtonTheme.of(context).style ?? const ButtonStyle())
          .copyWith(
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: Space.md),
            ),
          ),
    ),
    child: Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Space.sm,
      children: [
        const SpeedButton(),
        const SleepTimerButton(),
        const UpNextButton(),
        ...children,
      ],
    ),
  );
}

class _TransportRow extends StatelessWidget {
  const _TransportRow({
    required this.playback,
    required this.controller,
    required this.playSize,
    required this.gap,
  });

  final PlaybackSettings playback;
  final PlayerController controller;
  final double playSize;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        SkipButton(
          forward: false,
          seconds: playback.skipBackSeconds,
          iconSize: 32,
          onSkip: () => unawaited(
            controller.seekBy(Duration(seconds: -playback.skipBackSeconds)),
          ),
        ),
        SizedBox(width: gap),
        PlayPauseButton(size: playSize, large: true),
        SizedBox(width: gap),
        SkipButton(
          forward: true,
          seconds: playback.skipForwardSeconds,
          iconSize: 32,
          onSkip: () => unawaited(
            controller.seekBy(Duration(seconds: playback.skipForwardSeconds)),
          ),
        ),
      ],
    );
  }
}

/// Signals pointer activity on the scrubber or the notes so
/// [_DragDownToCollapse] never captures drags (seeking, text selection) that
/// begin there.
class _BlockDragNotification extends Notification {
  const _BlockDragNotification(this.pointer, this.active);

  /// The pointer that went down (or up) on the blocking area.
  final int pointer;
  final bool active;
}

/// The scrubber, or the error card after a playback error.
class _ScrubberOrError extends ConsumerWidget {
  const _ScrubberOrError();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(playbackFailedProvider)
      ? const PlaybackErrorCard()
      : const _Scrubber();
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

  /// The chapter under the thumb while dragging, to tick when it changes.
  Chapter? _dragChapter;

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
    final chapters = ref.watch(nowPlayingChapterListProvider);
    final sliderTheme = SliderTheme.of(context);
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
            onPointerDown: (e) =>
                _BlockDragNotification(e.pointer, true).dispatch(context),
            onPointerUp: (e) =>
                _BlockDragNotification(e.pointer, false).dispatch(context),
            onPointerCancel: (e) =>
                _BlockDragNotification(e.pointer, false).dispatch(context),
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
                child: SliderTheme(
                  data: chapters == null || totalMs <= 0
                      ? sliderTheme
                      : sliderTheme.copyWith(
                          trackShape: ChapterTickTrackShape(
                            base:
                                sliderTheme.trackShape ??
                                const RoundedRectSliderTrackShape(),
                            fractions: [
                              for (final c in chapters.tocChapters)
                                c.start.inMilliseconds / totalMs,
                            ],
                            color: context.colors.surface,
                          ),
                        ),
                  child: Slider(
                    value: totalMs <= 0 ? 0 : clampedMs,
                    max: totalMs <= 0 ? 1 : totalMs,
                    onChangeStart: totalMs <= 0
                        ? null
                        : (v) {
                            unawaited(AppHaptics.tick());
                            _dragChapter = chapters?.chapterAt(
                              Duration(milliseconds: v.round()),
                              tocOnly: true,
                            );
                            setState(() => _dragValue = v);
                          },
                    onChanged: totalMs <= 0
                        ? null
                        : (v) {
                            final chapter = chapters?.chapterAt(
                              Duration(milliseconds: v.round()),
                              tocOnly: true,
                            );
                            if (chapter != _dragChapter) {
                              _dragChapter = chapter;
                              unawaited(AppHaptics.tick());
                            }
                            setState(() => _dragValue = v);
                          },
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

/// Shared switch that freezes the Now Playing scroll views while a pull-down
/// moves the panel, so content never scrolls, stretches or bounces with it.
class _ScrollLock {
  bool active = false;
}

/// Scroll physics that ignore the user's drag and fling while [lock] is
/// active (DESIGN_SYSTEM 9.3: the pull moves the panel, not the content).
class _PullLockPhysics extends ScrollPhysics {
  const _PullLockPhysics(this.lock, {super.parent});

  final _ScrollLock lock;

  @override
  _PullLockPhysics applyTo(ScrollPhysics? ancestor) =>
      _PullLockPhysics(lock, parent: buildParent(ancestor));

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) =>
      lock.active ? 0 : super.applyPhysicsToUserOffset(position, offset);

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) => super.createBallisticSimulation(position, lock.active ? 0 : velocity);
}

/// Pulling down while the content is at the top collapses the panel back into
/// the mini-player (DESIGN_SYSTEM 9.3 collapse by drag); the panel follows the
/// finger. Uses raw pointer tracking so it works on Android even when
/// `maxScrollExtent == 0` and `ClampingScrollPhysics` emits no overscroll
/// notifications. While pulling, the scroll views below are frozen.
class _DragDownToCollapse extends StatefulWidget {
  const _DragDownToCollapse({required this.panel, required this.child});

  final PlayerPanelHandle? panel;
  final Widget child;

  @override
  State<_DragDownToCollapse> createState() => _DragDownToCollapseState();
}

class _DragDownToCollapseState extends State<_DragDownToCollapse> {
  final _scrollLock = _ScrollLock();
  bool _atTop = true;

  /// Pointers currently down on the scrubber or the notes.
  final _blocked = <int>{};
  int? _pointerId;
  Offset? _startPos;
  _DragLock _lock = _DragLock.undecided;
  VelocityTracker? _tracker;

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis == Axis.vertical) _atTop = n.metrics.pixels <= 0.5;
    return false;
  }

  bool _onBlock(_BlockDragNotification n) {
    if (n.active) {
      _blocked.add(n.pointer);
      // Only the tracked finger can veto its own pull; another finger
      // touching the scrubber or notes mid-pull must not freeze the panel.
      if (n.pointer == _pointerId && _lock != _DragLock.pullDown) {
        _lock = _DragLock.ignored;
      }
    } else {
      _blocked.remove(n.pointer);
    }
    return true;
  }

  void _reset() {
    _pointerId = null;
    _startPos = null;
    _tracker = null;
    _lock = _DragLock.undecided;
  }

  void _onPointerDown(PointerDownEvent e) {
    if (_pointerId != null) return;
    // A new gesture: the scroll views respond again. (The lock outlives the
    // pull's pointer-up so the scroll view's release fling is dropped too.)
    _scrollLock.active = false;
    _pointerId = e.pointer;
    _startPos = e.position;
    _lock = (_atTop && !_blocked.contains(e.pointer))
        ? _DragLock.undecided
        : _DragLock.ignored;
    _tracker = VelocityTracker.withKind(e.kind)
      ..addPosition(e.timeStamp, e.position);
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (e.pointer != _pointerId) return;
    _tracker?.addPosition(e.timeStamp, e.position);
    if (_lock == _DragLock.ignored) return;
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
      _scrollLock.active = true;
    }
    widget.panel?.dragBy(e.delta.dy);
  }

  void _onPointerUp(PointerUpEvent e) {
    _blocked.remove(e.pointer);
    if (e.pointer != _pointerId) return;
    _tracker?.addPosition(e.timeStamp, e.position);
    final velocity = _tracker?.getVelocityEstimate()?.pixelsPerSecond.dy ?? 0.0;
    final wasPull = _lock == _DragLock.pullDown;
    _reset();
    if (wasPull) widget.panel?.dragEnd(velocity);
  }

  void _onPointerCancel(PointerCancelEvent e) {
    _blocked.remove(e.pointer);
    if (e.pointer != _pointerId) return;
    final wasPull = _lock == _DragLock.pullDown;
    _reset();
    if (wasPull) widget.panel?.dragCancel();
  }

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    return ScrollConfiguration(
      behavior: behavior.copyWith(
        physics: _PullLockPhysics(
          _scrollLock,
          parent: behavior.getScrollPhysics(context),
        ),
      ),
      child: NotificationListener<_BlockDragNotification>(
        onNotification: _onBlock,
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: _onPointerDown,
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerUp,
            onPointerCancel: _onPointerCancel,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

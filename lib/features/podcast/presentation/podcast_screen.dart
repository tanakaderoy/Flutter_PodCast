import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/failure_l10n.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/fold_split_scroll_view.dart';
import 'package:pod_cast_app/core/network/connectivity_provider.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/features/downloads/presentation/download_button.dart';
import 'package:pod_cast_app/features/downloads/presentation/podcast_download_settings_sheet.dart';
import 'package:pod_cast_app/features/inbox/presentation/played_actions.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/features/player/presentation/play_actions.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/features/podcast/data/search_text_provider.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:pod_cast_app/features/podcast/presentation/episode_actions.dart';
import 'package:pod_cast_app/features/podcast/presentation/episode_actions_sheet.dart';
import 'package:pod_cast_app/features/podcast/presentation/episode_list_controls.dart';
import 'package:pod_cast_app/features/podcast/presentation/podcast_actions_sheet.dart';
import 'package:pod_cast_app/features/podcast/presentation/share_providers.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_button.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:pod_cast_app/ui/components/error_state.dart';
import 'package:pod_cast_app/ui/components/haptic_controls.dart';
import 'package:pod_cast_app/ui/components/offline_banner.dart';
import 'package:pod_cast_app/ui/components/skeleton.dart';
import 'package:pod_cast_app/ui/components/subscribe_button.dart';
import 'package:podcast_core/podcast_core.dart';

final _log = Logger('PodcastScreen');

/// Podcast detail (#3, DESIGN_SYSTEM 9.2 & 11.4): collapsing parallax header,
/// description and episode list.
class PodcastScreen extends ConsumerStatefulWidget {
  const PodcastScreen({
    super.key,
    required this.feedUrl,
    this.hint,
    this.heroTag,
  });

  final String feedUrl;

  /// Search/chart row used to render the header before the feed loads.
  final PodcastSearchResult? hint;

  /// Hero tag matching the launching card when non-null.
  final String? heroTag;

  @override
  ConsumerState<PodcastScreen> createState() => _PodcastScreenState();
}

class _PodcastScreenState extends ConsumerState<PodcastScreen> {
  String get _feedUrl => SafeUrl.canonicalFeedUrl(widget.feedUrl);

  static const _searchDebounce = Duration(milliseconds: 200);

  final _search = EpisodeSearch();
  final _searchText = TextEditingController();
  final _toolbarKey = GlobalKey();
  Timer? _debounce;

  /// The list whose search text is ready, and whether more is being built.
  List<EpisodeWithState>? _indexed;
  bool _indexing = false;
  String _query = '';
  bool _searchOpen = false;
  bool _oldestFirst = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchText.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    _debounce?.cancel();
    _searchText.clear();
    setState(() {
      _searchOpen = !_searchOpen;
      _query = '';
    });
    if (_searchOpen) _showToolbar();
  }

  /// Scrolls the search field under the app bar, so it and the first results
  /// are on screen, above the keyboard.
  void _showToolbar() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final toolbar = _toolbarKey.currentContext;
      if (toolbar == null || !toolbar.mounted) return;
      unawaited(
        Scrollable.ensureVisible(
          toolbar,
          duration: toolbar.motion(Durations.medium2),
          curve: Easing.standard,
        ),
      );
    });
  }

  void _onQueryChanged(String query) {
    _debounce?.cancel();
    void apply() {
      setState(() => _query = query);
      _showToolbar();
    }

    if (query.isEmpty) return apply();
    _debounce = Timer(_searchDebounce, apply);
  }

  /// Whether [list] can be searched now. If not, starts building the missing
  /// text and rebuilds when it is done.
  bool _prepareSearch(List<EpisodeWithState> list) {
    if (identical(list, _indexed)) return true;
    if (_indexing) return false;
    final missing = _search.missing(list.map((i) => i.episode));
    final built = missing.isEmpty
        ? const <String>[]
        : ref.read(searchTextBuilderProvider)(missing);
    if (built is List<String>) {
      _search.add(missing, built);
      _indexed = list;
      return true;
    }
    _indexing = true;
    unawaited(_addWhenBuilt(missing, built));
    return false;
  }

  Future<void> _addWhenBuilt(
    List<Episode> episodes,
    Future<List<String>> texts,
  ) async {
    try {
      _search.add(episodes, await texts);
    } on Object catch (e, stack) {
      _log.warning('Could not prepare episode search', e, stack);
      _search.add(
        episodes,
        EpisodeSearch.textsOf([
          for (final e in episodes) e.copyWith(contentHtml: ''),
        ]),
      );
    }
    _indexing = false;
    if (mounted) setState(() {});
  }

  /// [list] (newest first) filtered by the query and in the chosen order.
  /// Undated episodes stay last either way.
  List<EpisodeWithState> _visible(
    List<EpisodeWithState> list,
    List<String> terms,
  ) {
    final found = terms.isEmpty
        ? list
        : [
            for (final item in list)
              if (_search.matches(item.episode, terms)) item,
          ];
    if (!_oldestFirst) return found;
    return [
      ...found.reversed.where((i) => i.episode.publishedAt != null),
      ...found.where((i) => i.episode.publishedAt == null),
    ];
  }

  @override
  void initState() {
    super.initState();
    final hint = widget.hint;
    if (hint != null && _feedUrl.isNotEmpty) {
      unawaited(
        ref
            .read(podcastRepositoryProvider)
            .ensurePodcast(
              Podcast(
                feedUrl: _feedUrl,
                itunesId: hint.itunesId,
                title: hint.title,
                author: hint.author,
                artworkUrl: hint.artworkUrl,
              ),
            ),
      );
    }
  }

  Future<void> _pullToRefresh() async {
    final messenger = ScaffoldMessenger.of(context);
    final accessible = MediaQuery.accessibleNavigationOf(context);
    final bottomOffset = AppSnackBarScope.readBottomOffset(context);
    final l10n = context.l10n;
    final result = await ref.read(podcastRepositoryProvider).refresh(_feedUrl);
    if (!mounted) return;
    ref.read(isOfflineProvider.notifier).reportResult(result);
    if (result is Ok && ref.read(refreshOnOpenProvider(_feedUrl)).hasError) {
      ref.invalidate(refreshOnOpenProvider(_feedUrl));
    }
    if (result case Err(:final failure)) {
      showAppSnackBar(
        messenger,
        failureMessage(l10n, failure),
        accessible: accessible,
        bottomOffset: bottomOffset,
      );
    }
  }

  double _expandedHeight(BuildContext context, double width) {
    final largeText = MediaQuery.textScalerOf(context).scale(1.0) > 1.3;
    final stackHeader = width < 380 || largeText;
    if (!stackHeader) return 320;
    final scaler = MediaQuery.textScalerOf(context);
    final titleLine = scaler.scale(24 * 1.33);
    final authorLine = scaler.scale(14 * 1.43);
    return math.max(
      320.0,
      kToolbarHeight +
          Sizes.artDetail +
          Space.md +
          titleLine * 3 +
          Space.xs +
          authorLine +
          Space.lg,
    );
  }

  @override
  Widget build(BuildContext context) {
    final feedUrl = _feedUrl;
    if (feedUrl.isEmpty) {
      return Scaffold(
        appBar: AppBar(),
        body: EmptyState(
          icon: Icons.podcasts_rounded,
          title: context.l10n.podcastInvalidUrlTitle,
          message: context.l10n.podcastInvalidUrlMessage,
        ),
      );
    }
    final podcast = ref.watch(podcastProvider(feedUrl)).value;
    final episodes = ref.watch(episodesProvider(feedUrl));
    final refresh = ref.watch(refreshOnOpenProvider(feedUrl));
    final hint = widget.hint;
    final title = podcast?.title ?? hint?.title ?? '';
    final author = podcast?.author ?? hint?.author ?? '';
    final artwork = podcast?.artworkUrl ?? hint?.artworkUrl;
    final itunesId = podcast?.itunesId ?? hint?.itunesId;
    final heroTag =
        widget.heroTag ?? (itunesId != null ? 'art-$itunesId' : 'art-$feedUrl');
    final list = episodes.value ?? const <EpisodeWithState>[];

    // Prepared as soon as the search opens, before anything is typed.
    final ready = !_searchOpen || _prepareSearch(list);
    final terms = EpisodeSearch.termsOf(_query);
    final preparing = !ready && terms.isNotEmpty;
    final visible = preparing
        ? const <EpisodeWithState>[]
        : _visible(list, terms);

    final Widget body;
    if (preparing) {
      body = const SliverToBoxAdapter(child: SearchPreparing());
    } else if (list.isNotEmpty && visible.isEmpty) {
      final noTitle = context.l10n.podcastNoMatchesTitle;
      final message = context.l10n.podcastNoMatchesMessage(_query.trim());
      body = SliverToBoxAdapter(
        // One labelled node: a live region without a label is not announced.
        child: Semantics(
          container: true,
          liveRegion: true,
          label: [noTitle, message].join('\n'),
          child: ExcludeSemantics(
            child: EmptyState(
              icon: Icons.search_off_rounded,
              title: noTitle,
              message: message,
            ),
          ),
        ),
      );
    } else if (list.isNotEmpty) {
      body = SliverList.builder(
        itemCount: visible.length,
        itemBuilder: (context, i) => EpisodeListItem(
          key: ValueKey(visible[i].episode.id),
          item: visible[i],
        ),
      );
    } else if (refresh.hasError) {
      body = SliverFillRemaining(
        hasScrollBody: false,
        child: ErrorState(
          error: refresh.error!,
          onRetry: () => ref.invalidate(refreshOnOpenProvider(feedUrl)),
        ),
      );
    } else if (refresh.isLoading || episodes.isLoading) {
      body = const SliverToBoxAdapter(
        child: SizedBox(height: 480, child: LoadingSkeleton()),
      );
    } else {
      body = SliverFillRemaining(
        hasScrollBody: false,
        child: EmptyState(
          icon: Icons.podcasts_rounded,
          title: context.l10n.podcastNoEpisodesTitle,
          message: context.l10n.podcastNoEpisodesMessage,
        ),
      );
    }

    // Back closes the search first, but only on the page that is on top: a
    // hidden tab or a page under the player leaves back alone.
    final closesSearch =
        _searchOpen &&
        TickerMode.valuesOf(context).enabled &&
        !(PlayerPanelScope.maybeOf(context)?.coversPages ?? false);

    final showModel =
        podcast ??
        Podcast(
          feedUrl: feedUrl,
          title: title,
          author: author,
          artworkUrl: artwork,
          itunesId: itunesId,
        );
    final width = MediaQuery.sizeOf(context).width;
    final expandedHeight = _expandedHeight(context, width);
    final l10n = context.l10n;

    final scaffold = Scaffold(
      body: HapticRefreshIndicator(
        onRefresh: _pullToRefresh,
        child: FoldSplitScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          header: [
            _CollapsingPodcastAppBar(
              title: title,
              author: author,
              artworkUrl: artwork,
              heroTag: heroTag,
              expandedHeight: expandedHeight,
              actions: [
                if (title.isNotEmpty)
                  IconButton(
                    tooltip: l10n.shareTooltip,
                    icon: const Icon(Icons.share_rounded),
                    onPressed: () {
                      final url = showModel.websiteUrl ?? feedUrl;
                      unawaited(
                        ref
                            .read(shareServiceProvider)
                            .share('${showModel.title}\n$url', subject: title),
                      );
                    },
                  ),
                if (podcast != null)
                  IconButton(
                    tooltip: l10n.podcastSettingsTitle,
                    icon: const Icon(Icons.tune_rounded),
                    onPressed: () => unawaited(
                      showPodcastDownloadSettingsSheet(context, podcast),
                    ),
                  ),
                PopupMenuButton<_PodcastMenuAction>(
                  tooltip: l10n.queueOptions,
                  onSelected: (action) {
                    switch (action) {
                      case _PodcastMenuAction.markAllPlayed:
                        unawaited(
                          PlayedActions.of(context, ref).markAllPlayed(feedUrl),
                        );
                      case _PodcastMenuAction.openWebsite:
                        if (showModel.websiteUrl case final url?) {
                          unawaited(openExternalLink(context, url));
                        }
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: _PodcastMenuAction.markAllPlayed,
                      child: Text(l10n.podcastMarkAllPlayed),
                    ),
                    if (showModel.websiteUrl != null)
                      PopupMenuItem(
                        value: _PodcastMenuAction.openWebsite,
                        child: Text(l10n.podcastWebsite),
                      ),
                  ],
                ),
              ],
            ),
            SliverToBoxAdapter(
              child: _HeaderActions(
                feedUrl: feedUrl,
                podcast: showModel,
                title: title,
                description: podcast?.description ?? '',
                websiteUrl: podcast?.websiteUrl,
              ),
            ),
          ],
          slivers: [
            if (list.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: EpisodeListToolbar(
                  key: _toolbarKey,
                  total: list.length,
                  matches: terms.isEmpty || preparing ? null : visible.length,
                  oldestFirst: _oldestFirst,
                  searchOpen: _searchOpen,
                  controller: _searchText,
                  onToggleSearch: _toggleSearch,
                  onQueryChanged: _onQueryChanged,
                  onToggleSort: () =>
                      setState(() => _oldestFirst = !_oldestFirst),
                ),
              ),
              const SliverToBoxAdapter(child: OfflineBanner()),
              if (refresh.hasError)
                SliverToBoxAdapter(
                  child: RefreshFailedCard(
                    error: refresh.error!,
                    onRetry: refresh.isLoading
                        ? null
                        : () => ref.invalidate(refreshOnOpenProvider(feedUrl)),
                  ),
                ),
            ] else
              const SliverToBoxAdapter(child: OfflineBanner()),
            body,
            SliverToBoxAdapter(
              child: SizedBox(
                height: _searchOpen
                    ? MediaQuery.sizeOf(context).height * 0.6
                    : Space.xxxl,
              ),
            ),
          ],
        ),
      ),
    );
    return PopScope(
      canPop: !closesSearch,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && closesSearch) _toggleSearch();
      },
      child: scaffold,
    );
  }
}

enum _PodcastMenuAction { markAllPlayed, openWebsite }

/// Collapsing header with parallax, Hero artwork target, and fading toolbar
/// title (DESIGN_SYSTEM 9.2 & 11.4).
class _CollapsingPodcastAppBar extends StatelessWidget {
  const _CollapsingPodcastAppBar({
    required this.title,
    required this.author,
    required this.artworkUrl,
    required this.heroTag,
    required this.expandedHeight,
    required this.actions,
  });

  final String title;
  final String author;
  final String? artworkUrl;
  final String heroTag;
  final double expandedHeight;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final reduceMotion = context.reduceMotion;
    final width = MediaQuery.sizeOf(context).width;
    final largeText = MediaQuery.textScalerOf(context).scale(1.0) > 1.3;
    final stackHeader = width < 380 || largeText;
    final artworkLabel = title.trim().isEmpty
        ? null
        : context.l10n.artworkSemanticLabel(title);

    return SliverAppBar(
      pinned: true,
      expandedHeight: expandedHeight,
      surfaceTintColor: Colors.transparent,
      actions: actions,
      title: _CollapsingTitle(title: title),
      flexibleSpace: LayoutBuilder(
        builder: (context, constraints) {
          final settings = context
              .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
          final minExtent = settings?.minExtent ?? kToolbarHeight;
          final maxExtent = settings?.maxExtent ?? expandedHeight;
          final delta = maxExtent - minExtent;
          final current = settings?.currentExtent ?? constraints.maxHeight;
          final c = delta <= 0
              ? 1.0
              : ((maxExtent - current) / delta).clamp(0.0, 1.0);
          final artT = (c / 0.7).clamp(0.0, 1.0);
          final artScale = reduceMotion ? 1.0 : lerpDouble(1.0, 0.6, artT)!;
          final artOpacity = (1.0 - artT).clamp(0.0, 1.0);
          final textParallax = reduceMotion
              ? 0.0
              : -0.5 * (maxExtent - current);

          final artwork = Transform.scale(
            scale: artScale,
            alignment: Alignment.center,
            child: Opacity(
              opacity: artOpacity,
              child: ArtworkImage(
                url: artworkUrl,
                size: Sizes.artDetail,
                radius: Radii.lg,
                heroTag: heroTag,
                semanticLabel: artworkLabel,
              ),
            ),
          );

          final info = Transform.translate(
            offset: Offset(0, textParallax),
            child: Opacity(
              opacity: artOpacity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: context.text.headlineSmall,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (author.isNotEmpty) ...[
                    const SizedBox(height: Space.xs),
                    Text(
                      author,
                      style: context.text.titleMedium?.copyWith(
                        color: colors.primary,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
          );

          return ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Fixed vertical gradient background (DESIGN_SYSTEM 11.4).
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        colors.primaryContainer.withValues(alpha: 0.6),
                        colors.surface,
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: Space.lg,
                  right: Space.lg,
                  bottom: Space.lg,
                  child: stackHeader
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            artwork,
                            const SizedBox(height: Space.md),
                            info,
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            artwork,
                            const SizedBox(width: Space.lg),
                            Expanded(child: info),
                          ],
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CollapsingTitle extends StatelessWidget {
  const _CollapsingTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final settings = context
        .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    final minExtent = settings?.minExtent ?? kToolbarHeight;
    final maxExtent = settings?.maxExtent ?? 320;
    final delta = maxExtent - minExtent;
    final current = settings?.currentExtent ?? minExtent;
    final c = delta <= 0
        ? 1.0
        : ((maxExtent - current) / delta).clamp(0.0, 1.0);
    final opacity = ((c - 0.8) / 0.2).clamp(0.0, 1.0);
    return Opacity(
      opacity: opacity,
      child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}

class _HeaderActions extends ConsumerStatefulWidget {
  const _HeaderActions({
    required this.feedUrl,
    required this.podcast,
    required this.title,
    required this.description,
    required this.websiteUrl,
  });

  final String feedUrl;
  final Podcast podcast;
  final String title;
  final String description;
  final String? websiteUrl;

  @override
  ConsumerState<_HeaderActions> createState() => _HeaderActionsState();
}

class _HeaderActionsState extends ConsumerState<_HeaderActions> {
  bool _busy = false;

  Future<void> _toggle(bool subscribed) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await togglePodcastSubscription(
        context,
        ref,
        podcast: widget.podcast,
        subscribed: subscribed,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final subscribed =
        ref.watch(isSubscribedProvider(widget.feedUrl)).value ?? false;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.lg,
        Space.sm,
        Space.lg,
        Space.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SubscribeButton(
            subscribed: subscribed,
            onPressed: widget.title.isEmpty || _busy
                ? null
                : () => _toggle(subscribed),
          ),
          if (widget.description.isNotEmpty) ...[
            const SizedBox(height: Space.lg),
            _ExpandableText(text: widget.description),
          ],
          if (widget.websiteUrl case final url?)
            TextButton.icon(
              onPressed: () => openExternalLink(context, url),
              icon: const Icon(Icons.open_in_new_rounded),
              label: Text(context.l10n.podcastWebsite),
            ),
        ],
      ),
    );
  }
}

class _ExpandableText extends StatefulWidget {
  const _ExpandableText({required this.text});

  final String text;

  @override
  State<_ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<_ExpandableText> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final style = context.text.bodyMedium;
    final l10n = context.l10n;
    return LayoutBuilder(
      builder: (context, c) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 3,
        )..layout(maxWidth: c.maxWidth);
        final overflows = painter.didExceedMaxLines;
        painter.dispose();

        final textWidget = AnimatedSize(
          duration: context.motion(Durations.medium2),
          curve: Curves.easeInOutCubicEmphasized,
          alignment: Alignment.topCenter,
          child: Text(
            widget.text,
            maxLines: _expanded ? null : 3,
            overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
            style: style,
          ),
        );

        if (!overflows && !_expanded) return textWidget;
        return Semantics(
          button: true,
          expanded: _expanded,
          child: InkWell(
            borderRadius: BorderRadius.circular(Radii.sm),
            onTap: () => setState(() => _expanded = !_expanded),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Sizes.minTouch),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  textWidget,
                  const SizedBox(height: Space.xs),
                  Text(
                    _expanded
                        ? l10n.podcastDescriptionLess
                        : l10n.podcastDescriptionMore,
                    style: context.text.labelLarge?.copyWith(
                      color: context.colors.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Row wired to navigation; playback is wired by the player feature.
class EpisodeListItem extends ConsumerWidget {
  const EpisodeListItem({super.key, required this.item, this.showArtwork});

  final EpisodeWithState item;
  final String? showArtwork;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = item.episode;
    final s = item.state;
    final status = ref.watch(episodePlayStatusProvider(e.id));
    final loaded = ref.watch(
      nowPlayingProvider.select((n) => n.value?.episode.id == e.id),
    );
    final played = s?.played ?? false;
    return EpisodeRow(
      title: e.title,
      description: e.description,
      publishedAt: e.publishedAt,
      duration: item.duration,
      position: s?.position,
      status: played && status == EpisodePlayStatus.idle
          ? EpisodePlayStatus.played
          : status,
      artworkUrl: showArtwork,
      onTap: () =>
          context.push(Routes.episode(e.id, base: Routes.branchOf(context))),
      onPlay: () => togglePlayback(context, ref, e.id),
      onLongPress: () => unawaited(
        showEpisodeActionsSheet(
          context,
          ref,
          episode: e,
          showGoToPodcast: false,
        ),
      ),
      semanticActions: {
        if (!loaded)
          CustomSemanticsAction(
            label: played
                ? context.l10n.episodeMarkUnplayed
                : context.l10n.inboxMarkPlayed,
          ): () => unawaited(
            PlayedActions.of(context, ref).setPlayed(e, played: !played),
          ),
        if (e.publishedAt != null)
          CustomSemanticsAction(
            label: context.l10n.episodeMarkOlderPlayed,
          ): () =>
              unawaited(PlayedActions.of(context, ref).markOlderPlayed(e)),
      },
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DownloadButton(episode: e),
          QueueButton(episodeId: e.id),
        ],
      ),
    );
  }
}

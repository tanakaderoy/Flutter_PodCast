import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/failure_l10n.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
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
import 'package:pod_cast_app/features/podcast/presentation/episode_list_controls.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_button.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:pod_cast_app/ui/components/error_state.dart';
import 'package:pod_cast_app/ui/components/skeleton.dart';
import 'package:pod_cast_app/ui/components/subscribe_button.dart';
import 'package:podcast_core/podcast_core.dart';

final _log = Logger('PodcastScreen');

/// Podcast detail (#3): header, description and episode list.
class PodcastScreen extends ConsumerStatefulWidget {
  const PodcastScreen({super.key, required this.feedUrl, this.hint});

  final String feedUrl;

  /// Search/chart row used to render the header before the feed loads.
  final PodcastSearchResult? hint;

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
  /// text and rebuilds when it is done. Text is kept per episode, so a result
  /// that arrives after the list or query changed is still correct.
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
      // Still searchable, without the notes.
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
    unawaited(AppHaptics.lightImpact());
    final result = await ref.read(podcastRepositoryProvider).refresh(_feedUrl);
    if (!mounted) return;
    // A successful pull clears the notice left by a failed refresh on open.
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
      final title = context.l10n.podcastNoMatchesTitle;
      final message = context.l10n.podcastNoMatchesMessage(_query.trim());
      body = SliverToBoxAdapter(
        // One labelled node: a live region without a label is not announced.
        child: Semantics(
          container: true,
          liveRegion: true,
          label: [title, message].join('\n'),
          child: ExcludeSemantics(
            child: EmptyState(
              icon: Icons.search_off_rounded,
              title: title,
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

    final scaffold = Scaffold(
      body: RefreshIndicator(
        onRefresh: _pullToRefresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverAppBar(
              pinned: true,
              title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [
                if (podcast != null)
                  IconButton(
                    tooltip: context.l10n.podcastSettingsTitle,
                    icon: const Icon(Icons.tune_rounded),
                    constraints: const BoxConstraints(
                      minWidth: Sizes.minTouch,
                      minHeight: Sizes.minTouch,
                    ),
                    onPressed: () => unawaited(
                      showPodcastDownloadSettingsSheet(context, podcast),
                    ),
                  ),
              ],
            ),
            SliverToBoxAdapter(
              child: _Header(
                feedUrl: feedUrl,
                podcast:
                    podcast ??
                    Podcast(
                      feedUrl: feedUrl,
                      title: title,
                      author: author,
                      artworkUrl: artwork,
                      itunesId: hint?.itunesId,
                    ),
                title: title,
                author: author,
                artworkUrl: artwork,
                description: podcast?.description ?? '',
                websiteUrl: podcast?.websiteUrl,
              ),
            ),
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
              // Below the toolbar: a late failure must not move the field.
              if (refresh.hasError)
                SliverToBoxAdapter(
                  child: RefreshFailedCard(
                    error: refresh.error!,
                    onRetry: refresh.isLoading
                        ? null
                        : () => ref.invalidate(refreshOnOpenProvider(feedUrl)),
                  ),
                ),
            ],
            body,
            // Extra room while searching, so a short result list does not
            // scroll the field back down behind the keyboard.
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

class _Header extends ConsumerStatefulWidget {
  const _Header({
    required this.feedUrl,
    required this.podcast,
    required this.title,
    required this.author,
    required this.artworkUrl,
    required this.description,
    required this.websiteUrl,
  });

  final String feedUrl;
  final Podcast podcast;
  final String title;
  final String author;
  final String? artworkUrl;
  final String description;
  final String? websiteUrl;

  @override
  ConsumerState<_Header> createState() => _HeaderState();
}

class _HeaderState extends ConsumerState<_Header> {
  bool _busy = false;

  /// Offers to delete the show's downloads; `false` when there are none or
  /// the user keeps them, `null` when the unfollow is cancelled.
  Future<bool?> _askDeleteDownloads() async {
    final count = await ref
        .read(downloadRepositoryProvider)
        .downloadCountForFeed(widget.feedUrl);
    if (count == 0) return false;
    if (!mounted) return null;
    final l10n = context.l10n;
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(l10n.unfollowDownloadsTitle),
        content: Text(l10n.unfollowDownloadsMessage(count)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.settingsCancelAction),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.unfollowDownloadsKeep),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.unfollowDownloadsDelete),
          ),
        ],
      ),
    );
  }

  Future<void> _toggle(bool subscribed) async {
    if (_busy) return;
    setState(() => _busy = true);
    final library = ref.read(libraryControllerProvider);
    final messenger = ScaffoldMessenger.of(context);
    final accessible = MediaQuery.accessibleNavigationOf(context);
    final bottomOffset = AppSnackBarScope.readBottomOffset(context);
    final l10n = context.l10n;
    try {
      if (subscribed) {
        unawaited(AppHaptics.lightImpact());
        final deleteDownloads = await _askDeleteDownloads();
        if (deleteDownloads == null) return;
        await library.unsubscribe(widget.feedUrl);
        if (deleteDownloads) {
          await ref
              .read(downloadManagerProvider)
              .removeForPodcast(widget.feedUrl);
        }
      } else {
        unawaited(AppHaptics.mediumImpact());
        await library.subscribe(widget.podcast);
        showAppSnackBar(
          messenger,
          l10n.podcastFollowingSnack(widget.podcast.title),
          accessible: accessible,
          bottomOffset: bottomOffset,
        );
      }
    } on Object catch (e) {
      _log.warning('Could not update subscription for ${widget.feedUrl}', e);
      showAppSnackBar(
        messenger,
        l10n.podcastSubscribeFailed,
        accessible: accessible,
        bottomOffset: bottomOffset,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final subscribed =
        ref.watch(isSubscribedProvider(widget.feedUrl)).value ?? false;
    final width = MediaQuery.sizeOf(context).width;
    final largeText = MediaQuery.textScalerOf(context).scale(1.0) > 1.3;
    final stackHeader = width < 380 || largeText;
    final artworkLabel = widget.title.trim().isEmpty
        ? null
        : context.l10n.artworkSemanticLabel(widget.title);
    final artwork = ArtworkImage(
      url: widget.artworkUrl,
      size: Sizes.artDetail,
      semanticLabel: artworkLabel,
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            widget.title,
            style: context.text.headlineSmall,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(height: Space.xs),
        Text(
          widget.author,
          style: context.text.bodyMedium?.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (stackHeader) ...[
            artwork,
            const SizedBox(height: Space.md),
            info,
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                artwork,
                const SizedBox(width: Space.lg),
                Expanded(child: info),
              ],
            ),
          const SizedBox(height: Space.lg),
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

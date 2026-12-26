import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/open_detail.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/network/http_providers.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/async_value_view.dart';
import 'package:pod_cast_app/features/discover/presentation/discover_providers.dart'
    hide SearchController;
import 'package:pod_cast_app/features/discover/presentation/open_podcast.dart';
import 'package:pod_cast_app/features/downloads/presentation/download_button.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/features/player/presentation/play_actions.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/features/podcast/presentation/episode_actions_sheet.dart';
import 'package:pod_cast_app/features/podcast/presentation/podcast_actions_sheet.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_button.dart';
import 'package:pod_cast_app/ui/components/account_action.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:pod_cast_app/ui/components/haptic_controls.dart';
import 'package:pod_cast_app/ui/components/offline_banner.dart';
import 'package:pod_cast_app/ui/components/podcast_card.dart';
import 'package:podcast_core/podcast_core.dart';

/// Podcast & episode search (DESIGN_SYSTEM 8.6 & 11.3):
/// SearchAnchor.bar with recent searches, category chips, debounced
/// suggestions, and Podcasts / Episodes results toggle.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, this.initialQuery});

  final String? initialQuery;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final SearchController _anchor = SearchController();
  final _scroll = ScrollController();

  static const _suggestDebounce = Duration(milliseconds: 300);
  Timer? _suggestTimer;
  String _suggestTerm = '';
  final ValueNotifier<List<PodcastSearchResult>> _suggestions = ValueNotifier(
    const [],
  );

  @override
  void initState() {
    super.initState();
    final q = widget.initialQuery;
    if (q != null && q.trim().isNotEmpty) {
      _anchor.text = q;
      Future.microtask(() {
        if (mounted) {
          unawaited(ref.read(searchControllerProvider.notifier).submit(q));
        }
      });
    }
  }

  @override
  void didUpdateWidget(SearchScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialQuery != oldWidget.initialQuery) {
      final q = widget.initialQuery ?? '';
      _anchor.value = TextEditingValue(
        text: q,
        selection: TextSelection.collapsed(offset: q.length),
      );
      Future.microtask(() {
        if (mounted) {
          unawaited(ref.read(searchControllerProvider.notifier).submit(q));
        }
      });
    }
  }

  @override
  void dispose() {
    _suggestTimer?.cancel();
    _suggestions.dispose();
    _anchor.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _submitQuery(String query) {
    final trimmed = query.trim();
    if (_anchor.isOpen) _anchor.closeView(trimmed);
    if (trimmed.isNotEmpty) {
      unawaited(ref.read(recentSearchesProvider.notifier).add(trimmed));
    }
    unawaited(ref.read(searchControllerProvider.notifier).submit(trimmed));
  }

  void _selectCategory(ChartGenre genre) {
    if (_anchor.isOpen) _anchor.closeView('');
    ref.read(chartGenreProvider.notifier).select(genre);
    context.go(Routes.home);
  }

  void _scheduleSuggestions(String term) {
    if (term == _suggestTerm) return;
    _suggestTerm = term;
    _suggestTimer?.cancel();
    _suggestTimer = Timer(_suggestDebounce, () async {
      final result = await ref.read(itunesApiProvider).search(term, limit: 8);
      if (!mounted || _suggestTerm != term) return;
      _suggestions.value = switch (result) {
        Ok(:final value) => value.take(8).toList(),
        Err() => const <PodcastSearchResult>[],
      };
    });
  }

  Iterable<Widget> _buildSuggestions(
    BuildContext viewContext,
    SearchController controller,
  ) {
    final l10n = context.l10n;
    final trimmed = controller.text.trim();
    if (trimmed.isEmpty) {
      _suggestTimer?.cancel();
      _suggestTimer = null;
      _suggestTerm = '';
      return [
        Consumer(
          builder: (context, ref, _) {
            final recent = ref.watch(recentSearchesProvider);
            if (recent.isEmpty) return const SizedBox.shrink();
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.lg,
                    Space.md,
                    Space.lg,
                    Space.xs,
                  ),
                  child: Semantics(
                    header: true,
                    child: Text(
                      l10n.searchRecentHeading,
                      style: context.text.titleSmall?.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                for (final entry in recent)
                  Dismissible(
                    key: ValueKey('recent-$entry'),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      color: context.colors.errorContainer,
                      alignment: AlignmentDirectional.centerEnd,
                      padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                      child: Icon(
                        Icons.delete_outline_rounded,
                        color: context.colors.onErrorContainer,
                      ),
                    ),
                    onDismissed: (_) => unawaited(
                      ref.read(recentSearchesProvider.notifier).remove(entry),
                    ),
                    child: ListTile(
                      leading: const Icon(Icons.history_rounded),
                      title: Text(
                        entry,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: IconButton(
                        tooltip: l10n.searchFillQueryTooltip,
                        icon: const Icon(Icons.north_west_rounded),
                        onPressed: () {
                          controller.text = entry;
                          controller.selection = TextSelection.collapsed(
                            offset: entry.length,
                          );
                        },
                      ),
                      onTap: () => _submitQuery(entry),
                    ),
                  ),
              ],
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.lg,
            Space.lg,
            Space.lg,
            Space.sm,
          ),
          child: Semantics(
            header: true,
            child: Text(
              l10n.searchBrowseCategories,
              style: context.text.titleSmall?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
          child: Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final genre in ChartGenre.values)
                ActionChip(
                  label: Text(l10n.chartCategory(genre.name)),
                  onPressed: () => _selectCategory(genre),
                ),
            ],
          ),
        ),
      ];
    }

    _scheduleSuggestions(trimmed);
    return [
      ValueListenableBuilder<List<PodcastSearchResult>>(
        valueListenable: _suggestions,
        builder: (_, suggestions, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final r in suggestions)
              ListTile(
                leading: ArtworkImage(
                  url: r.artworkUrl,
                  size: 40,
                  radius: Radii.sm,
                ),
                title: Text(
                  r.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [r.author, ?r.genre].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () {
                  if (controller.isOpen) controller.closeView(r.title);
                  unawaited(
                    ref.read(recentSearchesProvider.notifier).add(trimmed),
                  );
                  if (mounted) openSearchResult(context, r);
                },
              ),
          ],
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(tabReselectProvider, (_, next) {
      if (next.$1 == 1 && _scroll.hasClients) {
        _scroll.animateTo(
          0,
          duration: context.motion(Durations.medium4),
          curve: Easing.emphasizedDecelerate,
        );
      }
    });
    final search = ref.watch(searchControllerProvider);
    final controller = ref.read(searchControllerProvider.notifier);
    final recent = ref.watch(recentSearchesProvider);
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.medium;
    final l10n = context.l10n;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.lg,
                Space.sm,
                Space.lg,
                Space.sm,
              ),
              child: SearchAnchor.bar(
                searchController: _anchor,
                isFullScreen: !wide,
                viewConstraints: const BoxConstraints(
                  minWidth: 360,
                  maxWidth: 480,
                  minHeight: 240,
                  maxHeight: 480,
                ),
                barHintText: l10n.searchHint,
                barLeading: const Icon(Icons.search_rounded),
                barTrailing: [
                  ListenableBuilder(
                    listenable: _anchor,
                    builder: (context, _) => _anchor.text.isNotEmpty
                        ? IconButton(
                            tooltip: l10n.commonClear,
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () {
                              _anchor.clear();
                              controller.onQueryChanged('');
                            },
                          )
                        : AccountAction(
                            onPressed: () => context.push(Routes.settings),
                          ),
                  ),
                ],
                viewTrailing: [
                  ListenableBuilder(
                    listenable: _anchor,
                    builder: (context, _) => _anchor.text.isNotEmpty
                        ? IconButton(
                            tooltip: l10n.commonClear,
                            icon: const Icon(Icons.close_rounded),
                            onPressed: _anchor.clear,
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
                onSubmitted: _submitQuery,
                suggestionsBuilder: _buildSuggestions,
              ),
            ),
            const OfflineBanner(),
            Expanded(
              child: search.term.isEmpty
                  ? _EmptySearchBody(
                      controller: _scroll,
                      recent: recent,
                      onSelectRecent: _submitQuery,
                      onFillRecent: (q) {
                        _anchor.text = q;
                        _anchor.selection = TextSelection.collapsed(
                          offset: q.length,
                        );
                        _anchor.openView();
                      },
                      onRemoveRecent: (q) => unawaited(
                        ref.read(recentSearchesProvider.notifier).remove(q),
                      ),
                      onSelectCategory: _selectCategory,
                    )
                  : Column(
                      children: [
                        _ResultsHeader(
                          term: search.term,
                          mode: search.mode,
                          onModeChanged: controller.setMode,
                        ),
                        Expanded(
                          child: switch (search.mode) {
                            SearchMode.podcasts => _PodcastResultsView(
                              term: search.term,
                              results: search.results,
                              scrollController: _scroll,
                              onRetry: () => controller.submit(search.term),
                            ),
                            SearchMode.episodes => _EpisodeResultsView(
                              term: search.term,
                              results: search.episodeResults,
                              scrollController: _scroll,
                              onRetry: () => controller.submit(search.term),
                            ),
                          },
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptySearchBody extends StatelessWidget {
  const _EmptySearchBody({
    required this.controller,
    required this.recent,
    required this.onSelectRecent,
    required this.onFillRecent,
    required this.onRemoveRecent,
    required this.onSelectCategory,
  });

  final ScrollController controller;
  final List<String> recent;
  final ValueChanged<String> onSelectRecent;
  final ValueChanged<String> onFillRecent;
  final ValueChanged<String> onRemoveRecent;
  final ValueChanged<ChartGenre> onSelectCategory;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListView(
      controller: controller,
      padding: const EdgeInsets.only(bottom: Space.xxl),
      children: [
        if (recent.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.lg,
              Space.md,
              Space.lg,
              Space.xs,
            ),
            child: Semantics(
              header: true,
              child: Text(
                l10n.searchRecentHeading,
                style: context.text.titleSmall?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
          for (final entry in recent)
            Dismissible(
              key: ValueKey('empty-recent-$entry'),
              direction: DismissDirection.endToStart,
              background: Container(
                color: context.colors.errorContainer,
                alignment: AlignmentDirectional.centerEnd,
                padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                child: Icon(
                  Icons.delete_outline_rounded,
                  color: context.colors.onErrorContainer,
                ),
              ),
              onDismissed: (_) => onRemoveRecent(entry),
              child: ListTile(
                leading: const Icon(Icons.history_rounded),
                title: Text(
                  entry,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: l10n.searchFillQueryTooltip,
                  icon: const Icon(Icons.north_west_rounded),
                  onPressed: () => onFillRecent(entry),
                ),
                onTap: () => onSelectRecent(entry),
              ),
            ),
        ] else
          EmptyState(
            icon: Icons.search_rounded,
            title: l10n.searchPromptTitle,
            message: l10n.searchPromptMessage,
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.lg,
            Space.lg,
            Space.lg,
            Space.sm,
          ),
          child: Semantics(
            header: true,
            child: Text(
              l10n.searchBrowseCategories,
              style: context.text.titleSmall?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg),
          child: Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final genre in ChartGenre.values)
                ActionChip(
                  label: Text(l10n.chartCategory(genre.name)),
                  onPressed: () => onSelectCategory(genre),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ResultsHeader extends StatelessWidget {
  const _ResultsHeader({
    required this.term,
    required this.mode,
    required this.onModeChanged,
  });

  final String term;
  final SearchMode mode;
  final ValueChanged<SearchMode> onModeChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.lg,
        Space.xs,
        Space.lg,
        Space.sm,
      ),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Space.md,
          runSpacing: Space.sm,
          children: [
            Text(
              '"$term"', // l10n-ignore: user search query quoted
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.titleMedium,
            ),
            HapticSegmentedButton<SearchMode>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: SearchMode.podcasts,
                  label: Text(l10n.searchModePodcasts),
                ),
                ButtonSegment(
                  value: SearchMode.episodes,
                  label: Text(l10n.searchModeEpisodes),
                ),
              ],
              selected: {mode},
              onSelectionChanged: (s) => onModeChanged(s.first),
            ),
          ],
        ),
      ),
    );
  }
}

class _PodcastResultsView extends ConsumerWidget {
  const _PodcastResultsView({
    required this.term,
    required this.results,
    required this.scrollController,
    required this.onRetry,
  });

  final String term;
  final AsyncValue<List<PodcastSearchResult>> results;
  final ScrollController scrollController;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subs = ref.watch(subscriptionsProvider).value ?? const [];
    final subscribedUrls = {for (final s in subs) s.feedUrl};
    return AsyncValueView(
      value: results,
      onRetry: onRetry,
      data: (list) {
        if (list.isEmpty) {
          return EmptyState(
            icon: Icons.search_off_rounded,
            title: context.l10n.searchNoResultsTitle,
            message: context.l10n.searchNoResultsMessage(term),
            announce: true,
          );
        }
        return Column(
          children: [
            Semantics(
              liveRegion: true,
              label: context.l10n.searchResultsCount(list.length),
              child: const SizedBox.shrink(),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) => GridView.builder(
                  controller: scrollController,
                  padding: const EdgeInsets.all(Space.lg),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 180,
                    mainAxisSpacing: Space.lg,
                    crossAxisSpacing: Space.lg,
                    mainAxisExtent: PodcastCard.gridMainAxisExtent(
                      context: context,
                      maxWidth: c.maxWidth,
                      horizontalPadding: Space.lg,
                      crossAxisSpacing: Space.lg,
                      maxCrossAxisExtent: 180,
                    ),
                  ),
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final r = list[i];
                    final feedUrl = r.feedUrl == null
                        ? null
                        : SafeUrl.canonicalFeedUrl(r.feedUrl!);
                    final subscribed =
                        feedUrl != null && subscribedUrls.contains(feedUrl);
                    return LayoutBuilder(
                      builder: (context, tile) => PodcastCard(
                        width: tile.maxWidth,
                        title: r.title,
                        author: r.author,
                        artworkUrl: r.artworkUrl,
                        subscribed: subscribed,
                        heroTag: 'art-${r.itunesId}',
                        onTap: () => openSearchResult(context, r),
                        onLongPress: feedUrl == null
                            ? null
                            : () => unawaited(
                                showPodcastActionsSheet(
                                  context,
                                  ref,
                                  podcast: Podcast(
                                    feedUrl: feedUrl,
                                    itunesId: r.itunesId,
                                    title: r.title,
                                    author: r.author,
                                    artworkUrl: r.artworkUrl,
                                  ),
                                ),
                              ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _EpisodeResultsView extends ConsumerWidget {
  const _EpisodeResultsView({
    required this.term,
    required this.results,
    required this.scrollController,
    required this.onRetry,
  });

  final String term;
  final AsyncValue<List<EpisodeSearchResult>> results;
  final ScrollController scrollController;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AsyncValueView(
      value: results,
      onRetry: onRetry,
      data: (list) {
        if (list.isEmpty) {
          return EmptyState(
            icon: Icons.search_off_rounded,
            title: context.l10n.searchNoResultsTitle,
            message: context.l10n.searchNoEpisodesMessage(term),
            announce: true,
          );
        }
        return Column(
          children: [
            Semantics(
              liveRegion: true,
              label: context.l10n.searchResultsCount(list.length),
              child: const SizedBox.shrink(),
            ),
            Expanded(
              child: ListView.builder(
                controller: scrollController,
                padding: const EdgeInsets.only(bottom: Space.xxl),
                itemCount: list.length,
                itemBuilder: (context, i) =>
                    _EpisodeSearchTile(result: list[i]),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _EpisodeSearchTile extends ConsumerWidget {
  const _EpisodeSearchTile({required this.result});

  final EpisodeSearchResult result;

  Future<Episode> _ensureStored(WidgetRef ref) async {
    final ep = result.toEpisode();
    await ref
        .read(podcastRepositoryProvider)
        .ensureEpisode(result.toPodcast(), ep);
    return ep;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ep = result.toEpisode();
    final playStatus = ref.watch(episodePlayStatusProvider(ep.id));
    final state = ref.watch(episodeStateProvider(ep.id)).value;
    final played = state?.played ?? false;
    return EpisodeRow(
      title: result.title,
      source: result.podcastTitle,
      publishedAt: result.publishedAt,
      duration: result.duration,
      position: state?.position,
      status: played && playStatus == EpisodePlayStatus.idle
          ? EpisodePlayStatus.played
          : playStatus,
      artworkUrl: result.artworkUrl ?? '',
      onTap: () => unawaited(() async {
        final branch = Routes.branchOf(context);
        final stored = await _ensureStored(ref);
        if (!context.mounted) return;
        openDetail(context, Routes.episode(stored.id, base: branch));
      }()),
      onPlay: () => unawaited(() async {
        final stored = await _ensureStored(ref);
        if (!context.mounted) return;
        await togglePlayback(context, ref, stored.id);
      }()),
      onLongPress: () => unawaited(() async {
        final stored = await _ensureStored(ref);
        if (!context.mounted) return;
        await showEpisodeActionsSheet(
          context,
          ref,
          episode: stored,
          podcast: result.toPodcast(),
        );
      }()),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DownloadButton(
            episode: ep,
            onBeforeDownload: () => _ensureStored(ref),
          ),
          QueueButton(episodeId: ep.id, onBeforeOpen: () => _ensureStored(ref)),
        ],
      ),
    );
  }
}

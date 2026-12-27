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
import 'package:pod_cast_app/core/widgets/top_level_scaffold.dart';
import 'package:pod_cast_app/features/discover/data/charts_repository.dart';
import 'package:pod_cast_app/features/discover/presentation/continue_listening_sliver.dart';
import 'package:pod_cast_app/features/discover/presentation/discover_providers.dart';
import 'package:pod_cast_app/features/discover/presentation/open_podcast.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/features/podcast/presentation/podcast_actions_sheet.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/brand_mark.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';
import 'package:pod_cast_app/ui/components/error_state.dart';
import 'package:pod_cast_app/ui/components/haptic_controls.dart';
import 'package:pod_cast_app/ui/components/podcast_card.dart';
import 'package:pod_cast_app/ui/components/section_header.dart';
import 'package:pod_cast_app/ui/components/skeleton.dart';
import 'package:podcast_core/podcast_core.dart';

/// Discover home: optional "Your shows" row, featured carousel (top 8),
/// optional "Continue listening" row, then the rest of the top chart.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recentShows = ref.watch(recentShowsProvider).value ?? const [];
    final country = ref.watch(storefrontProvider);
    final rawCharts = ref.watch(chartsProvider(null));
    final charts = displayedCharts(rawCharts, country);
    final genre = ref.watch(chartGenreProvider);
    final rawGenreCharts = genre == null
        ? null
        : ref.watch(chartsProvider(genre.id));
    final genreCharts = rawGenreCharts == null
        ? null
        : displayedCharts(rawGenreCharts, country);
    // A retry in flight keeps the saved copy on screen.
    final busy = rawCharts.isLoading || (rawGenreCharts?.isLoading ?? false);
    final hasRecent = recentShows.isNotEmpty;
    return TopLevelScaffold(
      branch: 0,
      title: context.l10n.homeTitle,
      titleWidget: const TanakaCastWordmark(),
      body: (context, controller) => HapticRefreshIndicator(
        onRefresh: () async {
          try {
            await Future.wait([
              ref.refresh(chartsProvider(null).future),
              if (genre != null) ref.refresh(chartsProvider(genre.id).future),
            ]);
          } catch (_) {
            // Rendered by the error states below.
          }
        },
        child: LayoutBuilder(
          builder: (context, c) {
            final chartSlivers = _chartSlivers(
              context,
              ref,
              charts: charts,
              genre: genre,
              genreCharts: genreCharts,
              busy: busy,
              maxWidth: c.maxWidth,
            );
            return CustomScrollView(
              controller: controller,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                if (hasRecent) ...[
                  SliverToBoxAdapter(
                    key: const ValueKey('home-your-shows-header'),
                    child: SectionHeader(
                      title: context.l10n.homeYourShows,
                      onSeeAll: () => context.go(Routes.library),
                    ),
                  ),
                  SliverToBoxAdapter(
                    key: const ValueKey('home-your-shows-row'),
                    child: _YourShowsRow(shows: recentShows),
                  ),
                ],
                _ChartsFadeSliver(
                  phase: _chartPhase(charts),
                  featured: chartSlivers.featured,
                  between: const ContinueListeningSliver(
                    key: ValueKey('home-continue-listening-section'),
                  ),
                  rest: chartSlivers.rest,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

enum _ChartPhase { loading, data, error }

_ChartPhase _chartPhase(AsyncValue<Charts> charts) => switch (charts) {
  AsyncValue<Charts>(hasValue: true) => _ChartPhase.data,
  AsyncValue<Charts>(hasError: true) => _ChartPhase.error,
  _ => _ChartPhase.loading,
};

/// The chart sections, faded in on each phase change, around [between],
/// which doesn't depend on the chart request and so never fades with it.
class _ChartsFadeSliver extends StatefulWidget {
  const _ChartsFadeSliver({
    required this.phase,
    required this.featured,
    required this.between,
    required this.rest,
  });

  final _ChartPhase phase;
  final List<Widget> featured;
  final Widget between;
  final List<Widget> rest;

  @override
  State<_ChartsFadeSliver> createState() => _ChartsFadeSliverState();
}

class _ChartsFadeSliverState extends State<_ChartsFadeSliver>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: 1.0,
  );
  late final CurvedAnimation _opacity = CurvedAnimation(
    parent: _controller,
    curve: Easing.standard,
  );

  @override
  void didUpdateWidget(covariant _ChartsFadeSliver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.phase != oldWidget.phase) {
      _controller.duration = context.motion(Durations.medium1);
      unawaited(_controller.forward(from: 0));
    }
  }

  @override
  void dispose() {
    _opacity.dispose();
    _controller.dispose();
    super.dispose();
  }

  Widget _faded(Key key, List<Widget> slivers) => SliverFadeTransition(
    key: key,
    opacity: _opacity,
    sliver: SliverMainAxisGroup(slivers: slivers),
  );

  @override
  Widget build(BuildContext context) {
    return SliverMainAxisGroup(
      slivers: [
        if (widget.featured.isNotEmpty)
          _faded(const ValueKey('home-charts-featured'), widget.featured),
        widget.between,
        if (widget.rest.isNotEmpty)
          _faded(const ValueKey('home-charts-rest'), widget.rest),
        if (widget.phase == _ChartPhase.data)
          const SliverToBoxAdapter(child: SizedBox(height: Space.xxl)),
      ],
    );
  }
}

/// The chart content: [featured] sits above the local rows, [rest] below.
typedef _ChartSlivers = ({List<Widget> featured, List<Widget> rest});

_ChartSlivers _chartSlivers(
  BuildContext context,
  WidgetRef ref, {
  required AsyncValue<Charts> charts,
  required ChartGenre? genre,
  required AsyncValue<Charts>? genreCharts,
  required bool busy,
  required double maxWidth,
}) {
  return switch (charts) {
    AsyncValue<Charts>(hasValue: true) => _chartDataSlivers(
      context,
      ref,
      charts: charts.requireValue,
      genre: genre,
      genreCharts: genreCharts,
      busy: busy,
      maxWidth: maxWidth,
    ),
    AsyncValue<Charts>(:final error?) => (
      featured: const [],
      rest: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: ErrorState(
            error: error,
            onRetry: () => ref.invalidate(chartsProvider(null)),
          ),
        ),
      ],
    ),
    _ => (
      featured: const [],
      rest: [
        SliverToBoxAdapter(
          child: LoadingSkeleton(
            child: _ChartSkeleton(maxWidth: maxWidth, featured: true),
          ),
        ),
      ],
    ),
  };
}

_ChartSlivers _chartDataSlivers(
  BuildContext context,
  WidgetRef ref, {
  required Charts charts,
  required ChartGenre? genre,
  required AsyncValue<Charts>? genreCharts,
  required bool busy,
  required double maxWidth,
}) {
  final entries = charts.entries;
  final featured = entries.take(8).toList();
  final width = MediaQuery.sizeOf(context).width;
  final carouselHeight = _carouselHeight(context);
  final flexWeights = width < 480 ? const [7, 2] : const [7, 2, 1];

  // Only what needs it, and nothing that is already loading.
  void retry() {
    for (final id in [null, ?genre?.id]) {
      if (needsReload(ref.read(chartsProvider(id)))) {
        ref.invalidate(chartsProvider(id));
      }
    }
  }

  return (
    featured: [
      if (charts.stale)
        SliverToBoxAdapter(
          child: _StaleNotice(busy: busy, onRetry: retry),
        ),
      // No button for the overall chart: pull to refresh reloads it.
      if (entries.isEmpty) const SliverToBoxAdapter(child: _EmptyChart()),
      if (featured.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: SectionHeader(title: context.l10n.homeFeatured),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: carouselHeight,
            child: CarouselView.weighted(
              flexWeights: flexWeights,
              itemSnapping: true,
              enableSplash: false,
              padding: const EdgeInsets.symmetric(horizontal: Space.xs),
              children: [
                for (final e in featured)
                  _FeaturedItem(
                    entry: e,
                    onTap: () => openChartEntry(context, ref, e),
                  ),
              ],
            ),
          ),
        ),
      ],
    ],
    rest: [
      if (entries.length > featured.length) ...[
        SliverToBoxAdapter(
          child: SectionHeader(title: context.l10n.homeTopCharts),
        ),
        SliverToBoxAdapter(
          child: _GenreChips(
            selected: genre,
            onSelected: ref.read(chartGenreProvider.notifier).select,
          ),
        ),
        // All categories carries on below the featured shows; a single
        // category is its own chart, from rank 1.
        ...switch (genreCharts) {
          null => [
            _rankedGrid(
              context,
              ref,
              entries: entries.skip(8).toList(),
              firstRank: 9,
              maxWidth: maxWidth,
            ),
          ],
          AsyncValue<Charts>(hasValue: true, requireValue: final picked) => [
            // One notice is enough when both charts are saved copies.
            if (picked.stale && !charts.stale)
              SliverToBoxAdapter(
                child: _StaleNotice(busy: busy, onRetry: retry),
              ),
            if (picked.entries.isEmpty)
              _holdScroll(context, _EmptyChart(onRetry: retry)),
            _rankedGrid(
              context,
              ref,
              entries: picked.entries,
              firstRank: 1,
              maxWidth: maxWidth,
            ),
          ],
          AsyncValue<Charts>(:final error?) => [
            _holdScroll(context, ErrorState(error: error, onRetry: retry)),
          ],
          _ => [
            _holdScroll(
              context,
              LoadingSkeleton(child: _ChartSkeleton(maxWidth: maxWidth)),
            ),
          ],
        },
      ],
    ],
  );
}

/// Stands in for a category's chart. It is at least a screen tall: anything
/// shorter would pull the scroll position back, moving the chips just tapped.
Widget _holdScroll(BuildContext context, Widget child) => SliverToBoxAdapter(
  child: ConstrainedBox(
    constraints: BoxConstraints(minHeight: MediaQuery.sizeOf(context).height),
    child: Align(alignment: Alignment.topCenter, child: child),
  ),
);

double _carouselHeight(BuildContext context) {
  final wide = MediaQuery.sizeOf(context).width >= Breakpoints.medium;
  final textScale = MediaQuery.textScalerOf(context).scale(1.0);
  return (wide ? 280.0 : 220.0) +
      (textScale > 1.3 ? (textScale - 1.0) * 48.0 : 0.0);
}

/// Shared by the ranked grid and its skeleton, so both lay out alike.
SliverGridDelegate _chartGridDelegate(BuildContext context, double maxWidth) {
  return SliverGridDelegateWithMaxCrossAxisExtent(
    maxCrossAxisExtent: Sizes.artCardMedium + Space.lg,
    mainAxisSpacing: Space.lg,
    crossAxisSpacing: Space.lg,
    mainAxisExtent: PodcastCard.gridMainAxisExtent(
      context: context,
      maxWidth: maxWidth,
      horizontalPadding: Space.lg,
      crossAxisSpacing: Space.lg,
      maxCrossAxisExtent: Sizes.artCardMedium + Space.lg,
      hasRank: true,
    ),
  );
}

Widget _rankedGrid(
  BuildContext context,
  WidgetRef ref, {
  required List<ChartEntry> entries,
  required int firstRank,
  required double maxWidth,
}) {
  return SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: Space.lg),
    sliver: SliverGrid.builder(
      gridDelegate: _chartGridDelegate(context, maxWidth),
      itemCount: entries.length,
      itemBuilder: (context, i) => LayoutBuilder(
        builder: (context, tileConstraints) => PodcastCard(
          width: tileConstraints.maxWidth,
          title: entries[i].title,
          author: entries[i].author,
          artworkUrl: entries[i].artworkUrl,
          rank: firstRank + i,
          heroTag: 'art-${entries[i].itunesId}',
          onTap: () => openChartEntry(context, ref, entries[i]),
          onLongPress: () =>
              unawaited(showChartPodcastActionsSheet(context, ref, entries[i])),
        ),
      ),
    ),
  );
}

class _GenreChips extends StatelessWidget {
  const _GenreChips({required this.selected, required this.onSelected});

  final ChartGenre? selected;
  final ValueChanged<ChartGenre?> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const PageStorageKey('home-chart-genres'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.sm),
      child: Row(
        children: [
          for (final genre in <ChartGenre?>[null, ...ChartGenre.values]) ...[
            if (genre != null) const SizedBox(width: Space.sm),
            HapticFilterChip(
              label: Text(context.l10n.chartCategory(genre?.name ?? 'all')),
              selected: genre == selected,
              onSelected: (_) {
                onSelected(genre);
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyChart extends StatelessWidget {
  const _EmptyChart({this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.podcasts_rounded,
      title: context.l10n.homeChartsEmptyTitle,
      message: context.l10n.homeChartsEmptyMessage,
      actionLabel: onRetry == null ? null : context.l10n.commonRetry,
      onAction: onRetry,
      announce: true,
    );
  }
}

/// Shown above a chart that came from the cache.
class _StaleNotice extends StatelessWidget {
  const _StaleNotice({required this.busy, required this.onRetry});

  /// A retry is in flight.
  final bool busy;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, 0),
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Material(
          color: context.colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(Radii.md),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.lg,
              Space.md,
              Space.sm,
              Space.xs,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.cloud_off_rounded),
                const SizedBox(width: Space.md),
                // Retry sits under the text so large text keeps the width.
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        context.l10n.homeChartsStale,
                        style: context.text.bodyMedium,
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton(
                          onPressed: busy ? null : onRetry,
                          child: busy
                              ? SizedBox.square(
                                  dimension: Space.xl,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    semanticsLabel: context.l10n.commonLoading,
                                  ),
                                )
                              : Text(context.l10n.commonRetry),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _YourShowsRow extends ConsumerWidget {
  const _YourShowsRow({required this.shows});

  final List<Podcast> shows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rowHeight = PodcastCard.rowExtent(context: context);
    return SizedBox(
      height: rowHeight,
      child: ListView.separated(
        key: const PageStorageKey('home-your-shows'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Space.lg),
        itemCount: shows.length,
        separatorBuilder: (_, _) => const SizedBox(width: Space.md),
        itemBuilder: (context, i) {
          final show = shows[i];
          final heroTag = 'art-recent-${show.feedUrl}';
          return PodcastCard(
            key: ValueKey(show.feedUrl),
            width: Sizes.artCardCompact,
            title: show.title,
            author: show.author,
            artworkUrl: show.artworkUrl,
            heroTag: heroTag,
            onTap: () => openDetail(
              context,
              Routes.podcast(
                show.feedUrl,
                itunesId: show.itunesId,
                base: Routes.home,
                heroTag: heroTag,
              ),
            ),
            onLongPress: () =>
                unawaited(showPodcastActionsSheet(context, ref, podcast: show)),
          );
        },
      ),
    );
  }
}

/// Placeholder for the ranked card grid, and above it the featured carousel
/// when the whole chart is still loading.
class _ChartSkeleton extends StatelessWidget {
  const _ChartSkeleton({required this.maxWidth, this.featured = false});

  final double maxWidth;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (featured) ...[
            Skeleton(height: _carouselHeight(context), radius: Radii.lg),
            const SizedBox(height: Space.xl),
          ],
          GridView.builder(
            shrinkWrap: true,
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            gridDelegate: _chartGridDelegate(context, maxWidth),
            itemCount: 6,
            itemBuilder: (context, _) => LayoutBuilder(
              builder: (context, tile) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Skeleton(
                    width: tile.maxWidth,
                    height: tile.maxWidth,
                    radius: Radii.md,
                  ),
                  const SizedBox(height: Space.sm),
                  const Skeleton(height: 16),
                  const SizedBox(height: Space.sm),
                  const Skeleton(width: 80, height: 12),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeaturedItem extends StatelessWidget {
  const _FeaturedItem({required this.entry, required this.onTap});

  final ChartEntry entry;
  final VoidCallback onTap;

  // The scrim is black in both themes, so text on it is always white.
  static const _onScrim = Colors.white;
  static const _textShadow = [
    Shadow(color: Color(0x99000000), blurRadius: 8, offset: Offset(0, 1)),
  ];

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    return LayoutBuilder(
      builder: (context, c) {
        final canTap = c.maxWidth >= Sizes.minTouch;
        final label = context.l10n.podcastCardLabel(entry.title, entry.author);
        return Semantics(
          button: canTap,
          excludeSemantics: !canTap,
          label: canTap ? label : null,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: canTap ? onTap : null,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ArtworkImage(
                    url: entry.artworkUrl,
                    size: c.maxHeight,
                    radius: 0,
                  ),
                  if (c.maxWidth >= 120)
                    Align(
                      alignment: Alignment.bottomLeft,
                      child: SizedBox(
                        width: double.infinity,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                context.podColors.scrim.withValues(alpha: 0),
                                context.podColors.scrim.withValues(alpha: 0.85),
                                context.podColors.scrim,
                              ],
                              stops: const [0, 0.35, 1],
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(
                              Space.lg,
                              Space.xl,
                              Space.lg,
                              Space.lg,
                            ),
                            child: ExcludeSemantics(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    entry.title,
                                    maxLines: textScale > 1.3 ? 1 : 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.text.titleLarge?.copyWith(
                                      color: _onScrim,
                                      shadows: _textShadow,
                                    ),
                                  ),
                                  Text(
                                    entry.author,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.text.bodyMedium?.copyWith(
                                      color: _onScrim,
                                      shadows: _textShadow,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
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

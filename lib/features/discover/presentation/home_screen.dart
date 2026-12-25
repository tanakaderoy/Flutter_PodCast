import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/top_level_scaffold.dart';
import 'package:pod_cast_app/features/discover/data/continue_listening_providers.dart';
import 'package:pod_cast_app/features/discover/presentation/continue_listening_sliver.dart';
import 'package:pod_cast_app/features/discover/presentation/discover_providers.dart';
import 'package:pod_cast_app/features/discover/presentation/open_podcast.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/brand_mark.dart';
import 'package:pod_cast_app/ui/components/error_state.dart';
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
    final charts = ref.watch(topChartsProvider);
    final hasRecent = recentShows.isNotEmpty;
    final hasContinue = ref.watch(
      continueListeningProvider.select((v) => v.value?.isNotEmpty ?? false),
    );
    return TopLevelScaffold(
      branch: 0,
      title: context.l10n.homeTitle,
      titleWidget: const TanakaCastWordmark(),
      body: (context, controller) => RefreshIndicator(
        onRefresh: () async {
          unawaited(AppHaptics.lightImpact());
          try {
            final _ = await ref.refresh(topChartsProvider.future);
          } catch (_) {
            // Rendered by the topChartsProvider error state below.
          }
        },
        child: LayoutBuilder(
          builder: (context, c) {
            final chartSlivers = _chartSlivers(
              context,
              ref,
              charts: charts,
              maxWidth: c.maxWidth,
              hasLocalRows: hasRecent || hasContinue,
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

_ChartPhase _chartPhase(AsyncValue<List<ChartEntry>> charts) =>
    switch (charts) {
      AsyncValue<List<ChartEntry>>(hasValue: true) => _ChartPhase.data,
      AsyncValue<List<ChartEntry>>(hasError: true) => _ChartPhase.error,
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
  required AsyncValue<List<ChartEntry>> charts,
  required double maxWidth,
  required bool hasLocalRows,
}) {
  return switch (charts) {
    AsyncValue<List<ChartEntry>>(hasValue: true) => _chartDataSlivers(
      context,
      ref,
      entries: charts.requireValue,
      maxWidth: maxWidth,
    ),
    AsyncValue<List<ChartEntry>>(:final error?) => (
      featured: const [],
      rest: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: ErrorState(
            error: error,
            onRetry: () => ref.invalidate(topChartsProvider),
          ),
        ),
      ],
    ),
    _ => (
      featured: const [],
      rest: [
        if (hasLocalRows)
          const SliverToBoxAdapter(
            child: LoadingSkeleton(child: _ChartSkeletonRows()),
          )
        else
          const SliverFillRemaining(child: LoadingSkeleton()),
      ],
    ),
  };
}

_ChartSlivers _chartDataSlivers(
  BuildContext context,
  WidgetRef ref, {
  required List<ChartEntry> entries,
  required double maxWidth,
}) {
  final featured = entries.take(8).toList();
  final rest = entries.skip(8).toList();
  final width = MediaQuery.sizeOf(context).width;
  final wide = width >= Breakpoints.medium;
  final textScale = MediaQuery.textScalerOf(context).scale(1.0);
  final carouselHeight =
      (wide ? 280.0 : 220.0) +
      (textScale > 1.3 ? (textScale - 1.0) * 48.0 : 0.0);
  final flexWeights = width < 480 ? const [7, 2] : const [7, 2, 1];
  return (
    featured: [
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
      if (rest.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: SectionHeader(title: context.l10n.homeTopCharts),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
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
            ),
            itemCount: rest.length,
            itemBuilder: (context, i) => LayoutBuilder(
              builder: (context, tileConstraints) => PodcastCard(
                width: tileConstraints.maxWidth,
                title: rest[i].title,
                author: rest[i].author,
                artworkUrl: rest[i].artworkUrl,
                rank: i + 9,
                onTap: () => openChartEntry(context, ref, rest[i]),
              ),
            ),
          ),
        ),
      ],
    ],
  );
}

class _YourShowsRow extends StatelessWidget {
  const _YourShowsRow({required this.shows});

  final List<Podcast> shows;

  @override
  Widget build(BuildContext context) {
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
          return PodcastCard(
            key: ValueKey(show.feedUrl),
            width: Sizes.artCardCompact,
            title: show.title,
            author: show.author,
            artworkUrl: show.artworkUrl,
            onTap: () => context.push(
              Routes.podcast(
                show.feedUrl,
                itunesId: show.itunesId,
                base: Routes.home,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ChartSkeletonRows extends StatelessWidget {
  const _ChartSkeletonRows();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 4; i++) ...[
            if (i > 0) const SizedBox(height: Space.xl),
            const Row(
              children: [
                Skeleton(width: Sizes.artRow, height: Sizes.artRow),
                SizedBox(width: Space.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Skeleton(height: 16),
                      SizedBox(height: Space.sm),
                      Skeleton(width: 120, height: 12),
                    ],
                  ),
                ),
              ],
            ),
          ],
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

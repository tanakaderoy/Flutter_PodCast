import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/async_value_view.dart';
import 'package:pod_cast_app/core/widgets/top_level_scaffold.dart';
import 'package:pod_cast_app/features/discover/presentation/discover_providers.dart';
import 'package:pod_cast_app/features/discover/presentation/open_podcast.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/podcast_card.dart';
import 'package:pod_cast_app/ui/components/section_header.dart';
import 'package:podcast_core/podcast_core.dart';

/// Discover home: featured carousel (top 8) and the rest of the top chart.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final charts = ref.watch(topChartsProvider);
    return TopLevelScaffold(
      branch: 0,
      title: context.l10n.homeTitle,
      body: (context, controller) => AsyncValueView(
        value: charts,
        onRetry: () => ref.invalidate(topChartsProvider),
        data: (entries) => RefreshIndicator(
          onRefresh: () async {
            unawaited(AppHaptics.lightImpact());
            return ref.refresh(topChartsProvider.future);
          },
          child: _ChartsView(entries: entries, controller: controller),
        ),
      ),
    );
  }
}

class _ChartsView extends ConsumerWidget {
  const _ChartsView({required this.entries, required this.controller});

  final List<ChartEntry> entries;
  final ScrollController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final featured = entries.take(8).toList();
    final rest = entries.skip(8).toList();
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.medium;
    return CustomScrollView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (featured.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: SectionHeader(title: context.l10n.homeFeatured),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: wide ? 280 : 220,
              child: CarouselView.weighted(
                flexWeights: const [7, 2, 1],
                itemSnapping: true,
                padding: const EdgeInsets.symmetric(horizontal: Space.xs),
                onTap: (i) => openChartEntry(context, ref, featured[i]),
                children: [for (final e in featured) _FeaturedItem(entry: e)],
              ),
            ),
          ),
        ],
        if (rest.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: SectionHeader(title: context.l10n.homeTopCharts),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: Sizes.artCardMedium + Space.lg,
                mainAxisSpacing: Space.lg,
                crossAxisSpacing: Space.lg,
                childAspectRatio: 0.62,
              ),
              itemCount: rest.length,
              itemBuilder: (context, i) => LayoutBuilder(
                builder: (context, c) => PodcastCard(
                  width: c.maxWidth,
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
        const SliverToBoxAdapter(child: SizedBox(height: Space.xxl)),
      ],
    );
  }
}

class _FeaturedItem extends StatelessWidget {
  const _FeaturedItem({required this.entry});

  final ChartEntry entry;

  // The scrim is black in both themes, so text on it is always white.
  static const _onScrim = Colors.white;
  static const _textShadow = [
    Shadow(color: Color(0x99000000), blurRadius: 8, offset: Offset(0, 1)),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) => Stack(
        fit: StackFit.expand,
        children: [
          ArtworkImage(
            url: entry.artworkUrl,
            size: c.maxHeight,
            radius: 0,
            semanticLabel: context.l10n.artworkSemanticLabel(entry.title),
          ),
          if (c.maxWidth >= 120)
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    context.podColors.scrim.withValues(alpha: 0),
                    context.podColors.scrim.withValues(alpha: 0.55),
                    context.podColors.scrim,
                  ],
                  stops: const [0.25, 0.6, 1],
                ),
              ),
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.title,
                        maxLines: 2,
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
                          color: _onScrim.withValues(alpha: 0.85),
                          shadows: _textShadow,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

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
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= Breakpoints.medium;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final carouselHeight =
        (wide ? 280.0 : 220.0) +
        (textScale > 1.3 ? (textScale - 1.0) * 48.0 : 0.0);
    final flexWeights = width < 480 ? const [7, 2] : const [7, 2, 1];
    return LayoutBuilder(
      builder: (context, c) => CustomScrollView(
        controller: controller,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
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
                    maxWidth: c.maxWidth,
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
          const SliverToBoxAdapter(child: SizedBox(height: Space.xxl)),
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

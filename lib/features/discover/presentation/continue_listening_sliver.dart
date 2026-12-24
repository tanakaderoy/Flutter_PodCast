import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:pod_cast_app/features/discover/data/continue_listening_providers.dart';
import 'package:pod_cast_app/features/discover/domain/continue_listening_repository.dart';
import 'package:pod_cast_app/features/player/presentation/play_actions.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:pod_cast_app/ui/components/section_header.dart';

/// Home's "Continue listening" row. Takes no space when nothing is in
/// progress. Watches the list itself, so progress saves during playback only
/// rebuild this section.
class ContinueListeningSliver extends ConsumerWidget {
  const ContinueListeningSliver({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(continueListeningProvider).value ?? const [];
    if (items.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    final cardWidth = math.min(
      Sizes.resumeCard,
      MediaQuery.sizeOf(context).width - Space.lg * 2,
    );
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: context.l10n.homeContinueListening),
          // At most 10 cards, so they are all built: the row then takes the
          // height of the tallest one at any text scale, and keyed cards keep
          // their state when the order changes.
          SingleChildScrollView(
            key: const PageStorageKey('home-continue-listening'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Space.lg),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Space.md,
                children: [
                  for (final item in items)
                    SizedBox(
                      key: ValueKey(item.episodeId),
                      width: cardWidth,
                      child: _ResumeCard(item: item),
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

class _ResumeCard extends ConsumerWidget {
  const _ResumeCard({required this.item});

  final InProgressEpisode item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.colors;
    final status = ref.watch(episodePlayStatusProvider(item.episodeId));
    final largeText = MediaQuery.textScalerOf(context).scale(1.0) > 1.3;
    final duration = item.duration;
    final known = duration != null && duration > Duration.zero;
    final timeLeft = known
        ? l10n.episodeTimeLeft(formatMinutes(l10n, duration - item.position))
        : null;
    final label = [
      item.title,
      if (item.showTitle.isNotEmpty) item.showTitle,
      ?timeLeft,
    ].join(', ');
    final muted = context.text.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    return Material(
      color: colors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(Radii.lg),
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Semantics(
              container: true,
              button: true,
              label: label,
              hint: l10n.episodeRowHint,
              child: InkWell(
                onTap: () => context.push(
                  Routes.episode(item.episodeId, base: Routes.home),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(Space.md),
                  child: ExcludeSemantics(
                    child: Row(
                      children: [
                        ArtworkImage(url: item.artworkUrl, size: Sizes.artRow),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                maxLines: largeText ? 1 : 2,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.titleSmall,
                              ),
                              if (item.showTitle.isNotEmpty)
                                Text(
                                  item.showTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: muted,
                                ),
                              if (timeLeft != null) ...[
                                const SizedBox(height: Space.xs),
                                Text(timeLeft, style: muted),
                                const SizedBox(height: Space.xs),
                                LinearProgressIndicator(
                                  value:
                                      (item.position.inMilliseconds /
                                              duration!.inMilliseconds)
                                          .clamp(0.0, 1.0),
                                  backgroundColor:
                                      context.podColors.progressTrack,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: Space.sm),
            child: Center(
              child: IconButton.filledTonal(
                tooltip: status.isActive
                    ? l10n.continuePauseTooltip(item.title)
                    : l10n.continuePlayTooltip(item.title),
                onPressed: () => togglePlayback(context, ref, item.episodeId),
                icon: switch (status) {
                  EpisodePlayStatus.loading => const EpisodeLoadingIcon(),
                  EpisodePlayStatus.playing => const Icon(Icons.pause_rounded),
                  _ => const Icon(Icons.play_arrow_rounded),
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

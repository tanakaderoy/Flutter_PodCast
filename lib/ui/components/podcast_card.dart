import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/haptic_controls.dart';

/// Artwork + title + author, no card background (DESIGN_SYSTEM 8.2).
class PodcastCard extends StatelessWidget {
  const PodcastCard({
    super.key,
    required this.title,
    required this.author,
    required this.artworkUrl,
    required this.onTap,
    this.onLongPress,
    this.heroTag,
    this.width = Sizes.artCardCompact,
    this.rank,
    this.subscribed = false,
    this.unplayedCount = 0,
  });

  final String title;
  final String author;
  final String? artworkUrl;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final String? heroTag;
  final double width;
  final int? rank;
  final bool subscribed;

  /// Shown as a count badge in place of the following check when above zero.
  final int unplayedCount;

  /// Computes a grid cell height that fits the square artwork plus scaled text
  /// without overflowing up to 200% text scale.
  static double gridMainAxisExtent({
    required BuildContext context,
    required double maxWidth,
    required double horizontalPadding,
    required double crossAxisSpacing,
    required double maxCrossAxisExtent,
    bool hasRank = false,
  }) {
    final usable = math.max(0.0, maxWidth - horizontalPadding * 2);
    final count = math.max(
      1,
      (usable / (maxCrossAxisExtent + crossAxisSpacing)).ceil(),
    );
    final tileWidth = math.max(
      0.0,
      (usable - crossAxisSpacing * (count - 1)) / count,
    );
    return rowExtent(context: context, width: tileWidth, hasRank: hasRank);
  }

  /// Computes the height needed for a fixed-[width] card (square artwork plus
  /// scaled text) without overflowing up to 200% text scale.
  static double rowExtent({
    required BuildContext context,
    double width = Sizes.artCardCompact,
    bool hasRank = false,
  }) {
    final scaler = MediaQuery.textScalerOf(context);
    final largeText = scaler.scale(1.0) > 1.3;
    final titleLines = largeText ? 1 : 2;
    final titleStyle = context.text.titleSmall;
    final authorStyle = context.text.bodySmall;
    final rankStyle = context.text.headlineSmall;
    final titleLine =
        (titleStyle?.fontSize ?? 14.0) * (titleStyle?.height ?? 1.43);
    final authorLine =
        (authorStyle?.fontSize ?? 12.0) * (authorStyle?.height ?? 1.33);
    final textHeight =
        scaler.scale(titleLine) * titleLines + scaler.scale(authorLine);
    final rankExtra = (hasRank && largeText)
        ? scaler.scale(
            (rankStyle?.fontSize ?? 24.0) * (rankStyle?.height ?? 1.33),
          )
        : 0.0;
    return width + Space.sm + rankExtra + textHeight + Space.sm;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final largeText = MediaQuery.textScalerOf(context).scale(1.0) > 1.3;
    final baseLabel = rank != null
        ? l10n.podcastCardRanked(rank!, title, author)
        : l10n.podcastCardLabel(title, author);
    final followLabel = subscribed
        ? l10n.podcastSubscribedSemantic(baseLabel)
        : baseLabel;
    final semanticLabel = unplayedCount > 0
        ? l10n.podcastUnplayedSemantic(followLabel, unplayedCount)
        : followLabel;
    final textColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: context.text.titleSmall,
          maxLines: largeText ? 1 : 2,
          overflow: TextOverflow.ellipsis,
        ),
        Text(
          author,
          style: context.text.bodySmall?.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
    final rankText = rank == null
        ? null
        : Text(
            '$rank',
            style: context.text.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: context.colors.primary,
            ),
          );

    return Semantics(
      container: true,
      button: true,
      label: semanticLabel,
      customSemanticsActions: {
        CustomSemanticsAction(label: l10n.queueOptions): ?onLongPress,
      },
      child: SizedBox(
        width: width,
        child: HapticInkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(Radii.md),
          child: ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  children: [
                    ArtworkImage(
                      url: artworkUrl,
                      size: width,
                      heroTag: heroTag,
                    ),
                    if (unplayedCount > 0)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: Badge.count(count: unplayedCount, maxCount: 99),
                      )
                    else if (subscribed)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: CircleAvatar(
                          radius: 10,
                          backgroundColor: context.colors.tertiary,
                          child: Icon(
                            Icons.check_rounded,
                            size: 14,
                            color: context.colors.onTertiary,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: Space.sm),
                if (rankText != null && largeText) ...[
                  rankText,
                  textColumn,
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (rankText != null) ...[
                        rankText,
                        const SizedBox(width: Space.sm),
                      ],
                      Expanded(child: textColumn),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

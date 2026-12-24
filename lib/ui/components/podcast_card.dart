import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';

/// Artwork + title + author, no card background (DESIGN_SYSTEM 8.2).
class PodcastCard extends StatelessWidget {
  const PodcastCard({
    super.key,
    required this.title,
    required this.author,
    required this.artworkUrl,
    required this.onTap,
    this.width = Sizes.artCardCompact,
    this.rank,
    this.subscribed = false,
  });

  final String title;
  final String author;
  final String? artworkUrl;
  final VoidCallback onTap;
  final double width;
  final int? rank;
  final bool subscribed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Radii.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              children: [
                ArtworkImage(url: artworkUrl, size: width),
                if (subscribed)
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
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (rank != null) ...[
                  Text(
                    '$rank',
                    style: context.text.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: context.colors.primary,
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: context.text.titleSmall,
                        maxLines: 2,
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
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/chapters/presentation/chapter_providers.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';

/// The playing artwork: the current chapter's image over the episode's, which
/// stays visible while that loads or if it cannot.
class ChapterArtwork extends ConsumerWidget {
  const ChapterArtwork({
    super.key,
    required this.url,
    required this.size,
    this.radius,
    this.semanticLabel,
  });

  /// The episode or show artwork.
  final String? url;
  final double size;
  final double? radius;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chapterUrl = ref.watch(
      currentChapterProvider.select((c) => c?.imageUrl),
    );
    final px = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    return Stack(
      children: [
        ArtworkImage(
          url: url,
          size: size,
          radius: radius,
          semanticLabel: semanticLabel,
        ),
        Positioned.fill(
          child: ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius ?? Radii.md),
              child: AnimatedSwitcher(
                duration: context.motion(Durations.medium2),
                // Keyed by presence only: from one chapter image to the next,
                // the old one stays up until the new one has loaded.
                child: chapterUrl == null
                    ? const SizedBox.shrink()
                    : Image(
                        image: ResizeImage(
                          CachedNetworkImageProvider(chapterUrl),
                          width: px,
                        ),
                        width: size,
                        height: size,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

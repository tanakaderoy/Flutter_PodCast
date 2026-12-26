import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/layout/panes.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/ui/components/brand_mark.dart';

/// Square podcast/episode artwork with placeholder and fade-in
/// (DESIGN_SYSTEM 8.1).
class ArtworkImage extends StatelessWidget {
  const ArtworkImage({
    super.key,
    required this.url,
    required this.size,
    this.radius,
    this.semanticLabel,
    this.heroTag,
  });

  final String? url;
  final double size;
  final double? radius;

  /// `null` excludes the image from semantics (the parent names the show).
  final String? semanticLabel;

  /// Optional Hero tag (DESIGN_SYSTEM 8.2 / 9.2); animates corner radius during
  /// flight and disables Hero when reduced motion is active.
  final String? heroTag;

  static const _steps = [100, 200, 300, 600, 1200];

  /// iTunes artwork URLs encode the size (`600x600bb`); request the smallest
  /// rendition that covers [px].
  static String sizedUrl(String url, int px) {
    final target = _steps.firstWhere((s) => s >= px, orElse: () => 1200);
    return url.replaceFirstMapped(
      RegExp(r'/(\d+)x(\d+)bb\.(jpg|png|webp)$'),
      (m) => '/${target}x${target}bb.${m[3]}',
    );
  }

  double get _radius =>
      radius ??
      (size <= 56
          ? Radii.sm
          : size <= 160
          ? Radii.md
          : Radii.lg);

  @override
  Widget build(BuildContext context) {
    final px = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    final placeholder = _Placeholder(size: size);
    final url = this.url;
    final image = url == null || url.isEmpty
        ? placeholder
        : CachedNetworkImage(
            imageUrl: sizedUrl(url, px),
            width: size,
            height: size,
            fit: BoxFit.cover,
            memCacheWidth: px,
            fadeInDuration: context.motion(Durations.short4),
            placeholder: (_, _) => placeholder,
            errorWidget: (_, _, _) => placeholder,
          );
    final borderColor = context.colors.outlineVariant.withValues(alpha: 0.4);
    final clipped = _ClippedArtwork(
      size: size,
      radius: _radius,
      borderColor: borderColor,
      child: image,
    );
    final tag = heroTag;
    final content = tag == null
        ? clipped
        : HeroMode(
            enabled: !context.reduceMotion,
            child: Hero(
              tag: tag,
              // After a flight the source keeps its placeholder while the
              // opened page covers it. Unfolding shows both side by side, so
              // the artwork has to come back.
              placeholderBuilder: (context, size, child) =>
                  PaneScope.of(context).sideBySide
                  ? child
                  : SizedBox.fromSize(
                      size: size,
                      child: Offstage(child: child),
                    ),
              flightShuttleBuilder:
                  (
                    flightContext,
                    animation,
                    direction,
                    fromHeroContext,
                    toHeroContext,
                  ) {
                    final from = (fromHeroContext.widget as Hero).child;
                    final to = (toHeroContext.widget as Hero).child;
                    final fromRadius = from is _ClippedArtwork
                        ? from.radius
                        : Radii.md;
                    final toRadius = to is _ClippedArtwork
                        ? to.radius
                        : Radii.lg;
                    final source = to is _ClippedArtwork
                        ? to.child
                        : (from is _ClippedArtwork ? from.child : clipped);
                    return AnimatedBuilder(
                      animation: animation,
                      child: source,
                      builder: (context, child) {
                        final r =
                            BorderRadius.lerp(
                              BorderRadius.circular(fromRadius),
                              BorderRadius.circular(toRadius),
                              animation.value,
                            ) ??
                            BorderRadius.circular(toRadius);
                        return Container(
                          foregroundDecoration: BoxDecoration(
                            borderRadius: r,
                            border: Border.all(color: borderColor),
                          ),
                          child: ClipRRect(
                            borderRadius: r,
                            child: FittedBox(fit: BoxFit.cover, child: child),
                          ),
                        );
                      },
                    );
                  },
              child: clipped,
            ),
          );
    final label = semanticLabel;
    return label == null
        ? ExcludeSemantics(child: content)
        : Semantics(image: true, label: label, child: content);
  }
}

class _ClippedArtwork extends StatelessWidget {
  const _ClippedArtwork({
    required this.size,
    required this.radius,
    required this.borderColor,
    required this.child,
  });

  final double size;
  final double radius;
  final Color borderColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final br = BorderRadius.circular(radius);
    return Container(
      foregroundDecoration: BoxDecoration(
        borderRadius: br,
        border: Border.all(color: borderColor),
      ),
      child: ClipRRect(
        borderRadius: br,
        child: SizedBox.square(dimension: size, child: child),
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: context.podColors.artworkPlaceholder,
      child: Center(
        child: TanakaCastMark(
          size: size * 0.42,
          color: context.colors.onSurfaceVariant.withValues(alpha: 0.65),
        ),
      ),
    );
  }
}

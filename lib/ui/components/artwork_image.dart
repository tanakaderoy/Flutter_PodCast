import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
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
  });

  final String? url;
  final double size;
  final double? radius;

  /// `null` excludes the image from semantics (the parent names the show).
  final String? semanticLabel;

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
    final clipped = Container(
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_radius),
        border: Border.all(
          color: context.colors.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(_radius),
        child: SizedBox.square(dimension: size, child: image),
      ),
    );
    final label = semanticLabel;
    return label == null
        ? ExcludeSemantics(child: clipped)
        : Semantics(image: true, label: label, child: clipped);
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

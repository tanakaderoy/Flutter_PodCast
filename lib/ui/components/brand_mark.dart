import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';

/// Container shape for [TanakaCastMark.badge].
enum BrandBadgeShape { roundedSquare, circle }

/// The TanakaCast "Tide-T Broadcast Waveform" emblem.
class TanakaCastMark extends StatelessWidget {
  /// Renders the bare 5-bar emblem at [size] in [color] (defaults to
  /// `context.colors.primary`).
  const TanakaCastMark({
    super.key,
    this.size = 24,
    this.color,
    this.semanticLabel,
  }) : _badge = false,
       shape = BrandBadgeShape.roundedSquare;

  /// Renders the emblem centered at 68% scale inside a tonal
  /// `primaryContainer` badge.
  const TanakaCastMark.badge({
    super.key,
    this.size = 40,
    this.shape = BrandBadgeShape.roundedSquare,
    this.semanticLabel,
  }) : _badge = true,
       color = null;

  final double size;
  final Color? color;
  final BrandBadgeShape shape;
  final String? semanticLabel;
  final bool _badge;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final emblemSize = _badge ? size * 0.68 : size;
    final emblemColor = _badge
        ? colors.onPrimaryContainer
        : (color ?? colors.primary);

    Widget mark = CustomPaint(
      size: Size.square(emblemSize),
      painter: _TanakaCastMarkPainter(color: emblemColor),
    );

    if (_badge) {
      final radius = switch (shape) {
        BrandBadgeShape.circle => Radii.full,
        BrandBadgeShape.roundedSquare =>
          size <= 32 ? Radii.sm : (size <= 56 ? Radii.md : Radii.xl),
      };
      mark = SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: colors.outlineVariant.withValues(alpha: 0.3),
            ),
          ),
          child: Center(child: mark),
        ),
      );
    } else {
      mark = SizedBox.square(dimension: size, child: mark);
    }

    final label = semanticLabel;
    return label == null
        ? ExcludeSemantics(child: mark)
        : Semantics(image: true, label: label, child: mark);
  }
}

/// Horizontal lockup of [TanakaCastMark.badge] and the localized app title.
class TanakaCastWordmark extends StatelessWidget {
  const TanakaCastWordmark({super.key, this.markSize = 28, this.textStyle});

  final double markSize;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TanakaCastMark.badge(size: markSize),
        const SizedBox(width: Space.sm),
        Flexible(
          child: Text(
            context.l10n.appTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                textStyle ??
                context.text.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
          ),
        ),
      ],
    );
  }
}

typedef _BarSpec = ({
  double cx,
  double top,
  double width,
  double height,
  double radius,
});

class _TanakaCastMarkPainter extends CustomPainter {
  const _TanakaCastMarkPainter({required this.color});

  final Color color;

  static const List<_BarSpec> _bars = [
    (cx: 0.136, top: 0.225, width: 0.112, height: 0.170, radius: 0.056),
    (cx: 0.308, top: 0.170, width: 0.136, height: 0.280, radius: 0.068),
    (cx: 0.500, top: 0.170, width: 0.148, height: 0.680, radius: 0.074),
    (cx: 0.692, top: 0.170, width: 0.136, height: 0.280, radius: 0.068),
    (cx: 0.864, top: 0.225, width: 0.112, height: 0.170, radius: 0.056),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final d = size.shortestSide;
    final dx = (size.width - d) / 2;
    final dy = (size.height - d) / 2;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    for (final bar in _bars) {
      final w = bar.width * d;
      final h = bar.height * d;
      final left = dx + (bar.cx * d) - (w / 2);
      final top = dy + (bar.top * d);
      final radius = Radius.circular(bar.radius * d);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(left, top, w, h), radius),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_TanakaCastMarkPainter oldDelegate) =>
      oldDelegate.color != color;
}

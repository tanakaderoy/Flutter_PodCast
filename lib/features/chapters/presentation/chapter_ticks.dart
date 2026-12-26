import 'package:material_ui/material_ui.dart';

/// The theme's slider track with a 2dp notch at each chapter boundary.
class ChapterTickTrackShape extends SliderTrackShape {
  const ChapterTickTrackShape({
    required this.base,
    required this.fractions,
    required this.color,
  });

  final SliderTrackShape base;

  /// Chapter starts as parts of the whole length, from 0 to 1.
  final List<double> fractions;
  final Color color;

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) => base.getPreferredRect(
    parentBox: parentBox,
    offset: offset,
    sliderTheme: sliderTheme,
    isEnabled: isEnabled,
    isDiscrete: isDiscrete,
  );

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    base.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
      textDirection: textDirection,
    );
    final track = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final paint = Paint()..color = color;
    for (final f in fractions) {
      if (f <= 0 || f >= 1) continue;
      final x = textDirection == TextDirection.ltr
          ? track.left + track.width * f
          : track.right - track.width * f;
      context.canvas.drawRect(
        Rect.fromCenter(
          center: Offset(x, track.center.dy),
          width: 2,
          height: track.height,
        ),
        paint,
      );
    }
  }
}

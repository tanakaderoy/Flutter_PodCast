import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Dots and four-point stars flying radially from the center (DESIGN_SYSTEM
/// 9.5): 10 on subscribe, 6 when the Inbox is caught up.
class ParticleBurstPainter extends CustomPainter {
  ParticleBurstPainter({
    required this.progress,
    required this.colors,
    this.count = 10,
    this.startRadius = 0,
  });

  /// Distance from the center the particles start at, to clear what they
  /// burst from.
  final double startRadius;

  final double progress;
  final List<Color> colors;

  final int count;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final rng = math.Random(7);
    final travelT = Easing.emphasizedDecelerate.transform(progress);
    final fade = progress < 0.6 ? 1.0 : (1 - progress) / 0.4;
    final scale = 1 - 0.6 * progress;
    for (var i = 0; i < count; i++) {
      final jitter = (rng.nextDouble() * 2 - 1) * (12 * math.pi / 180);
      final angle = i * 2 * math.pi / count + jitter;
      final distance = startRadius + (24 + rng.nextDouble() * 16) * travelT;
      final pos = center + Offset(math.cos(angle), math.sin(angle)) * distance;
      final paint = Paint()
        ..color = colors[i % colors.length].withValues(alpha: fade);
      if (i % 5 < 3) {
        canvas.drawCircle(pos, 2 * scale, paint);
      } else {
        _star(canvas, pos, 3 * scale, paint);
      }
    }
  }

  void _star(Canvas canvas, Offset c, double r, Paint paint) {
    final path = Path();
    for (var k = 0; k < 8; k++) {
      final rad = k.isEven ? r : r * 0.35;
      final a = k * math.pi / 4 - math.pi / 2;
      final p = c + Offset(math.cos(a), math.sin(a)) * rad;
      k == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path..close(), paint);
  }

  @override
  bool shouldRepaint(ParticleBurstPainter old) => old.progress != progress;
}

import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';

/// Returns an icon matching the configured skip interval (DESIGN_SYSTEM 8.9).
///
/// Uses built-in 5/10/30-second Material icons where available, and falls back
/// to a replay arrow (flipped horizontally for forward) with the seconds label.
Widget skipIcon({required bool forward, required int seconds, double? size}) {
  final builtIn = switch ((forward, seconds)) {
    (false, 5) => Icons.replay_5_rounded,
    (false, 10) => Icons.replay_10_rounded,
    (false, 30) => Icons.replay_30_rounded,
    (true, 5) => Icons.forward_5_rounded,
    (true, 10) => Icons.forward_10_rounded,
    (true, 30) => Icons.forward_30_rounded,
    _ => null,
  };
  if (builtIn != null) return Icon(builtIn, size: size);

  return _CustomSkipIcon(forward: forward, seconds: seconds, size: size);
}

class _CustomSkipIcon extends StatelessWidget {
  const _CustomSkipIcon({
    required this.forward,
    required this.seconds,
    this.size,
  });

  final bool forward;
  final int seconds;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final dim = size ?? IconTheme.of(context).size ?? 24.0;
    final color = IconTheme.of(context).color;
    final arrow = Icon(Icons.replay_rounded, size: dim, color: color);
    final labelSize = (dim * 0.36).clamp(8.0, 12.0);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: dim,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (forward) Transform.flip(flipX: true, child: arrow) else arrow,
            Positioned(
              top: dim * 0.36,
              child: Text(
                '$seconds',
                textScaler: TextScaler.noScaling,
                style: context.text.labelSmall?.copyWith(
                  fontSize: labelSize,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

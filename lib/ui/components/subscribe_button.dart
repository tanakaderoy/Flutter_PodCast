import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';

/// "+ Follow" / "✓ Following" toggle (DESIGN_SYSTEM 9.5 "Subscribe").
///
/// One button that morphs in place: the fill fades to transparent while a 1dp
/// outline appears, the label crossfades as the width animates, the `+`
/// rotates out as the check springs in, and following (not unfollowing) plays
/// a particle burst. Reduced motion swaps instantly with no burst.
class SubscribeButton extends StatefulWidget {
  const SubscribeButton({
    super.key,
    required this.subscribed,
    required this.onPressed,
  });

  final bool subscribed;
  final VoidCallback? onPressed;

  @override
  State<SubscribeButton> createState() => _SubscribeButtonState();
}

class _SubscribeButtonState extends State<SubscribeButton>
    with TickerProviderStateMixin {
  late final AnimationController _morph = AnimationController(
    vsync: this,
    duration: Durations.short4,
    value: widget.subscribed ? 1 : 0,
  );

  /// Unbounded so the bouncy spring can overshoot 1.
  late final AnimationController _check = AnimationController.unbounded(
    vsync: this,
    value: widget.subscribed ? 1 : 0,
  );

  late final AnimationController _burst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );

  @override
  void didUpdateWidget(SubscribeButton old) {
    super.didUpdateWidget(old);
    if (old.subscribed == widget.subscribed) return;
    final target = widget.subscribed ? 1.0 : 0.0;
    if (context.reduceMotion) {
      _morph.value = target;
      _check.value = target;
      return;
    }
    _morph.animateTo(target, curve: Easing.standard);
    _check.animateWith(
      SpringSimulation(Motion.springBouncy, _check.value, target, 0),
    );
    if (widget.subscribed) {
      _burst.forward(from: 0);
    } else {
      _burst.value = 0;
    }
  }

  @override
  void dispose() {
    _morph.dispose();
    _check.dispose();
    _burst.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    final follow = context.l10n.podcastFollowButton;
    final following = context.l10n.podcastFollowingButton;
    final enabled = widget.onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      toggled: widget.subscribed,
      label: widget.subscribed ? following : follow,
      child: AnimatedBuilder(
        animation: _morph,
        builder: (context, _) {
          final t = _morph.value.clamp(0.0, 1.0);
          final rawFg = Color.lerp(scheme.onPrimary, scheme.primary, t)!;
          final rawBg = Color.lerp(scheme.primary, Colors.transparent, t)!;
          final rawBorder = Color.lerp(Colors.transparent, scheme.outline, t)!;
          final fg = enabled ? rawFg : scheme.onSurface.withValues(alpha: 0.38);
          final bg = enabled
              ? rawBg
              : Color.lerp(
                  scheme.onSurface.withValues(alpha: 0.12),
                  Colors.transparent,
                  t,
                )!;
          final border = enabled
              ? rawBorder
              : Color.lerp(
                  Colors.transparent,
                  scheme.onSurface.withValues(alpha: 0.12),
                  t,
                )!;
          return Material(
            clipBehavior: Clip.none,
            color: bg,
            shape: StadiumBorder(
              side: BorderSide(color: border, width: t),
            ),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: widget.onPressed,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: Sizes.minTouch),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                  child: ExcludeSemantics(
                    child: IconTheme.merge(
                      data: IconThemeData(color: fg, size: 20),
                      child: DefaultTextStyle.merge(
                        style: context.text.labelLarge?.copyWith(color: fg),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _icon(t),
                            const SizedBox(width: Space.sm),
                            Flexible(child: _label(follow, following, t)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Sized by the target label only, so the width animates once (via
  /// [AnimatedSize]) while the outgoing label fades out in place.
  Widget _label(String follow, String following, double t) {
    final target = widget.subscribed;
    final fadeIn = target ? t : 1 - t;
    final labels = Stack(
      clipBehavior: Clip.none,
      children: [
        Opacity(
          opacity: fadeIn,
          child: Text(
            target ? following : follow,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (fadeIn < 1)
          Positioned(
            left: 0,
            top: 0,
            child: Opacity(
              opacity: 1 - fadeIn,
              child: Text(
                target ? follow : following,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
      ],
    );
    // AnimatedSize asserts on a zero duration, so skip it for reduced motion.
    if (context.reduceMotion) return labels;
    return AnimatedSize(
      duration: Durations.short4,
      curve: Easing.standard,
      alignment: Alignment.centerLeft,
      child: labels,
    );
  }

  Widget _icon(double t) {
    final scheme = context.colors;
    return SizedBox(
      width: 20,
      height: 20,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Opacity(
            opacity: 1 - t,
            child: Transform.rotate(
              angle: t * math.pi / 2,
              child: const Icon(Icons.add_rounded),
            ),
          ),
          AnimatedBuilder(
            animation: _check,
            builder: (context, child) => Opacity(
              opacity: _check.value.clamp(0.0, 1.0),
              child: Transform.scale(
                scale: math.max(0, _check.value),
                child: child,
              ),
            ),
            child: const Icon(Icons.check_rounded),
          ),
          AnimatedBuilder(
            animation: _burst,
            builder: (context, _) {
              if (!_burst.isAnimating) return const SizedBox.shrink();
              return Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      key: const ValueKey('subscribe-burst'),
                      painter: _BurstPainter(
                        progress: _burst.value,
                        colors: [
                          scheme.primary,
                          scheme.tertiary,
                          scheme.secondary,
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// 10 particles (6 dots, 4 four-point stars) flying radially from the center.
class _BurstPainter extends CustomPainter {
  _BurstPainter({required this.progress, required this.colors});

  final double progress;
  final List<Color> colors;

  static const _count = 10;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final rng = math.Random(7);
    final travelT = Easing.emphasizedDecelerate.transform(progress);
    final fade = progress < 0.6 ? 1.0 : (1 - progress) / 0.4;
    final scale = 1 - 0.6 * progress;
    for (var i = 0; i < _count; i++) {
      final jitter = (rng.nextDouble() * 2 - 1) * (12 * math.pi / 180);
      final angle = i * 2 * math.pi / _count + jitter;
      final distance = (24 + rng.nextDouble() * 16) * travelT;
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
  bool shouldRepaint(_BurstPainter old) => old.progress != progress;
}

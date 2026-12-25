import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/ui/components/particle_burst.dart';

/// Centered illustration + message + one action (DESIGN_SYSTEM 8.12).
/// The circle springs in and the icon floats gently for three cycles.
class EmptyState extends StatefulWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.secondaryActionLabel,
    this.onSecondaryAction,
    this.isError = false,
    this.celebrate = false,
    this.announce = false,
  });

  /// Screen readers announce the title and message when they appear.
  final bool announce;

  /// Plays a small particle burst over the icon once.
  final bool celebrate;

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;

  /// Uses the error container colors.
  final bool isError;

  @override
  State<EmptyState> createState() => _EmptyStateState();
}

class _EmptyStateState extends State<EmptyState> with TickerProviderStateMixin {
  late final AnimationController _enter = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );
  late final AnimationController _burst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (context.reduceMotion) {
      _enter.value = 1;
      return;
    }
    _enter.animateWith(SpringSimulation(Motion.springBouncy, 0, 1, 0));
    // Float for three cycles, then rest.
    _float.repeat(count: 3);
    if (widget.celebrate) _burst.forward();
  }

  @override
  void dispose() {
    _enter.dispose();
    _float.dispose();
    _burst.dispose();
    super.dispose();
  }

  /// The title and message. When announced they are one labelled node: a live
  /// region without a label of its own is not announced. The buttons stay
  /// outside it, so they keep their own focus.
  Widget _text(BuildContext context) {
    final title = Text(
      widget.title,
      style: context.text.titleLarge,
      textAlign: TextAlign.center,
    );
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.announce) title else Semantics(header: true, child: title),
        if (widget.message case final message?) ...[
          const SizedBox(height: Space.sm),
          Text(
            message,
            style: context.text.bodyMedium?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
    if (!widget.announce) return column;
    return Semantics(
      container: true,
      header: true,
      liveRegion: true,
      label: [widget.title, ?widget.message].join('\n'),
      child: ExcludeSemantics(child: column),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final circleColor = widget.isError
        ? colors.errorContainer
        : colors.secondaryContainer;
    final iconColor = widget.isError
        ? colors.onErrorContainer
        : colors.onSecondaryContainer;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedBuilder(
                animation: Listenable.merge([_enter, _float]),
                builder: (context, child) {
                  final scale = 0.8 + 0.2 * _enter.value;
                  final dy =
                      4 *
                      Curves.easeInOutSine.transform(
                        (_float.value * 2 - 1).abs(),
                      );
                  return Transform.translate(
                    offset: Offset(0, dy - 2),
                    child: Transform.scale(scale: scale, child: child),
                  );
                },
                child: AnimatedBuilder(
                  animation: _burst,
                  builder: (context, circle) => _burst.isAnimating
                      ? CustomPaint(
                          key: const ValueKey('caught-up-burst'),
                          foregroundPainter: ParticleBurstPainter(
                            progress: _burst.value,
                            count: 6,
                            // From the circle's edge: inside it they are lost
                            // behind the icon's colors.
                            startRadius: 72,
                            colors: [
                              colors.primary,
                              colors.tertiary,
                              colors.secondary,
                            ],
                          ),
                          child: circle,
                        )
                      : circle!,
                  child: Container(
                    width: 160,
                    height: 160,
                    decoration: BoxDecoration(
                      color: circleColor,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(widget.icon, size: 96, color: iconColor),
                  ),
                ),
              ),
              const SizedBox(height: Space.xl),
              _text(context),
              if (widget.actionLabel != null && widget.onAction != null) ...[
                const SizedBox(height: Space.xl),
                FilledButton.tonal(
                  onPressed: widget.onAction,
                  child: Text(widget.actionLabel!),
                ),
              ],
              if (widget.secondaryActionLabel != null &&
                  widget.onSecondaryAction != null) ...[
                const SizedBox(height: Space.sm),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, Sizes.minTouch),
                  ),
                  onPressed: widget.onSecondaryAction,
                  child: Text(widget.secondaryActionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

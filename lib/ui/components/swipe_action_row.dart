import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';

/// One action behind a [SwipeActionRow].
class SwipeAction {
  const SwipeAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.foreground,
    required this.onInvoke,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color foreground;
  final VoidCallback onInvoke;
}

/// A row with swipe actions (DESIGN_SYSTEM 9.4). A side with one action runs
/// it when released past the threshold; a side with several stays open with a
/// button for each. Pure widget; the caller offers the same actions without
/// swiping (menu, semantics actions), so nothing here is announced.
class SwipeActionRow extends StatefulWidget {
  const SwipeActionRow({
    super.key,
    required this.child,
    this.start = const [],
    this.end = const [],
  });

  final Widget child;

  /// Revealed by dragging from the start edge towards the end.
  final List<SwipeAction> start;

  /// Revealed by dragging from the end edge towards the start.
  final List<SwipeAction> end;

  /// Width of each button of a side that stays open.
  static const actionWidth = 88.0;

  @override
  State<SwipeActionRow> createState() => _SwipeActionRowState();
}

class _SwipeActionRowState extends State<SwipeActionRow>
    with SingleTickerProviderStateMixin {
  /// Offset towards the end edge, in logical pixels.
  late final AnimationController _offset = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  double _width = 0;
  bool _past = false;

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  List<SwipeAction> _side(double offset) =>
      offset > 0 ? widget.start : widget.end;

  double get _threshold => math.min(_width * 0.25, 96);

  /// How far a side can be dragged.
  double _limit(List<SwipeAction> actions) => switch (actions.length) {
    0 => 0,
    1 => _width * 0.6,
    final n => n * SwipeActionRow.actionWidth,
  };

  void _settle(double to) {
    unawaited(
      _offset.animateTo(
        to,
        duration: context.motion(Durations.short4),
        curve: Easing.emphasizedDecelerate,
      ),
    );
  }

  void _onDragUpdate(DragUpdateDetails details) {
    var delta = details.primaryDelta ?? 0;
    if (Directionality.of(context) == TextDirection.rtl) delta = -delta;
    var next = _offset.value + delta;
    next = next.clamp(-_limit(widget.end), _limit(widget.start));
    _offset.value = next;
    final past = _side(next).length == 1 && next.abs() >= _threshold;
    if (past != _past) {
      _past = past;
      if (past) unawaited(AppHaptics.selectionClick());
    }
  }

  void _onDragEnd(DragEndDetails _) {
    final offset = _offset.value;
    final actions = _side(offset);
    _past = false;
    if (actions.length == 1) {
      _settle(0);
      if (offset.abs() >= _threshold) _invoke(actions.single);
    } else if (offset.abs() >= _limit(actions) / 2) {
      _settle(offset.sign * _limit(actions));
    } else {
      _settle(0);
    }
  }

  void _invoke(SwipeAction action) {
    unawaited(AppHaptics.lightImpact());
    _settle(0);
    action.onInvoke();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.start.isNotEmpty || widget.end.isNotEmpty;
    return LayoutBuilder(
      builder: (context, constraints) {
        _width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          excludeFromSemantics: true,
          onHorizontalDragUpdate: enabled ? _onDragUpdate : null,
          onHorizontalDragEnd: enabled ? _onDragEnd : null,
          child: AnimatedBuilder(
            animation: _offset,
            child: widget.child,
            builder: (context, child) {
              final offset = _offset.value;
              final rtl = Directionality.of(context) == TextDirection.rtl;
              final open = offset.abs() > 0.5;
              return Stack(
                children: [
                  if (open)
                    Positioned.fill(
                      child: ExcludeSemantics(
                        child: _Background(
                          actions: _side(offset),
                          atStart: offset > 0,
                          extent: offset.abs(),
                          armed: offset.abs() >= _threshold,
                          onTap: _invoke,
                        ),
                      ),
                    ),
                  Transform.translate(
                    offset: Offset(rtl ? -offset : offset, 0),
                    // While open, a tap on the row only closes it.
                    child: GestureDetector(
                      excludeFromSemantics: true,
                      onTap: open ? () => _settle(0) : null,
                      child: AbsorbPointer(
                        absorbing: open,
                        child: ColoredBox(
                          color: context.colors.surface,
                          child: child,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _Background extends StatelessWidget {
  const _Background({
    required this.actions,
    required this.atStart,
    required this.extent,
    required this.armed,
    required this.onTap,
  });

  final List<SwipeAction> actions;
  final bool atStart;
  final double extent;
  final bool armed;
  final void Function(SwipeAction action) onTap;

  Widget _button(BuildContext context, SwipeAction a, {required bool lit}) {
    final color = lit ? a.color : context.colors.surfaceContainerHigh;
    final foreground = lit ? a.foreground : context.colors.onSurface;
    return SizedBox(
      width: SwipeActionRow.actionWidth,
      child: Material(
        color: color,
        child: InkWell(
          onTap: () => onTap(a),
          child: Padding(
            padding: const EdgeInsets.all(Space.xs),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(a.icon, color: foreground),
                const SizedBox(height: Space.xs),
                Flexible(
                  child: Text(
                    a.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: context.text.labelMedium?.copyWith(
                      color: foreground,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final single = actions.length == 1;
    final color = single && armed
        ? actions.single.color
        : context.colors.surfaceContainerHigh;
    return AnimatedContainer(
      duration: context.motion(Durations.short2),
      color: color,
      alignment: atStart
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final a in actions) _button(context, a, lit: !single || armed),
        ],
      ),
    );
  }
}

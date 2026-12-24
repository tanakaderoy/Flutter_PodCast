import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';

/// Scales its child to 0.92 while pressed and springs back with a slight
/// overshoot (DESIGN_SYSTEM 9.4). Does not consume taps.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child});

  final Widget child;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );

  void _to(double target, SpringDescription spring) {
    if (context.reduceMotion) {
      _c.value = target;
      return;
    }
    _c.animateWith(SpringSimulation(spring, _c.value, target, _c.velocity));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _to(0.92, Motion.springSpatialFast),
      onPointerUp: (_) => _to(1, Motion.springBouncy),
      onPointerCancel: (_) => _to(1, Motion.springBouncy),
      child: ScaleTransition(scale: _c, child: widget.child),
    );
  }
}

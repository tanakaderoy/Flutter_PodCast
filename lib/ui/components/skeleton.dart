import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';

/// Pulsing placeholder block (DESIGN_SYSTEM 8.12).
class Skeleton extends StatelessWidget {
  const Skeleton({
    super.key,
    this.width,
    this.height = 16,
    this.radius = Radii.sm,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: context.podColors.artworkPlaceholder,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// A loading region: appears after 150 ms, pulses opacity 1.0 to 0.5, static
/// with reduced motion. One "Loading" semantics label for the region.
class LoadingSkeleton extends StatefulWidget {
  const LoadingSkeleton({super.key, this.child});

  /// Skeleton layout; defaults to a list of row skeletons.
  final Widget? child;

  @override
  State<LoadingSkeleton> createState() => _LoadingSkeletonState();
}

class _LoadingSkeletonState extends State<LoadingSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  Timer? _delay;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _delay = Timer(const Duration(milliseconds: 150), () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      _pulse.stop();
      _pulse.value = 0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.child ?? const _RowSkeletons();
    return Semantics(
      label: context.l10n.commonLoading,
      container: true,
      child: ExcludeSemantics(
        child: AnimatedOpacity(
          opacity: _visible ? 1 : 0,
          duration: Durations.short2,
          child: RepaintBoundary(
            child: FadeTransition(
              opacity: Tween<double>(begin: 1, end: 0.5).animate(
                CurvedAnimation(parent: _pulse, curve: Easing.standard),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _RowSkeletons extends StatelessWidget {
  const _RowSkeletons();

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(Space.lg),
      itemCount: 6,
      separatorBuilder: (_, _) => const SizedBox(height: Space.xl),
      itemBuilder: (_, _) => const Row(
        children: [
          Skeleton(width: Sizes.artRow, height: Sizes.artRow),
          SizedBox(width: Space.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Skeleton(height: 16),
                SizedBox(height: Space.sm),
                Skeleton(width: 120, height: 12),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

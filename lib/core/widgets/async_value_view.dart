import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/ui/components/error_state.dart';
import 'package:pod_cast_app/ui/components/skeleton.dart';

/// Renders an [AsyncValue] with the design system's loading/error states and
/// a short crossfade from skeleton to content.
class AsyncValueView<T> extends StatelessWidget {
  const AsyncValueView({
    super.key,
    required this.value,
    required this.data,
    this.loading,
    this.onRetry,
  });

  final AsyncValue<T> value;
  final Widget Function(T data) data;
  final Widget? loading;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final Widget child = switch (value) {
      AsyncValue<T>(:final value?, hasValue: true) => KeyedSubtree(
        key: const ValueKey('data'),
        child: data(value),
      ),
      AsyncValue<T>(:final error?) => KeyedSubtree(
        key: const ValueKey('error'),
        child: ErrorState(error: error, onRetry: onRetry),
      ),
      _ => KeyedSubtree(
        key: const ValueKey('loading'),
        child: loading ?? const LoadingSkeleton(),
      ),
    };
    return AnimatedSwitcher(
      duration: context.motion(Durations.medium1),
      switchInCurve: Easing.standard,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, ?current],
      ),
      child: child,
    );
  }
}

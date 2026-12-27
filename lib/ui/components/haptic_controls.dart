import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/haptics/app_haptics.dart';

/// Material controls with the app's haptics built in (DESIGN_SYSTEM 9.6).
/// Use these instead of wiring feedback at each call site.

/// An [InkWell] for rows and cards: a light tick on tap. Its long-press
/// vibration obeys the in-app haptics switch, unlike the framework's.
class HapticInkWell extends StatelessWidget {
  const HapticInkWell({
    super.key,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.borderRadius,
  });

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius? borderRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tap = onTap;
    final longPress = onLongPress;
    return InkWell(
      // The framework's feedback is replaced below; the tap sound stays.
      enableFeedback: false,
      borderRadius: borderRadius,
      onTap: tap == null
          ? null
          : Feedback.wrapForTap(() {
              unawaited(AppHaptics.tick());
              tap();
            }, context),
      onLongPress: longPress == null
          ? null
          : () {
              context.findRenderObject()?.sendSemanticsEvent(
                const LongPressSemanticsEvent(),
              );
              unawaited(AppHaptics.longPress());
              longPress();
            },
      child: child,
    );
  }
}

class HapticSwitchListTile extends StatelessWidget {
  const HapticSwitchListTile({
    super.key,
    required this.value,
    required this.onChanged,
    this.title,
    this.subtitle,
    this.secondary,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? title;
  final Widget? subtitle;
  final Widget? secondary;

  @override
  Widget build(BuildContext context) {
    final changed = onChanged;
    return SwitchListTile(
      value: value,
      title: title,
      subtitle: subtitle,
      secondary: secondary,
      onChanged: changed == null
          ? null
          : (v) {
              unawaited(AppHaptics.toggle());
              changed(v);
            },
    );
  }
}

/// A [RadioGroup] that confirms each pick.
class HapticRadioGroup<T> extends StatelessWidget {
  const HapticRadioGroup({
    super.key,
    required this.groupValue,
    required this.onChanged,
    required this.child,
  });

  final T? groupValue;
  final ValueChanged<T?> onChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) => RadioGroup<T>(
    groupValue: groupValue,
    onChanged: (v) {
      unawaited(AppHaptics.toggle());
      onChanged(v);
    },
    child: child,
  );
}

/// A single-choice [SegmentedButton].
class HapticSegmentedButton<T> extends StatelessWidget {
  const HapticSegmentedButton({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelectionChanged,
    this.showSelectedIcon = true,
  });

  final List<ButtonSegment<T>> segments;
  final Set<T> selected;
  final ValueChanged<Set<T>> onSelectionChanged;
  final bool showSelectedIcon;

  @override
  Widget build(BuildContext context) => SegmentedButton<T>(
    segments: segments,
    selected: selected,
    showSelectedIcon: showSelectedIcon,
    onSelectionChanged: (s) {
      unawaited(AppHaptics.toggle());
      onSelectionChanged(s);
    },
  );
}

/// A [FilterChip] of a single-choice set: silent if already [selected].
/// Selecting one only changes its colors: a checkmark would make it wider and
/// move its neighbours.
class HapticFilterChip extends StatelessWidget {
  const HapticFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final Widget label;
  final bool selected;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) => FilterChip(
    showCheckmark: false,
    label: label,
    selected: selected,
    onSelected: (v) {
      if (!selected) unawaited(AppHaptics.toggle());
      onSelected(v);
    },
  );
}

/// A [ChoiceChip]: silent if already [selected]. Selecting one only changes
/// its colors: a checkmark would make it wider and move its neighbours.
class HapticChoiceChip extends StatelessWidget {
  const HapticChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final Widget label;
  final bool selected;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) => ChoiceChip(
    showCheckmark: false,
    label: label,
    selected: selected,
    onSelected: (v) {
      if (!selected) unawaited(AppHaptics.toggle());
      onSelected(v);
    },
  );
}

/// Pull to refresh with a tap when it triggers.
class HapticRefreshIndicator extends StatelessWidget {
  const HapticRefreshIndicator({
    super.key,
    required this.onRefresh,
    required this.child,
  });

  final RefreshCallback onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: () {
      unawaited(AppHaptics.tap());
      return onRefresh();
    },
    child: child,
  );
}

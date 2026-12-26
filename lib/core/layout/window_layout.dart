import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/widgets.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';

/// How a foldable is held (DESIGN_SYSTEM 7.1).
enum Posture {
  /// Not folded, folded shut, or fully open.
  flat,

  /// Half open with a horizontal fold: view above, touch below.
  tabletop,

  /// A hinge or half-open fold running top to bottom.
  book,
}

/// The fold or hinge the window lies across, if any.
@immutable
class FoldInfo {
  const FoldInfo(this.posture, this.bounds);

  /// Reads [features] of a window of [size]. A posture needs room for a usable
  /// pane on both sides of the fold; without it the window counts as flat.
  factory FoldInfo.from(Size size, List<DisplayFeature> features) {
    for (final f in features) {
      if (f.type != DisplayFeatureType.fold &&
          f.type != DisplayFeatureType.hinge) {
        continue;
      }
      final b = f.bounds;
      // A hinge always hides pixels; a fold only separates when half open.
      final separating =
          f.type == DisplayFeatureType.hinge ||
          f.state == DisplayFeatureState.postureHalfOpened;
      if (!separating) return FoldInfo(Posture.flat, b);
      if (b.width > b.height) {
        final fits =
            b.top >= minPaneExtent && size.height - b.bottom >= minPaneExtent;
        return FoldInfo(fits ? Posture.tabletop : Posture.flat, b);
      }
      final fits =
          b.left >= minPaneExtent && size.width - b.right >= minPaneExtent;
      return FoldInfo(fits ? Posture.book : Posture.flat, b);
    }
    return const FoldInfo(Posture.flat, null);
  }

  static const minPaneExtent = 200.0;

  final Posture posture;

  /// The fold in logical pixels, in window coordinates. A fold has no
  /// thickness, a hinge does.
  final Rect? bounds;
}

/// The one place layouts ask about window size class and posture. Read from
/// [MediaQuery] on every build, so it follows folding and resizing.
///
/// Panes hide the fold they avoid from their children, so inside a pane this
/// describes the pane.
@immutable
class WindowLayout {
  const WindowLayout(this.size, this.fold);

  factory WindowLayout.of(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return WindowLayout(
      size,
      FoldInfo.from(size, MediaQuery.displayFeaturesOf(context)),
    );
  }

  final Size size;
  final FoldInfo fold;

  Posture get posture => fold.posture;
  bool get isTabletop => posture == Posture.tabletop;
  bool get isBook => posture == Posture.book;

  /// A rail would lie across a horizontal fold, and beside a vertical one the
  /// list pane is as narrow as a phone.
  bool get usesRail =>
      size.width >= Breakpoints.medium && posture == Posture.flat;

  /// Room for a detail page beside its list in a flat window. A phone in
  /// landscape is wide enough but too short.
  bool get fitsListDetail =>
      size.width >= Breakpoints.expanded && size.height >= 480;

  /// Cover screens and small split-screen windows.
  bool get isSmall => size.width < 360 || size.height < 480;

  /// The crease of an open, flat fold when a list-detail divider can sit on it
  /// (35 to 65% of the width).
  Rect? get creaseForDivider {
    final b = fold.bounds;
    if (b == null || b.width > b.height || posture != Posture.flat) return null;
    final at = b.center.dx / size.width;
    return at >= 0.35 && at <= 0.65 ? b : null;
  }
}

/// Anchor for `showDialog` and `showModalBottomSheet`: on a folded window they
/// open in the bottom (tabletop) or right (book) pane.
const foldAnchorPoint = Offset(double.maxFinite, double.maxFinite);

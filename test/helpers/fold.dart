import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

/// Lays the window out as [size] with [features], as a fold or unfold does.
void setWindow(
  WidgetTester tester,
  Size size, [
  List<DisplayFeature> features = const [],
]) {
  tester.view.physicalSize = size;
  tester.view.displayFeatures = features;
}

/// A fold with a crease at [at], or a hinge when it has a [thickness].
DisplayFeature verticalFold(
  Size size, {
  required double at,
  double thickness = 0,
  DisplayFeatureState state = DisplayFeatureState.postureHalfOpened,
}) => DisplayFeature(
  bounds: Rect.fromLTWH(at, 0, thickness, size.height),
  type: thickness > 0 ? DisplayFeatureType.hinge : DisplayFeatureType.fold,
  state: state,
);

DisplayFeature horizontalFold(
  Size size, {
  required double at,
  double thickness = 0,
  DisplayFeatureState state = DisplayFeatureState.postureHalfOpened,
}) => DisplayFeature(
  bounds: Rect.fromLTWH(0, at, size.width, thickness),
  type: thickness > 0 ? DisplayFeatureType.hinge : DisplayFeatureType.fold,
  state: state,
);

import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';

import '../../helpers/fold.dart';

void main() {
  const inner = Size(840, 700);
  const flip = Size(412, 900);

  WindowLayout layout(Size size, [DisplayFeature? feature]) =>
      WindowLayout(size, FoldInfo.from(size, [?feature]));

  test('postures follow the fold direction and state', () {
    expect(layout(inner).posture, Posture.flat);
    expect(layout(inner, verticalFold(inner, at: 420)).posture, Posture.book);
    expect(
      layout(flip, horizontalFold(flip, at: 450)).posture,
      Posture.tabletop,
    );
    expect(
      layout(
        inner,
        verticalFold(inner, at: 420, state: DisplayFeatureState.postureFlat),
      ).posture,
      Posture.flat,
    );
  });

  test('a hinge separates even when flat; cutouts never do', () {
    expect(
      layout(
        inner,
        verticalFold(
          inner,
          at: 400,
          thickness: 40,
          state: DisplayFeatureState.postureFlat,
        ),
      ).posture,
      Posture.book,
    );
    expect(
      layout(
        inner,
        const DisplayFeature(
          bounds: Rect.fromLTWH(400, 0, 40, 40),
          type: DisplayFeatureType.cutout,
          state: DisplayFeatureState.unknown,
        ),
      ).fold.bounds,
      isNull,
    );
  });

  test('without room for two panes the window is flat', () {
    const small = Size(412, 500);
    expect(layout(small, horizontalFold(small, at: 150)).posture, Posture.flat);
    expect(layout(small, verticalFold(small, at: 206)).posture, Posture.book);
    expect(layout(small, verticalFold(small, at: 120)).posture, Posture.flat);
  });

  test('the rail needs a wide window without a separating fold', () {
    expect(layout(inner).usesRail, isTrue);
    expect(layout(flip).usesRail, isFalse);
    expect(layout(inner, verticalFold(inner, at: 420)).usesRail, isFalse);
    expect(layout(inner, horizontalFold(inner, at: 350)).usesRail, isFalse);
  });

  test('list and detail fit side by side only with enough height', () {
    expect(layout(inner).fitsListDetail, isTrue);
    expect(layout(const Size(840, 480)).fitsListDetail, isTrue);
    expect(layout(const Size(915, 412)).fitsListDetail, isFalse);
    expect(layout(const Size(839, 700)).fitsListDetail, isFalse);
  });

  test('the divider sits on a crease near the middle', () {
    DisplayFeature crease(double at) =>
        verticalFold(inner, at: at, state: DisplayFeatureState.postureFlat);
    expect(layout(inner, crease(420)).creaseForDivider?.left, 420);
    expect(layout(inner, crease(250)).creaseForDivider, isNull);
  });
}

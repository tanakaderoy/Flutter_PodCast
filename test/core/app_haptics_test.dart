import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/haptics/app_haptics.dart';

import '../helpers/haptics.dart';

const _all = [
  AppHaptics.tap,
  AppHaptics.tick,
  AppHaptics.toggle,
  AppHaptics.success,
  AppHaptics.destructive,
  AppHaptics.lift,
  AppHaptics.drop,
  AppHaptics.longPress,
];

void main() {
  testWidgets('Android strengths avoid the weak and keyboard effects', (
    tester,
  ) async {
    final log = recordHaptics(tester);
    for (final haptic in _all) {
      await haptic();
    }
    expect(log, [
      clickHaptic,
      tickHaptic,
      clickHaptic,
      heavyHaptic,
      clickHaptic,
      heavyHaptic,
      clickHaptic,
      heavyHaptic,
    ]);
  });

  testWidgets('iOS uses its own strengths', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final log = recordHaptics(tester);
    await AppHaptics.tick();
    await AppHaptics.tap();
    await AppHaptics.success();
    debugDefaultTargetPlatformOverride = null;
    expect(log, [
      'HapticFeedbackType.selectionClick',
      'HapticFeedbackType.lightImpact',
      'HapticFeedbackType.mediumImpact',
    ]);
  });

  testWidgets('nothing is sent when switched off or on desktop', (
    tester,
  ) async {
    final log = recordHaptics(tester);
    AppHaptics.enabled = false;
    for (final haptic in _all) {
      await haptic();
    }
    AppHaptics.enabled = true;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await AppHaptics.tap();
    debugDefaultTargetPlatformOverride = null;
    expect(log, isEmpty);
  });
}

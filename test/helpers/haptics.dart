import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/haptics/app_haptics.dart';

/// Android strengths as they appear on the platform channel.
const tickHaptic = 'HapticFeedbackType.heavyImpact';
const clickHaptic = 'HapticFeedbackType.lightImpact';
const heavyHaptic = 'vibrate';

/// Records every vibration request of the current test, in order. Also turns
/// haptics back on afterwards.
List<String> recordHaptics(WidgetTester tester) {
  final log = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') {
      log.add(call.arguments as String? ?? heavyHaptic);
    }
    return null;
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    AppHaptics.enabled = true;
  });
  return log;
}

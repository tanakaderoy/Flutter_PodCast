import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Vibration goes through `AppHaptics`, so it can be tuned and switched off in
/// one place (DESIGN_SYSTEM 9.6).
void main() {
  test('only lib/core/haptics talks to the platform haptics', () {
    final banned = RegExp(
      r'\bHapticFeedback\s*\.|\bFeedback\.(forLongPress|wrapForLongPress)\b',
    );
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final path = f.path.replaceAll(r'\', '/');
      if (path.startsWith('lib/core/haptics/')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].trimLeft().startsWith('//')) continue;
        if (banned.hasMatch(lines[i])) {
          offenders.add('$path:${i + 1}: ${lines[i].trim()}');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'Use AppHaptics, or a component in lib/ui/components/'
          'haptic_controls.dart.',
    );
  });
}

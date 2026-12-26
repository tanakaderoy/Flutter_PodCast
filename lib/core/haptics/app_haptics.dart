import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The one place that makes the device vibrate (DESIGN_SYSTEM 9.6).
///
/// Callers say what happened; the strength is chosen here. Nothing is sent
/// while [enabled] is off, or on web and desktop. Android and iOS also stay
/// silent when touch feedback is off in the system settings.
abstract final class AppHaptics {
  /// Mirrors Settings > Accessibility > "Haptic feedback".
  static bool enabled = true;

  /// A main control was pressed: play/pause, skip, download.
  static Future<void> tap() => _play(_Strength.click);

  /// Something small moved or was picked: a tab, a row, a chapter boundary.
  static Future<void> tick() => _play(_Strength.tick);

  /// A switch, chip, radio or segment changed.
  static Future<void> toggle() => _play(_Strength.click);

  /// Something was added or finished: follow, download complete.
  static Future<void> success() => _play(_Strength.heavy);

  /// Something was removed: unfollow, delete.
  static Future<void> destructive() => _play(_Strength.click);

  /// An item was picked up to be moved.
  static Future<void> lift() => _play(_Strength.heavy);

  /// A moved item was put down.
  static Future<void> drop() => _play(_Strength.click);

  /// A long press opened actions.
  static Future<void> longPress() => _play(_Strength.heavy);

  // Older names, kept for work started before the methods above. Do not use
  // them in new code.
  static Future<void> selectionClick() => tick();
  static Future<void> lightImpact() => tap();
  static Future<void> mediumImpact() => success();

  static Future<void> _play(_Strength strength) {
    if (!enabled || kIsWeb) return Future.value();
    return switch (defaultTargetPlatform) {
      // Flutter's names don't match Android's strengths. selectionClick is
      // CLOCK_TICK, too weak to feel on many phones, and mediumImpact is
      // KEYBOARD_TAP, which follows the keyboard's vibration setting.
      TargetPlatform.android => switch (strength) {
        // CONTEXT_CLICK: a light tick.
        _Strength.tick => HapticFeedback.heavyImpact(),
        // VIRTUAL_KEY: a click.
        _Strength.click => HapticFeedback.lightImpact(),
        // LONG_PRESS: a heavy click.
        _Strength.heavy => HapticFeedback.vibrate(),
      },
      TargetPlatform.iOS => switch (strength) {
        _Strength.tick => HapticFeedback.selectionClick(),
        _Strength.click => HapticFeedback.lightImpact(),
        _Strength.heavy => HapticFeedback.mediumImpact(),
      },
      _ => Future.value(),
    };
  }
}

enum _Strength { tick, click, heavy }

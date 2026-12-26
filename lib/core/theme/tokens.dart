import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

abstract final class Space {
  static const double xxs = 2,
      xs = 4,
      sm = 8,
      md = 12,
      lg = 16,
      xl = 24,
      xxl = 32,
      xxxl = 48;
}

abstract final class Radii {
  static const double xs = 4, sm = 8, md = 12, lg = 16, xl = 28, full = 999;
}

abstract final class Sizes {
  static const double minTouch = 48,
      artRow = 56,
      artCardCompact = 144,
      artCardMedium = 168,
      artDetail = 160,
      miniPlayer = 64,
      playButtonLarge = 88,
      resumeCard = 280,
      navBar = 72,
      maxContentWidth = 840,
      playerPane = 360,
      listPane = 360;
}

abstract final class Breakpoints {
  static const double medium = 600, expanded = 840, large = 1200;
}

abstract final class Motion {
  static final springSpatial = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 380,
    ratio: 0.8,
  );
  static final springSpatialFast = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 800,
    ratio: 0.9,
  );
  static final springBouncy = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 600,
    ratio: 0.55,
  );
  static final springEffects = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 1600,
    ratio: 1.0,
  );
}

/// Reduced-motion helpers (DESIGN_SYSTEM 9.8). The in-app "Reduce animations"
/// switch arrives with Settings (#12); until then the OS setting decides.
extension MotionX on BuildContext {
  bool get reduceMotion => MediaQuery.disableAnimationsOf(this);

  /// [normal], or a short fade duration when motion is reduced.
  Duration motion(Duration normal) => reduceMotion
      ? (normal == Duration.zero ? normal : Durations.short3)
      : normal;
}

/// Page transitions used when motion is reduced: a 150 ms fade everywhere.
class FadePageTransitionsBuilder extends PageTransitionsBuilder {
  const FadePageTransitionsBuilder();

  @override
  Duration get transitionDuration => Durations.short3;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return FadeTransition(opacity: animation, child: child);
  }
}

const reducedMotionPageTransitions = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: FadePageTransitionsBuilder(),
    TargetPlatform.iOS: FadePageTransitionsBuilder(),
    TargetPlatform.macOS: FadePageTransitionsBuilder(),
    TargetPlatform.linux: FadePageTransitionsBuilder(),
    TargetPlatform.windows: FadePageTransitionsBuilder(),
    TargetPlatform.fuchsia: FadePageTransitionsBuilder(),
  },
);

/// Haptics wrapper (DESIGN_SYSTEM 9.6). The Settings toggle (#12) will set
/// [enabled].
abstract final class AppHaptics {
  static bool enabled = true;

  static Future<void> lightImpact() =>
      enabled ? HapticFeedback.lightImpact() : Future.value();
  static Future<void> mediumImpact() =>
      enabled ? HapticFeedback.mediumImpact() : Future.value();
  static Future<void> selectionClick() =>
      enabled ? HapticFeedback.selectionClick() : Future.value();
}

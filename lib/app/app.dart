import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/app_theme.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';

/// App root: theme (brand or wallpaper colors), router.
class PodcastApp extends ConsumerWidget {
  const PodcastApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider);
    final router = ref.watch(routerProvider);
    final reduceMotion = WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations;

    ThemeData themed(ThemeData t) => reduceMotion
        ? t.copyWith(pageTransitionsTheme: reducedMotionPageTransitions)
        : t;

    Widget build(Color? lightSeed, Color? darkSeed) => MaterialApp.router(
      title: 'Podcasts',
      debugShowCheckedModeBanner: false,
      themeMode: appearance.themeMode,
      themeAnimationDuration: Durations.medium4,
      theme: themed(AppTheme.light(dynamicPrimary: lightSeed)),
      darkTheme: themed(AppTheme.dark(dynamicPrimary: darkSeed)),
      highContrastTheme: themed(
        AppTheme.light(dynamicPrimary: lightSeed, highContrast: true),
      ),
      highContrastDarkTheme: themed(
        AppTheme.dark(dynamicPrimary: darkSeed, highContrast: true),
      ),
      routerConfig: router,
    );

    // Only touch the dynamic color plugin when the user opted in.
    if (!appearance.useWallpaperColors) return build(null, null);
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) =>
          build(lightDynamic?.primary, darkDynamic?.primary),
    );
  }
}

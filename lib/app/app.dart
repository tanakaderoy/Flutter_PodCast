import 'dart:async';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/app_theme.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';

/// App root: theme (brand or wallpaper colors), router.
class PodcastApp extends ConsumerStatefulWidget {
  const PodcastApp({super.key});

  @override
  ConsumerState<PodcastApp> createState() => _PodcastAppState();
}

class _PodcastAppState extends ConsumerState<PodcastApp>
    with WidgetsBindingObserver {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Persist the listening position whenever the app leaves the foreground,
    // independent of whether playback continues.
    _lifecycle = AppLifecycleListener(
      onPause: _saveProgress,
      onDetach: _saveProgress,
    );
    // Applies the default speed at launch and whenever the setting changes.
    ref.listenManual(
      playbackSettingsProvider.select((s) => s.playbackSpeed),
      (_, speed) => unawaited(ref.read(playbackEngineProvider).setSpeed(speed)),
      fireImmediately: true,
    );
    ref.listenManual(
      playbackSettingsProvider.select(
        (s) => (s.skipBackSeconds, s.skipForwardSeconds),
      ),
      (_, _) => ref.read(playbackEngineProvider).refreshControls(),
    );
  }

  @override
  void didChangeAccessibilityFeatures() {
    if (mounted) setState(() {});
  }

  void _saveProgress() {
    unawaited(ref.read(playerControllerProvider.notifier).saveProgressNow());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Restores the last episode (paused) on launch.
    ref.watch(playerControllerProvider);
    // Keeps AppHaptics.enabled synced with stored preference.
    ref.watch(appBehaviorSettingsProvider);
    final appearance = ref.watch(appearanceProvider);
    final router = ref.watch(routerProvider);
    final osDisableAnimations = WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations;
    final reduceMotion = osDisableAnimations || appearance.reduceAnimations;

    ThemeData themed(ThemeData t) => reduceMotion
        ? t.copyWith(pageTransitionsTheme: reducedMotionPageTransitions)
        : t;

    Widget app(Color? lightSeed, Color? darkSeed) => MaterialApp.router(
      onGenerateTitle: (context) => context.l10n.appTitle,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      themeMode: appearance.themeMode,
      themeAnimationDuration: reduceMotion ? Duration.zero : Durations.medium4,
      theme: themed(AppTheme.light(dynamicPrimary: lightSeed)),
      darkTheme: themed(AppTheme.dark(dynamicPrimary: darkSeed)),
      highContrastTheme: themed(
        AppTheme.light(dynamicPrimary: lightSeed, highContrast: true),
      ),
      highContrastDarkTheme: themed(
        AppTheme.dark(dynamicPrimary: darkSeed, highContrast: true),
      ),
      // Always present, so toggling the setting never changes the tree shape
      // above the router (which would rebuild it).
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            disableAnimations:
                media.disableAnimations || appearance.reduceAnimations,
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
      routerConfig: router,
    );

    // Only touch the dynamic color plugin when the user opted in.
    if (!appearance.useWallpaperColors) return app(null, null);
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) =>
          app(lightDynamic?.primary, darkDynamic?.primary),
    );
  }
}

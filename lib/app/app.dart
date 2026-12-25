import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/app_theme.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/inbox/data/feed_refresh_controller.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/settings/data/settings_providers.dart';

/// App root: theme (brand or wallpaper colors), router.
class PodcastApp extends ConsumerStatefulWidget {
  const PodcastApp({super.key});

  @override
  ConsumerState<PodcastApp> createState() => _PodcastAppState();
}

class _PodcastAppState extends ConsumerState<PodcastApp>
    with WidgetsBindingObserver {
  late final AppLifecycleListener _lifecycle;
  late final StreamSubscription<void> _notificationTaps;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Persist the listening position whenever the app leaves the foreground,
    // independent of whether playback continues.
    _lifecycle = AppLifecycleListener(
      onPause: _saveProgress,
      // The wallpaper may have changed while the app was away.
      onResume: () {
        ref.invalidate(wallpaperSeedsProvider);
        unawaited(_catchUp());
      },
      onDetach: _saveProgress,
    );
    _notificationTaps = ref.read(episodeNotifierProvider).opened.listen((_) {
      if (!ref.read(appPreferencesProvider).onboardingDone) return;
      ref.read(playerPanelProvider.notifier).collapse();
      ref.read(routerProvider).go(Routes.inbox);
    });
    ref
        .read(appRefreshPortProvider)
        ?.serve(
          () => ref.read(feedRefreshProvider.notifier).refreshForBackground(),
        );
    // After the first frame: providers must not change while building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refreshIfStale());
    });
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

  Future<void> _refreshIfStale() async {
    if (!ref.read(appPreferencesProvider).onboardingDone) return;
    await ref.read(feedRefreshProvider.notifier).refreshIfStale();
  }

  /// A background refresh may have written while the app was away.
  Future<void> _catchUp() async {
    ref.read(tableChangeBusProvider).notifyAll();
    await ref.read(feedRefreshProvider.notifier).reloadFromStorage();
    if (mounted) await _refreshIfStale();
  }

  void _saveProgress() {
    unawaited(ref.read(playerControllerProvider.notifier).saveProgressNow());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lifecycle.dispose();
    unawaited(_notificationTaps.cancel());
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

    // Only touch the dynamic color plugin when the user opted in. Brand colors
    // apply until it answers, and when it has no palette. The tree is the same
    // either way, so the toggle only swaps the theme.
    final seeds = appearance.useWallpaperColors
        ? ref.watch(wallpaperSeedsProvider).value
        : null;
    final lightSeed = seeds?.light;
    final darkSeed = seeds?.dark;

    return MaterialApp.router(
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
  }
}

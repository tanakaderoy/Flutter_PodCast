import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/app_theme.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/account/data/auth_providers.dart';
import 'package:pod_cast_app/features/inbox/data/feed_refresh_controller.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/player/presentation/speed_providers.dart';
import 'package:pod_cast_app/features/settings/data/settings_providers.dart';
import 'package:pod_cast_app/features/sync/data/sync_providers.dart';
import 'package:pod_cast_app/features/sync/domain/sync_repository.dart';
import 'package:pod_cast_app/features/sync/presentation/account_switch_dialog.dart';
import 'package:pod_cast_app/features/transcripts/data/transcript_providers.dart';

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
  bool _confirming = false;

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
        unawaited(_refreshIfStale());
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
        ?.serve(() => ref.read(feedRefreshProvider.notifier).refresh());
    // After the first frame: providers must not change while building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refreshIfStale());
    });
    // Applies the default speed at launch and whenever the setting changes.
    ref.listenManual(
      playbackSettingsProvider.select((s) => s.playbackSpeed),
      (_, _) => unawaited(ref.read(speedControllerProvider).apply()),
      fireImmediately: true,
    );
    ref.listenManual(
      playbackSettingsProvider.select((s) => s.skipSilence),
      (_, on) => unawaited(ref.read(playbackEngineProvider).setSkipSilence(on)),
      fireImmediately: true,
    );
    ref.listenManual(
      playbackSettingsProvider.select((s) => s.volumeBoost),
      (_, on) => unawaited(ref.read(playbackEngineProvider).setVolumeBoost(on)),
      fireImmediately: true,
    );
    ref.listenManual(syncStatusProvider.select((s) => s.value?.phase), (
      _,
      phase,
    ) {
      if (phase == SyncPhase.confirmAccount) unawaited(_confirmAccount());
    }, fireImmediately: true);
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

  /// Asks before combining this device's library with another account's.
  Future<void> _confirmAccount() async {
    if (_confirming) return;
    _confirming = true;
    try {
      while (mounted &&
          ref.read(syncStatusProvider).value?.phase ==
              SyncPhase.confirmAccount) {
        // Signing in may be about to leave the screen it was done on.
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        // Null if the screen below went away: ask again.
        switch (await _askAboutAccount()) {
          case true:
            await ref.read(syncRepositoryProvider).confirmAccount();
          case false:
            await ref.read(authRepositoryProvider).signOut();
          case null:
            continue;
        }
        return;
      }
    } finally {
      _confirming = false;
    }
  }

  Future<bool?> _askAboutAccount() async {
    final context = ref
        .read(routerProvider)
        .routerDelegate
        .navigatorKey
        .currentContext;
    if (context == null) return null;
    final email = ref.read(authStateProvider).value?.email;
    return showAccountSwitchDialog(context, email: email);
  }

  Future<void> _refreshIfStale() async {
    if (!ref.read(appPreferencesProvider).onboardingDone) return;
    await ref.read(feedRefreshProvider.notifier).refreshIfStale();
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
    // Syncs signed-in users' libraries for as long as the app runs.
    ref.watch(syncRepositoryProvider);
    // Keeps AppHaptics.enabled synced with stored preference.
    final behavior = ref.watch(appBehaviorSettingsProvider);
    // Saves the transcripts of downloaded episodes for offline reading.
    ref.watch(transcriptPrefetchProvider);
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
        return TooltipTheme(
          // A long press on a tooltip vibrates unless switched off here.
          data: TooltipTheme.of(context)
              .copyWith(enableFeedback: behavior.hapticFeedback),
          child: MediaQuery(
            data: media.copyWith(
              disableAnimations:
                  media.disableAnimations || appearance.reduceAnimations,
            ),
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      routerConfig: router,
    );
  }
}

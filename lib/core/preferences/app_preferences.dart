import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';

/// Supported skip-back intervals in seconds (DESIGN_SYSTEM 8.9).
const kSkipBackOptions = <int>[5, 10, 15, 30];

/// Supported skip-forward intervals in seconds (DESIGN_SYSTEM 8.9).
const kSkipForwardOptions = <int>[10, 15, 30, 45, 60];

/// Bounds and preset chips for default playback speed.
const kMinPlaybackSpeed = 0.5;
const kMaxPlaybackSpeed = 3.0;
const kPlaybackSpeedPresets = <double>[0.8, 1.0, 1.2, 1.5, 1.8, 2.0];

/// Typed app settings over a [KeyValueStore].
final class AppPreferences {
  AppPreferences(this._store);

  final KeyValueStore _store;

  static const _onboardingDone = 'onboarding_done';
  static const _themeMode = 'theme_mode';
  static const _useWallpaperColors = 'use_wallpaper_colors';
  static const _skipForward = 'skip_forward_seconds';
  static const _skipBack = 'skip_back_seconds';
  static const _speed = 'playback_speed';
  static const _autoPlayNext = 'auto_play_next';
  static const _downloadWifiOnly = 'download_wifi_only';
  static const _notifyNewEpisodes = 'notify_new_episodes';
  static const _reduceAnimations = 'reduce_animations';
  static const _hapticFeedback = 'haptic_feedback';
  static const _lastPushedAt = 'sync_last_pushed_at';
  static const _lastPulledAt = 'sync_last_pulled_at';

  bool get onboardingDone => _store.getBool(_onboardingDone) ?? false;
  Future<void> setOnboardingDone(bool value) =>
      _store.setBool(_onboardingDone, value);

  ThemeMode get themeMode => ThemeMode.values.firstWhere(
    (m) => m.name == _store.getString(_themeMode),
    orElse: () => ThemeMode.system,
  );
  Future<void> setThemeMode(ThemeMode mode) =>
      _store.setString(_themeMode, mode.name);

  bool get useWallpaperColors => _store.getBool(_useWallpaperColors) ?? false;
  Future<void> setUseWallpaperColors(bool value) =>
      _store.setBool(_useWallpaperColors, value);

  int get skipForwardSeconds => _store.getInt(_skipForward) ?? 30;
  Future<void> setSkipForwardSeconds(int value) =>
      _store.setInt(_skipForward, value);

  int get skipBackSeconds => _store.getInt(_skipBack) ?? 10;
  Future<void> setSkipBackSeconds(int value) => _store.setInt(_skipBack, value);

  double get playbackSpeed => _store.getDouble(_speed) ?? 1.0;
  Future<void> setPlaybackSpeed(double value) =>
      _store.setDouble(_speed, value);

  bool get autoPlayNext => _store.getBool(_autoPlayNext) ?? true;
  Future<void> setAutoPlayNext(bool value) =>
      _store.setBool(_autoPlayNext, value);

  /// Downloads wait for an unmetered connection (default on).
  bool get downloadWifiOnly => _store.getBool(_downloadWifiOnly) ?? true;
  Future<void> setDownloadWifiOnly(bool value) =>
      _store.setBool(_downloadWifiOnly, value);

  bool get notifyNewEpisodes => _store.getBool(_notifyNewEpisodes) ?? true;
  Future<void> setNotifyNewEpisodes(bool value) =>
      _store.setBool(_notifyNewEpisodes, value);

  bool get reduceAnimations => _store.getBool(_reduceAnimations) ?? false;
  Future<void> setReduceAnimations(bool value) =>
      _store.setBool(_reduceAnimations, value);

  bool get hapticFeedback => _store.getBool(_hapticFeedback) ?? true;
  Future<void> setHapticFeedback(bool value) =>
      _store.setBool(_hapticFeedback, value);

  /// Sync cursors, keyed by user id (ticket #19).
  int lastPushedAt(String uid) => _store.getInt('$_lastPushedAt.$uid') ?? 0;
  Future<void> setLastPushedAt(String uid, int ms) =>
      _store.setInt('$_lastPushedAt.$uid', ms);
  int lastPulledAt(String uid) => _store.getInt('$_lastPulledAt.$uid') ?? 0;
  Future<void> setLastPulledAt(String uid, int ms) =>
      _store.setInt('$_lastPulledAt.$uid', ms);

  /// Clears the sync cursors of [uid] (on sign-out).
  Future<void> clearSyncCursors(String uid) async {
    await _store.remove('$_lastPushedAt.$uid');
    await _store.remove('$_lastPulledAt.$uid');
  }
}

/// Overridden in `bootstrap` and in tests.
final appPreferencesProvider = Provider<AppPreferences>(
  (ref) => throw UnimplementedError('appPreferencesProvider not overridden'),
);

/// Appearance settings the app root listens to.
final class Appearance {
  const Appearance({
    required this.themeMode,
    required this.useWallpaperColors,
    this.reduceAnimations = false,
  });

  final ThemeMode themeMode;
  final bool useWallpaperColors;
  final bool reduceAnimations;
}

final appearanceProvider = NotifierProvider<AppearanceController, Appearance>(
  AppearanceController.new,
);

class AppearanceController extends Notifier<Appearance> {
  @override
  Appearance build() {
    final prefs = ref.watch(appPreferencesProvider);
    return Appearance(
      themeMode: prefs.themeMode,
      useWallpaperColors: prefs.useWallpaperColors,
      reduceAnimations: prefs.reduceAnimations,
    );
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await ref.read(appPreferencesProvider).setThemeMode(mode);
    state = Appearance(
      themeMode: mode,
      useWallpaperColors: state.useWallpaperColors,
      reduceAnimations: state.reduceAnimations,
    );
  }

  Future<void> setUseWallpaperColors(bool value) async {
    await ref.read(appPreferencesProvider).setUseWallpaperColors(value);
    state = Appearance(
      themeMode: state.themeMode,
      useWallpaperColors: value,
      reduceAnimations: state.reduceAnimations,
    );
  }

  Future<void> setReduceAnimations(bool value) async {
    await ref.read(appPreferencesProvider).setReduceAnimations(value);
    state = Appearance(
      themeMode: state.themeMode,
      useWallpaperColors: state.useWallpaperColors,
      reduceAnimations: value,
    );
  }
}

/// Reactive playback preferences used by Settings and the player UI.
final class PlaybackSettings {
  const PlaybackSettings({
    required this.skipBackSeconds,
    required this.skipForwardSeconds,
    required this.autoPlayNext,
    required this.playbackSpeed,
  });

  final int skipBackSeconds;
  final int skipForwardSeconds;
  final bool autoPlayNext;
  final double playbackSpeed;
}

final playbackSettingsProvider =
    NotifierProvider<PlaybackSettingsController, PlaybackSettings>(
      PlaybackSettingsController.new,
    );

class PlaybackSettingsController extends Notifier<PlaybackSettings> {
  @override
  PlaybackSettings build() {
    final prefs = ref.watch(appPreferencesProvider);
    return PlaybackSettings(
      skipBackSeconds: prefs.skipBackSeconds,
      skipForwardSeconds: prefs.skipForwardSeconds,
      autoPlayNext: prefs.autoPlayNext,
      playbackSpeed: _normalizeSpeed(prefs.playbackSpeed),
    );
  }

  Future<void> setSkipBackSeconds(int seconds) async {
    if (!kSkipBackOptions.contains(seconds)) {
      throw ArgumentError.value(
        seconds,
        'seconds',
        'Unsupported skip-back interval',
      );
    }
    await ref.read(appPreferencesProvider).setSkipBackSeconds(seconds);
    state = PlaybackSettings(
      skipBackSeconds: seconds,
      skipForwardSeconds: state.skipForwardSeconds,
      autoPlayNext: state.autoPlayNext,
      playbackSpeed: state.playbackSpeed,
    );
  }

  Future<void> setSkipForwardSeconds(int seconds) async {
    if (!kSkipForwardOptions.contains(seconds)) {
      throw ArgumentError.value(
        seconds,
        'seconds',
        'Unsupported skip-forward interval',
      );
    }
    await ref.read(appPreferencesProvider).setSkipForwardSeconds(seconds);
    state = PlaybackSettings(
      skipBackSeconds: state.skipBackSeconds,
      skipForwardSeconds: seconds,
      autoPlayNext: state.autoPlayNext,
      playbackSpeed: state.playbackSpeed,
    );
  }

  Future<void> setAutoPlayNext(bool value) async {
    await ref.read(appPreferencesProvider).setAutoPlayNext(value);
    state = PlaybackSettings(
      skipBackSeconds: state.skipBackSeconds,
      skipForwardSeconds: state.skipForwardSeconds,
      autoPlayNext: value,
      playbackSpeed: state.playbackSpeed,
    );
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final normalized = _normalizeSpeed(speed);
    await ref.read(appPreferencesProvider).setPlaybackSpeed(normalized);
    state = PlaybackSettings(
      skipBackSeconds: state.skipBackSeconds,
      skipForwardSeconds: state.skipForwardSeconds,
      autoPlayNext: state.autoPlayNext,
      playbackSpeed: normalized,
    );
  }

  static double _normalizeSpeed(double speed) {
    final clamped = speed.clamp(kMinPlaybackSpeed, kMaxPlaybackSpeed);
    return (clamped * 100).round() / 100;
  }
}

/// Download, notification, and feedback preferences.
final class AppBehaviorSettings {
  const AppBehaviorSettings({
    required this.downloadWifiOnly,
    required this.notifyNewEpisodes,
    required this.hapticFeedback,
  });

  final bool downloadWifiOnly;
  final bool notifyNewEpisodes;
  final bool hapticFeedback;
}

final appBehaviorSettingsProvider =
    NotifierProvider<AppBehaviorSettingsController, AppBehaviorSettings>(
      AppBehaviorSettingsController.new,
    );

class AppBehaviorSettingsController extends Notifier<AppBehaviorSettings> {
  @override
  AppBehaviorSettings build() {
    final prefs = ref.watch(appPreferencesProvider);
    final haptics = prefs.hapticFeedback;
    AppHaptics.enabled = haptics;
    return AppBehaviorSettings(
      downloadWifiOnly: prefs.downloadWifiOnly,
      notifyNewEpisodes: prefs.notifyNewEpisodes,
      hapticFeedback: haptics,
    );
  }

  Future<void> setDownloadWifiOnly(bool value) async {
    await ref.read(appPreferencesProvider).setDownloadWifiOnly(value);
    state = AppBehaviorSettings(
      downloadWifiOnly: value,
      notifyNewEpisodes: state.notifyNewEpisodes,
      hapticFeedback: state.hapticFeedback,
    );
  }

  Future<void> setNotifyNewEpisodes(bool value) async {
    await ref.read(appPreferencesProvider).setNotifyNewEpisodes(value);
    state = AppBehaviorSettings(
      downloadWifiOnly: state.downloadWifiOnly,
      notifyNewEpisodes: value,
      hapticFeedback: state.hapticFeedback,
    );
  }

  Future<void> setHapticFeedback(bool value) async {
    await ref.read(appPreferencesProvider).setHapticFeedback(value);
    AppHaptics.enabled = value;
    state = AppBehaviorSettings(
      downloadWifiOnly: state.downloadWifiOnly,
      notifyNewEpisodes: state.notifyNewEpisodes,
      hapticFeedback: value,
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:pod_cast_app/core/preferences/key_value_store.dart';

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
  static const _downloadWifiOnly = 'download_wifi_only';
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

  /// Downloads wait for an unmetered connection (default on).
  bool get downloadWifiOnly => _store.getBool(_downloadWifiOnly) ?? true;
  Future<void> setDownloadWifiOnly(bool value) =>
      _store.setBool(_downloadWifiOnly, value);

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
  const Appearance({required this.themeMode, required this.useWallpaperColors});

  final ThemeMode themeMode;
  final bool useWallpaperColors;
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
    );
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await ref.read(appPreferencesProvider).setThemeMode(mode);
    state = Appearance(
      themeMode: mode,
      useWallpaperColors: state.useWallpaperColors,
    );
  }

  Future<void> setUseWallpaperColors(bool value) async {
    await ref.read(appPreferencesProvider).setUseWallpaperColors(value);
    state = Appearance(themeMode: state.themeMode, useWallpaperColors: value);
  }
}

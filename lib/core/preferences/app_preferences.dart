import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:podcast_core/podcast_core.dart';

/// Supported skip-back intervals in seconds (DESIGN_SYSTEM 8.9).
const kSkipBackOptions = <int>[5, 10, 15, 30];

/// Supported skip-forward intervals in seconds (DESIGN_SYSTEM 8.9).
const kSkipForwardOptions = <int>[10, 15, 30, 45, 60];

/// Bounds and preset chips for default playback speed.
const kMinPlaybackSpeed = 0.5;
const kMaxPlaybackSpeed = 3.0;
const kPlaybackSpeedStep = 0.1;
const kPlaybackSpeedPresets = <double>[0.8, 1.0, 1.2, 1.5, 1.8, 2.0];

/// [speed] within the supported range, without rounding noise.
double normalizePlaybackSpeed(double speed) {
  final clamped = speed.clamp(kMinPlaybackSpeed, kMaxPlaybackSpeed);
  return (clamped * 100).round() / 100;
}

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
  static const _skipSilence = 'skip_silence';
  static const _volumeBoost = 'volume_boost';
  static const _continuousPlayback = 'continuous_playback';
  static const _downloadWifiOnly = 'download_wifi_only';
  static const _autoDownloadDefault = 'auto_download_default';
  static const _keepLatestDownloads = 'keep_latest_downloads';
  static const _autoDeletePlayedDownloads = 'auto_delete_played_downloads';
  static const _autoDeleteSince = 'auto_delete_since';
  static const _reduceAnimations = 'reduce_animations';
  static const _hapticFeedback = 'haptic_feedback';
  static const _lastFeedRefreshAt = 'last_feed_refresh_at';
  static const _newEpisodeNotifications = 'new_episode_notifications';
  static const _lastSyncedAt = 'sync_last_synced_at';
  static const _syncAccount = 'sync_account';
  static const _syncDeleting = 'sync_deleting_account';
  static const _recentSearches = 'recent_searches';
  static const _librarySort = 'library_sort';

  static const maxRecentSearches = 10;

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

  /// Shorten silent parts (default off; Android only).
  bool get skipSilence => _store.getBool(_skipSilence) ?? false;
  Future<void> setSkipSilence(bool value) =>
      _store.setBool(_skipSilence, value);

  /// Play louder than the source (default off; Android only).
  bool get volumeBoost => _store.getBool(_volumeBoost) ?? false;
  Future<void> setVolumeBoost(bool value) =>
      _store.setBool(_volumeBoost, value);

  /// The next episode in Up next starts when one ends (default on).
  bool get continuousPlayback => _store.getBool(_continuousPlayback) ?? true;
  Future<void> setContinuousPlayback(bool value) =>
      _store.setBool(_continuousPlayback, value);

  /// Downloads wait for an unmetered connection (default on).
  bool get downloadWifiOnly => _store.getBool(_downloadWifiOnly) ?? true;
  Future<void> setDownloadWifiOnly(bool value) =>
      _store.setBool(_downloadWifiOnly, value);

  /// Global default for auto-downloading new episodes of followed shows (off).
  bool get autoDownloadDefault => _store.getBool(_autoDownloadDefault) ?? false;
  Future<void> setAutoDownloadDefault(bool value) =>
      _store.setBool(_autoDownloadDefault, value);

  /// Global default for how many downloaded episodes to keep per show (all).
  KeepLatestSetting get keepLatestDownloads {
    final stored = _store.getInt(_keepLatestDownloads);
    if (stored == null || stored <= 0) return const KeepLatestSetting.all();
    return KeepLatestSetting.count(stored);
  }

  Future<void> setKeepLatestDownloads(KeepLatestSetting value) =>
      _store.setInt(_keepLatestDownloads, value.count ?? 0);

  /// Automatically delete downloads 24h after an episode is marked played (on).
  bool get autoDeletePlayedDownloads =>
      _store.getBool(_autoDeletePlayedDownloads) ?? true;
  Future<void> setAutoDeletePlayedDownloads(bool value) =>
      _store.setBool(_autoDeletePlayedDownloads, value);

  /// Only plays from this time on are deleted automatically, so updating the
  /// app never removes what was already played. Null until
  /// [ensureAutoDeleteSince] ran.
  DateTime? get autoDeleteSince {
    final ms = _store.getInt(_autoDeleteSince);
    return ms == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }

  /// Stores [now] as [autoDeleteSince] the first time only.
  Future<DateTime> ensureAutoDeleteSince(DateTime now) async {
    final since = autoDeleteSince;
    if (since != null) return since;
    await _store.setInt(_autoDeleteSince, now.millisecondsSinceEpoch);
    return autoDeleteSince!;
  }

  bool get reduceAnimations => _store.getBool(_reduceAnimations) ?? false;
  Future<void> setReduceAnimations(bool value) =>
      _store.setBool(_reduceAnimations, value);

  bool get hapticFeedback => _store.getBool(_hapticFeedback) ?? true;
  Future<void> setHapticFeedback(bool value) =>
      _store.setBool(_hapticFeedback, value);

  /// When followed shows were last refreshed together; null if never.
  DateTime? get lastFeedRefreshAt {
    final ms = _store.getInt(_lastFeedRefreshAt);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> setLastFeedRefreshAt(DateTime at) =>
      _store.setInt(_lastFeedRefreshAt, at.millisecondsSinceEpoch);

  /// Notify about new episodes found while the app is away (default off).
  bool get newEpisodeNotifications =>
      _store.getBool(_newEpisodeNotifications) ?? false;
  Future<void> setNewEpisodeNotifications(bool value) =>
      _store.setBool(_newEpisodeNotifications, value);

  /// When the library of account [uid] was last synced; null if never.
  DateTime? lastSyncedAt(String uid) {
    final ms = _store.getInt('$_lastSyncedAt.$uid');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> setLastSyncedAt(String uid, DateTime at) =>
      _store.setInt('$_lastSyncedAt.$uid', at.millisecondsSinceEpoch);

  /// Id of the account this device's library was last synced with.
  String? get syncAccount => _store.getString(_syncAccount);
  Future<void> setSyncAccount(String uid) =>
      _store.setString(_syncAccount, uid);

  /// Id of the account whose cloud data is being deleted. Set until it is
  /// signed out, so nothing goes up again if the app closes halfway.
  String? get syncDeletingAccount => _store.getString(_syncDeleting);
  Future<void> setSyncDeletingAccount(String? uid) => uid == null
      ? _store.remove(_syncDeleting)
      : _store.setString(_syncDeleting, uid);

  /// Recent search queries, newest first (max [maxRecentSearches]).
  List<String> get recentSearches {
    final raw = _store.getString(_recentSearches);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List<Object?>) return const [];
      return decoded.whereType<String>().take(maxRecentSearches).toList();
    } on FormatException {
      return const [];
    }
  }

  Future<void> setRecentSearches(List<String> queries) => _store.setString(
    _recentSearches,
    jsonEncode(queries.take(maxRecentSearches).toList()),
  );

  String? get librarySortName => _store.getString(_librarySort);
  Future<void> setLibrarySortName(String name) =>
      _store.setString(_librarySort, name);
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
    required this.playbackSpeed,
    this.continuousPlayback = true,
    this.skipSilence = false,
    this.volumeBoost = false,
  });

  final int skipBackSeconds;
  final int skipForwardSeconds;
  final double playbackSpeed;
  final bool continuousPlayback;
  final bool skipSilence;
  final bool volumeBoost;

  PlaybackSettings copyWith({
    int? skipBackSeconds,
    int? skipForwardSeconds,
    double? playbackSpeed,
    bool? continuousPlayback,
    bool? skipSilence,
    bool? volumeBoost,
  }) => PlaybackSettings(
    skipBackSeconds: skipBackSeconds ?? this.skipBackSeconds,
    skipForwardSeconds: skipForwardSeconds ?? this.skipForwardSeconds,
    playbackSpeed: playbackSpeed ?? this.playbackSpeed,
    continuousPlayback: continuousPlayback ?? this.continuousPlayback,
    skipSilence: skipSilence ?? this.skipSilence,
    volumeBoost: volumeBoost ?? this.volumeBoost,
  );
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
      playbackSpeed: normalizePlaybackSpeed(prefs.playbackSpeed),
      continuousPlayback: prefs.continuousPlayback,
      skipSilence: prefs.skipSilence,
      volumeBoost: prefs.volumeBoost,
    );
  }

  Future<void> setContinuousPlayback(bool value) async {
    await ref.read(appPreferencesProvider).setContinuousPlayback(value);
    state = state.copyWith(continuousPlayback: value);
  }

  Future<void> setSkipSilence(bool value) async {
    await ref.read(appPreferencesProvider).setSkipSilence(value);
    state = state.copyWith(skipSilence: value);
  }

  Future<void> setVolumeBoost(bool value) async {
    await ref.read(appPreferencesProvider).setVolumeBoost(value);
    state = state.copyWith(volumeBoost: value);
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
    state = state.copyWith(skipBackSeconds: seconds);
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
    state = state.copyWith(skipForwardSeconds: seconds);
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final normalized = normalizePlaybackSpeed(speed);
    await ref.read(appPreferencesProvider).setPlaybackSpeed(normalized);
    state = state.copyWith(playbackSpeed: normalized);
  }
}

/// Touch feedback preference.
final class AppBehaviorSettings {
  const AppBehaviorSettings({required this.hapticFeedback});

  final bool hapticFeedback;
}

final appBehaviorSettingsProvider =
    NotifierProvider<AppBehaviorSettingsController, AppBehaviorSettings>(
      AppBehaviorSettingsController.new,
    );

class AppBehaviorSettingsController extends Notifier<AppBehaviorSettings> {
  @override
  AppBehaviorSettings build() {
    final haptics = ref.watch(appPreferencesProvider).hapticFeedback;
    AppHaptics.enabled = haptics;
    return AppBehaviorSettings(hapticFeedback: haptics);
  }

  Future<void> setHapticFeedback(bool value) async {
    await ref.read(appPreferencesProvider).setHapticFeedback(value);
    AppHaptics.enabled = value;
    state = AppBehaviorSettings(hapticFeedback: value);
  }
}

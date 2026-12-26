import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:pod_cast_app/l10n/gen/app_localizations.dart';
import 'package:podcast_core/podcast_core.dart';

void main() {
  test('defaults', () {
    final p = AppPreferences(InMemoryKeyValueStore());
    expect(p.onboardingDone, isFalse);
    expect(p.themeMode, ThemeMode.system);
    expect(p.useWallpaperColors, isFalse);
    expect(p.skipForwardSeconds, 30);
    expect(p.skipBackSeconds, 10);
    expect(p.playbackSpeed, 1.0);
    expect(p.skipSilence, isFalse);
    expect(p.volumeBoost, isFalse);
    expect(p.continuousPlayback, isTrue);
    expect(p.newEpisodeNotifications, isFalse);
    expect(p.downloadWifiOnly, isTrue);
    expect(p.autoDownloadDefault, isFalse);
    expect(p.keepLatestDownloads, const KeepLatestSetting.all());
    expect(p.autoDeletePlayedDownloads, isTrue);
    expect(p.reduceAnimations, isFalse);
    expect(p.hapticFeedback, isTrue);
    expect(p.lastSyncedAt('u'), isNull);
  });

  test('round trips and per-uid sync time', () async {
    final store = InMemoryKeyValueStore();
    final p = AppPreferences(store);
    await p.setThemeMode(ThemeMode.dark);
    await p.setUseWallpaperColors(true);
    await p.setSkipBackSeconds(15);
    await p.setSkipForwardSeconds(45);
    await p.setPlaybackSpeed(1.25);
    await p.setSkipSilence(true);
    await p.setVolumeBoost(true);
    await p.setContinuousPlayback(false);
    await p.setNewEpisodeNotifications(true);
    await p.setDownloadWifiOnly(false);
    await p.setAutoDownloadDefault(true);
    await p.setKeepLatestDownloads(const KeepLatestSetting.count(3));
    await p.setAutoDeletePlayedDownloads(false);
    await p.setReduceAnimations(true);
    await p.setHapticFeedback(false);
    await p.setLastSyncedAt('a', DateTime(2026, 3));
    expect(p.themeMode, ThemeMode.dark);
    expect(p.useWallpaperColors, isTrue);
    expect(p.skipBackSeconds, 15);
    expect(p.skipForwardSeconds, 45);
    expect(p.playbackSpeed, 1.25);
    expect(p.skipSilence, isTrue);
    expect(p.volumeBoost, isTrue);
    expect(p.continuousPlayback, isFalse);
    expect(p.newEpisodeNotifications, isTrue);
    expect(p.downloadWifiOnly, isFalse);
    expect(p.autoDownloadDefault, isTrue);
    expect(p.keepLatestDownloads, const KeepLatestSetting.count(3));
    expect(p.autoDeletePlayedDownloads, isFalse);
    expect(p.reduceAnimations, isTrue);
    expect(p.hapticFeedback, isFalse);
    expect(store.getBool('download_wifi_only'), isFalse);
    expect(store.getBool('reduce_animations'), isTrue);
    expect(store.getBool('haptic_feedback'), isFalse);
    expect(p.lastSyncedAt('a'), DateTime(2026, 3));
    expect(p.lastSyncedAt('b'), isNull);
  });

  test('duration formatting', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(
      formatClock(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '1:02:03',
    );
    expect(formatClock(const Duration(minutes: 2, seconds: 3)), '2:03');
    expect(formatClock(const Duration(seconds: -5)), '-0:05');
    expect(formatMinutes(l10n, const Duration(minutes: 52)), '52 min');
    expect(
      formatMinutes(l10n, const Duration(hours: 1, minutes: 5)),
      '1 hr 5 min',
    );
    expect(formatMinutes(l10n, const Duration(seconds: 40)), '40 sec');
  });
}

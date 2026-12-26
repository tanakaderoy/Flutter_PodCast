import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/features/downloads/data/background_download_engine.dart';
import 'package:pod_cast_app/features/downloads/data/sqflite_download_repository.dart';
import 'package:pod_cast_app/features/downloads/data/sqflite_podcast_settings_repository.dart';
import 'package:pod_cast_app/features/downloads/domain/download_automation_service.dart';
import 'package:pod_cast_app/features/downloads/domain/download_engine.dart';
import 'package:pod_cast_app/features/downloads/domain/download_manager.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/downloads/domain/download_repository.dart';
import 'package:pod_cast_app/features/downloads/domain/podcast_download_settings.dart';
import 'package:pod_cast_app/features/downloads/domain/podcast_settings_repository.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/features/queue/data/queue_providers.dart';
import 'package:podcast_core/podcast_core.dart';

final downloadRepositoryProvider = Provider<DownloadRepository>(
  (ref) => SqfliteDownloadRepository(
    ref.watch(databaseProvider),
    ref.watch(tableChangeBusProvider),
  ),
);

final podcastSettingsRepositoryProvider = Provider<PodcastSettingsRepository>(
  (ref) => SqflitePodcastSettingsRepository(
    ref.watch(databaseProvider),
    ref.watch(tableChangeBusProvider),
  ),
);

final downloadEngineProvider = Provider<DownloadEngine>(
  (ref) => BackgroundDownloadEngine(),
);

final downloadFilesProvider = Provider<DownloadFiles>(
  (ref) => AppSupportDownloadFiles(),
);

/// Created in `bootstrap` (playback needs it before the widget tree exists)
/// and overridden; the default builds one from the other providers.
final downloadManagerProvider = Provider<DownloadManager>((ref) {
  final prefs = ref.watch(appPreferencesProvider);
  final manager = DownloadManager(
    repo: ref.watch(downloadRepositoryProvider),
    engine: ref.watch(downloadEngineProvider),
    files: ref.watch(downloadFilesProvider),
    clock: ref.watch(clockProvider),
    wifiOnly: () => prefs.downloadWifiOnly,
  );
  ref.onDispose(manager.dispose);
  return manager;
});

final downloadAutomationProvider = Provider<DownloadAutomationService>(
  (ref) => DownloadAutomationService(
    downloads: ref.watch(downloadManagerProvider),
    downloadRepo: ref.watch(downloadRepositoryProvider),
    podcastRepo: ref.watch(podcastRepositoryProvider),
    settingsRepo: ref.watch(podcastSettingsRepositoryProvider),
    libraryRepo: ref.watch(libraryRepositoryProvider),
    inboxRepo: ref.watch(inboxRepositoryProvider),
    queueRepo: ref.watch(queueRepositoryProvider),
    prefs: ref.watch(appPreferencesProvider),
    currentlyPlayingEpisodeId: () =>
        ref.read(playbackEngineProvider).currentNowPlaying?.episode.id,
    clock: ref.watch(clockProvider),
  ),
);

/// Every download row by episode id; rows and buttons select from it.
final downloadsMapProvider = StreamProvider<Map<String, DownloadInfo>>(
  (ref) => ref.watch(downloadRepositoryProvider).watchAll(),
);

/// The download of one episode, or `null`.
final downloadInfoProvider = Provider.family<DownloadInfo?, String>(
  (ref, episodeId) =>
      ref.watch(downloadsMapProvider.select((a) => a.value?[episodeId])),
);

final downloadEntriesProvider = StreamProvider<List<DownloadEntry>>(
  (ref) => ref.watch(downloadRepositoryProvider).watchEntries(),
);

final downloadUsageProvider = StreamProvider<DownloadUsage>(
  (ref) => ref.watch(downloadRepositoryProvider).watchUsage(),
);

final storageByPodcastProvider = StreamProvider<List<PodcastStorageUsage>>(
  (ref) => ref.watch(downloadRepositoryProvider).watchStorageByPodcast(),
);

final podcastSettingsMapProvider =
    StreamProvider<Map<String, PodcastDownloadSettings>>(
      (ref) => ref.watch(podcastSettingsRepositoryProvider).watchAll(),
    );

final podcastDownloadSettingsProvider =
    Provider.family<PodcastDownloadSettings?, String>(
      (ref, feedUrl) => ref.watch(
        podcastSettingsMapProvider.select(
          (a) => a.value?[SafeUrl.canonicalFeedUrl(feedUrl)],
        ),
      ),
    );

/// Number of downloads (queued, running, paused, complete) of a show (asked when unfollowing).
final podcastDownloadCountProvider = FutureProvider.autoDispose
    .family<int, String>(
      (ref, feedUrl) =>
          ref.read(downloadRepositoryProvider).downloadCountForFeed(feedUrl),
    );

/// "Download on Wi-Fi only" setting.
final downloadWifiOnlyProvider =
    NotifierProvider<DownloadWifiOnlyController, bool>(
      DownloadWifiOnlyController.new,
    );

class DownloadWifiOnlyController extends Notifier<bool> {
  @override
  bool build() => ref.watch(appPreferencesProvider).downloadWifiOnly;

  Future<void> set(bool value) async {
    await ref.read(appPreferencesProvider).setDownloadWifiOnly(value);
    state = value;
    await ref.read(downloadManagerProvider).wifiOnlyChanged();
  }
}

/// Global default for auto-downloading new episodes of followed shows.
final autoDownloadDefaultProvider =
    NotifierProvider<AutoDownloadDefaultController, bool>(
      AutoDownloadDefaultController.new,
    );

class AutoDownloadDefaultController extends Notifier<bool> {
  @override
  bool build() => ref.watch(appPreferencesProvider).autoDownloadDefault;

  Future<void> set(bool value) async {
    await ref.read(appPreferencesProvider).setAutoDownloadDefault(value);
    state = value;
  }
}

/// Global default for keeping latest N downloaded episodes per show.
final keepLatestDownloadsProvider =
    NotifierProvider<KeepLatestDownloadsController, KeepLatestSetting>(
      KeepLatestDownloadsController.new,
    );

class KeepLatestDownloadsController extends Notifier<KeepLatestSetting> {
  @override
  KeepLatestSetting build() =>
      ref.watch(appPreferencesProvider).keepLatestDownloads;

  Future<void> set(KeepLatestSetting value) async {
    await ref.read(appPreferencesProvider).setKeepLatestDownloads(value);
    state = value;
  }
}

/// Global toggle for deleting downloads 24 hours after being marked played.
final autoDeletePlayedDownloadsProvider =
    NotifierProvider<AutoDeletePlayedDownloadsController, bool>(
      AutoDeletePlayedDownloadsController.new,
    );

class AutoDeletePlayedDownloadsController extends Notifier<bool> {
  @override
  bool build() => ref.watch(appPreferencesProvider).autoDeletePlayedDownloads;

  Future<void> set(bool value) async {
    await ref.read(appPreferencesProvider).setAutoDeletePlayedDownloads(value);
    state = value;
  }
}

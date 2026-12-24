import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/features/downloads/data/background_download_engine.dart';
import 'package:pod_cast_app/features/downloads/data/sqflite_download_repository.dart';
import 'package:pod_cast_app/features/downloads/domain/download_engine.dart';
import 'package:pod_cast_app/features/downloads/domain/download_manager.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/downloads/domain/download_repository.dart';

final downloadRepositoryProvider = Provider<DownloadRepository>(
  (ref) => SqfliteDownloadRepository(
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

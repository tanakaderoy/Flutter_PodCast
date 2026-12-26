import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:podcast_core/podcast_core.dart';

/// Persistence for the `downloads` table.
abstract interface class DownloadRepository {
  /// Every download row keyed by episode id (rows, buttons).
  Stream<Map<String, DownloadInfo>> watchAll();

  /// Downloads joined with their episodes, newest first.
  Stream<List<DownloadEntry>> watchEntries();

  /// Count, size and played count of complete downloads.
  Stream<DownloadUsage> watchUsage();

  /// Complete downloads aggregated by podcast, largest first.
  Stream<List<PodcastStorageUsage>> watchStorageByPodcast();

  /// Snapshots of complete downloads for automatic storage cleanup.
  Future<List<DownloadedEpisodeSnapshot>> completeDownloadSnapshots();

  Future<DownloadInfo?> get(String episodeId);

  Future<DownloadInfo?> byTaskId(String taskId);

  Future<List<DownloadInfo>> all();

  /// Ids of episodes of [feedUrl] that have a download row.
  Future<List<String>> episodeIdsForFeed(String feedUrl);

  /// Ids of complete downloads whose episode is marked played.
  Future<List<String>> playedEpisodeIds();

  /// Complete downloads of [feedUrl].
  Future<int> completeCountForFeed(String feedUrl);

  /// Queued, running, paused and complete downloads of [feedUrl].
  Future<int> downloadCountForFeed(String feedUrl);

  Future<void> upsert(DownloadInfo info);

  Future<void> delete(String episodeId);
}

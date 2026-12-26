import 'package:pod_cast_app/features/downloads/domain/podcast_download_settings.dart';
import 'package:podcast_core/podcast_core.dart';

/// Persistence for per-podcast download and retention overrides (`podcast_settings`).
abstract interface class PodcastSettingsRepository {
  /// All stored per-podcast overrides keyed by canonical feed URL.
  Stream<Map<String, PodcastDownloadSettings>> watchAll();

  /// Stored override for [feedUrl], or `null` when using all defaults.
  Stream<PodcastDownloadSettings?> watchForPodcast(String feedUrl);

  Future<Map<String, PodcastDownloadSettings>> all();

  Future<PodcastDownloadSettings?> getForPodcast(String feedUrl);

  /// Updates the auto-download override for [feedUrl] (`null` = use default).
  Future<void> setAutoDownload(String feedUrl, bool? value);

  /// Updates the keep-latest override for [feedUrl] (`null` = use default).
  Future<void> setKeepLatest(String feedUrl, KeepLatestSetting? value);
}

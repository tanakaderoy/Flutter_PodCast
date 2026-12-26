import 'package:logging/logging.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/features/downloads/domain/download_manager.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/downloads/domain/download_repository.dart';
import 'package:pod_cast_app/features/downloads/domain/podcast_settings_repository.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:pod_cast_app/features/library/domain/library_repository.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:pod_cast_app/features/queue/domain/queue_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// Coordinates auto-downloading newly refreshed episodes and automatic storage
/// cleanup using pure-Dart policies in `podcast_core`.
final class DownloadAutomationService {
  DownloadAutomationService({
    required this._downloads,
    required this._downloadRepo,
    required this._podcastRepo,
    required this._settingsRepo,
    required this._libraryRepo,
    required this._inboxRepo,
    required this._queueRepo,
    required this._prefs,
    required this._currentlyPlayingEpisodeId,
    required this._clock,
  });

  static final _log = Logger('DownloadAutomationService');

  final DownloadManager _downloads;
  final DownloadRepository _downloadRepo;
  final PodcastRepository _podcastRepo;
  final PodcastSettingsRepository _settingsRepo;
  final LibraryRepository _libraryRepo;
  final InboxRepository _inboxRepo;
  final QueueRepository _queueRepo;
  final AppPreferences _prefs;
  final String? Function() _currentlyPlayingEpisodeId;
  final DateTime Function() _clock;

  /// Evaluates [newEpisodes] found by a refresh and queues eligible episodes
  /// for download via [DownloadManager] (which enforces Wi-Fi-only).
  ///
  /// Returns how many episodes were queued. One that fails does not stop the
  /// others.
  Future<int> autoDownloadNewEpisodes(List<NewEpisode> newEpisodes) async {
    if (newEpisodes.isEmpty) return 0;

    final subscribed = {
      for (final p in await _libraryRepo.subscriptions()) p.feedUrl,
    };
    if (subscribed.isEmpty) return 0;

    final settings = await _settingsRepo.all();
    final existingDownloads = {
      for (final d in await _downloadRepo.all()) d.episodeId: d,
    };

    final episodesById = <String, Episode>{};
    final candidates = <AutoDownloadCandidate>[];
    for (final item in newEpisodes) {
      if (episodesById.containsKey(item.id)) continue;
      final episode = await _podcastRepo.episode(item.id);
      if (episode == null) continue;
      episodesById[item.id] = episode;
      final state = await _inboxRepo.state(item.id);
      final dl = existingDownloads[item.id];
      candidates.add(
        AutoDownloadCandidate(
          episodeId: episode.id,
          feedUrl: episode.feedUrl,
          publishedAt: episode.publishedAt,
          isPlayed: state?.played ?? false,
          isAlreadyDownloadedOrActive:
              dl != null && (dl.isActive || dl.isComplete),
          hasValidAudioUrl: SafeUrl.parseHttps(episode.audioUrl) != null,
        ),
      );
    }
    if (candidates.isEmpty) return 0;

    final configs = <String, PodcastAutoDownloadConfig>{
      for (final feedUrl in subscribed)
        feedUrl: PodcastAutoDownloadConfig(
          isSubscribed: true,
          autoDownloadOverride: settings[feedUrl]?.autoDownload,
          keepLatestOverride: settings[feedUrl]?.keepLatest,
        ),
    };

    final selectedIds = selectAutoDownloadEpisodeIds(
      candidates: candidates,
      globalAutoDownloadDefault: _prefs.autoDownloadDefault,
      globalKeepLatest: _prefs.keepLatestDownloads,
      podcastConfigs: configs,
    );
    if (selectedIds.isEmpty) return 0;

    var queued = 0;
    for (final id in selectedIds) {
      final episode = episodesById[id];
      if (episode == null) continue;
      try {
        await _downloads.download(episode, automatic: true);
        queued++;
      } on Object catch (e, s) {
        _log.warning('Auto-download of $id failed', e, s);
      }
    }
    return queued;
  }

  /// Applies automatic storage cleanup (played + 24h grace and per-podcast
  /// keep-latest limits), never deleting episodes in Up Next or currently
  /// playing.
  Future<DownloadRemoval> runCleanup() async {
    final since = await _prefs.ensureAutoDeleteSince(_clock());
    final snapshots = await _downloadRepo.completeDownloadSnapshots();
    if (snapshots.isEmpty) return (removed: 0, failed: 0);

    final queued = {for (final q in await _queueRepo.items()) q.episode.id};
    final currentId = _currentlyPlayingEpisodeId();
    final settings = await _settingsRepo.all();
    final overrides = <String, KeepLatestSetting>{
      for (final s in settings.values) s.feedUrl: ?s.keepLatest,
    };

    final decisions = selectDownloadsToDelete(
      downloads: snapshots,
      now: _clock().toUtc(),
      autoDeletePlayed: _prefs.autoDeletePlayedDownloads,
      autoDeleteSince: since,
      globalKeepLatest: _prefs.keepLatestDownloads,
      podcastKeepLatestOverrides: overrides,
      queuedEpisodeIds: queued,
      currentlyPlayingEpisodeId: currentId,
    );
    if (decisions.isEmpty) return (removed: 0, failed: 0);

    return _downloads.removeIds([for (final d in decisions) d.episodeId]);
  }
}

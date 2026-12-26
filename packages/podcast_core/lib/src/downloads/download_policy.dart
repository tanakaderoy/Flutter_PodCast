import 'package:meta/meta.dart';

/// Supported finite values for "Keep latest N downloaded episodes".
const kKeepLatestCounts = <int>[1, 3, 5, 10];

/// Grace period before a played episode's download is eligible for deletion.
const kPlayedDeleteGracePeriod = Duration(hours: 24);

/// Retention limit for downloaded episodes of a podcast: either a positive
/// episode count or unlimited ([KeepLatestSetting.all]).
@immutable
final class KeepLatestSetting {
  /// Keeps at most [count] latest downloaded episodes.
  const KeepLatestSetting.count(int this.count)
    : assert(count > 0, 'count must be positive');

  /// Keeps all downloaded episodes without an episode-count cap.
  const KeepLatestSetting.all() : count = null;

  /// Maximum downloaded episodes to keep, or `null` when unlimited.
  final int? count;

  /// Whether all downloaded episodes are kept.
  bool get isAll => count == null;

  @override
  bool operator ==(Object other) =>
      other is KeepLatestSetting && other.count == count;

  @override
  int get hashCode => count.hashCode;

  @override
  String toString() =>
      count == null ? 'KeepLatestSetting.all()' : 'KeepLatestSetting($count)';
}

/// Supported choices for "Keep latest N downloaded episodes" (`1/3/5/10/all`).
const kKeepLatestSettings = <KeepLatestSetting>[
  KeepLatestSetting.count(1),
  KeepLatestSetting.count(3),
  KeepLatestSetting.count(5),
  KeepLatestSetting.count(10),
  KeepLatestSetting.all(),
];

/// Returns whether an episode found during a feed refresh should be queued for
/// auto-download.
bool shouldAutoDownload({
  required bool isSubscribed,
  required bool globalDefault,
  bool? podcastOverride,
  required bool isPlayed,
  required bool isAlreadyDownloadedOrActive,
  required bool hasValidAudioUrl,
}) {
  if (!isSubscribed) return false;
  final enabled = podcastOverride ?? globalDefault;
  if (!enabled) return false;
  if (isPlayed) return false;
  if (isAlreadyDownloadedOrActive) return false;
  if (!hasValidAudioUrl) return false;
  return true;
}

/// Metadata for a newly discovered episode evaluated for auto-download.
@immutable
final class AutoDownloadCandidate {
  const AutoDownloadCandidate({
    required this.episodeId,
    required this.feedUrl,
    this.publishedAt,
    this.isPlayed = false,
    this.isAlreadyDownloadedOrActive = false,
    this.hasValidAudioUrl = true,
  });

  final String episodeId;
  final String feedUrl;
  final DateTime? publishedAt;
  final bool isPlayed;
  final bool isAlreadyDownloadedOrActive;
  final bool hasValidAudioUrl;
}

/// Per-podcast overrides used when selecting auto-downloads.
@immutable
final class PodcastAutoDownloadConfig {
  const PodcastAutoDownloadConfig({
    this.isSubscribed = true,
    this.autoDownloadOverride,
    this.keepLatestOverride,
  });

  final bool isSubscribed;

  /// `null` inherits the global default.
  final bool? autoDownloadOverride;

  /// `null` inherits the global keep-latest setting.
  final KeepLatestSetting? keepLatestOverride;
}

/// Selects the episode IDs that should be queued for auto-download from
/// [candidates], newest first per podcast and capped by each podcast's
/// effective keep-latest limit when set.
List<String> selectAutoDownloadEpisodeIds({
  required List<AutoDownloadCandidate> candidates,
  required bool globalAutoDownloadDefault,
  KeepLatestSetting globalKeepLatest = const KeepLatestSetting.all(),
  Map<String, PodcastAutoDownloadConfig> podcastConfigs = const {},
}) {
  if (candidates.isEmpty) return const [];

  final byFeed = <String, List<AutoDownloadCandidate>>{};
  for (final candidate in candidates) {
    final config =
        podcastConfigs[candidate.feedUrl] ??
        const PodcastAutoDownloadConfig(isSubscribed: false);
    if (!shouldAutoDownload(
      isSubscribed: config.isSubscribed,
      globalDefault: globalAutoDownloadDefault,
      podcastOverride: config.autoDownloadOverride,
      isPlayed: candidate.isPlayed,
      isAlreadyDownloadedOrActive: candidate.isAlreadyDownloadedOrActive,
      hasValidAudioUrl: candidate.hasValidAudioUrl,
    )) {
      continue;
    }
    (byFeed[candidate.feedUrl] ??= []).add(candidate);
  }

  final selected = <String>[];
  for (final entry in byFeed.entries) {
    final config = podcastConfigs[entry.key]!;
    final episodes = entry.value..sort(_compareCandidatesNewestFirst);
    final limit = (config.keepLatestOverride ?? globalKeepLatest).count;
    final capped = limit != null && limit > 0 ? episodes.take(limit) : episodes;
    for (final episode in capped) {
      selected.add(episode.episodeId);
    }
  }
  return selected;
}

int _compareCandidatesNewestFirst(
  AutoDownloadCandidate a,
  AutoDownloadCandidate b,
) {
  final pubCmp = _compareNullableDateDesc(a.publishedAt, b.publishedAt);
  if (pubCmp != 0) return pubCmp;
  return a.episodeId.compareTo(b.episodeId);
}

/// Snapshot of a completed download used to evaluate automatic storage cleanup.
@immutable
final class DownloadedEpisodeSnapshot {
  const DownloadedEpisodeSnapshot({
    required this.episodeId,
    required this.feedUrl,
    required this.downloadedAt,
    this.publishedAt,
    this.isPlayed = false,
    this.playedAt,
    this.playedNoticedAt,
    this.isSubscribed = true,
    this.isAutomatic = false,
  });

  final String episodeId;
  final String feedUrl;
  final DateTime downloadedAt;
  final DateTime? publishedAt;
  final bool isPlayed;

  /// When the episode went from not played to played; null when that was never
  /// seen (played before this was tracked).
  final DateTime? playedAt;

  /// When this device learned of the play, later than [playedAt] for one synced
  /// from another device. The grace period starts at the later of the two.
  final DateTime? playedNoticedAt;
  final bool isSubscribed;

  /// Started by auto-download, not by the user.
  final bool isAutomatic;
}

/// Why automatic storage cleanup chose to delete a downloaded episode.
enum CleanupReason { playedGraceExpired, exceededKeepLatest }

/// A download selected for deletion by automatic storage cleanup.
@immutable
final class CleanupDecision {
  const CleanupDecision({required this.episodeId, required this.reason});

  final String episodeId;
  final CleanupReason reason;

  @override
  bool operator ==(Object other) =>
      other is CleanupDecision &&
      other.episodeId == episodeId &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(episodeId, reason);

  @override
  String toString() => 'CleanupDecision($episodeId, $reason)';
}

/// Returns which completed [downloads] should be deleted automatically.
///
/// A played episode is only deleted when it was played after it was downloaded
/// and not before [autoDeleteSince]. "Keep latest" only counts and removes
/// automatic downloads.
///
/// Episodes in [queuedEpisodeIds] (Up Next) or matching
/// [currentlyPlayingEpisodeId] are never returned.
List<CleanupDecision> selectDownloadsToDelete({
  required List<DownloadedEpisodeSnapshot> downloads,
  required DateTime now,
  required bool autoDeletePlayed,
  required DateTime autoDeleteSince,
  Duration playedGracePeriod = kPlayedDeleteGracePeriod,
  KeepLatestSetting globalKeepLatest = const KeepLatestSetting.all(),
  Map<String, KeepLatestSetting> podcastKeepLatestOverrides = const {},
  Set<String> queuedEpisodeIds = const {},
  String? currentlyPlayingEpisodeId,
}) {
  if (downloads.isEmpty) return const [];

  final protected = <String>{...queuedEpisodeIds, ?currentlyPlayingEpisodeId};
  final decisions = <String, CleanupDecision>{};

  if (autoDeletePlayed) {
    for (final d in downloads) {
      if (protected.contains(d.episodeId)) continue;
      final playedAt = d.playedAt;
      if (!d.isPlayed || playedAt == null) continue;
      if (playedAt.isBefore(d.downloadedAt) ||
          playedAt.isBefore(autoDeleteSince)) {
        continue;
      }
      final noticedAt = d.playedNoticedAt;
      final graceFrom = noticedAt != null && noticedAt.isAfter(playedAt)
          ? noticedAt
          : playedAt;
      if (now.difference(graceFrom) >= playedGracePeriod) {
        decisions[d.episodeId] = CleanupDecision(
          episodeId: d.episodeId,
          reason: CleanupReason.playedGraceExpired,
        );
      }
    }
  }

  final byFeed = <String, List<DownloadedEpisodeSnapshot>>{};
  for (final d in downloads) {
    // Episodes already slated for played-grace deletion should not occupy a
    // keep-latest slot and push out an unplayed episode.
    if (!d.isAutomatic || decisions.containsKey(d.episodeId)) continue;
    (byFeed[d.feedUrl] ??= []).add(d);
  }

  for (final entry in byFeed.entries) {
    final group = entry.value;
    final override = podcastKeepLatestOverrides[entry.key];
    final subscribed = group.any((d) => d.isSubscribed);
    final effective =
        override ??
        (subscribed ? globalKeepLatest : const KeepLatestSetting.all());
    final limit = effective.count;
    if (limit == null || limit <= 0 || group.length <= limit) continue;

    group.sort(_compareSnapshotsNewestFirst);
    for (final d in group.skip(limit)) {
      if (protected.contains(d.episodeId)) continue;
      decisions[d.episodeId] = CleanupDecision(
        episodeId: d.episodeId,
        reason: CleanupReason.exceededKeepLatest,
      );
    }
  }

  return decisions.values.toList();
}

int _compareSnapshotsNewestFirst(
  DownloadedEpisodeSnapshot a,
  DownloadedEpisodeSnapshot b,
) {
  final pubCmp = _compareNullableDateDesc(a.publishedAt, b.publishedAt);
  if (pubCmp != 0) return pubCmp;
  final dlCmp = b.downloadedAt.compareTo(a.downloadedAt);
  if (dlCmp != 0) return dlCmp;
  return a.episodeId.compareTo(b.episodeId);
}

int _compareNullableDateDesc(DateTime? a, DateTime? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return b.compareTo(a);
}

import 'package:flutter/foundation.dart' show immutable;
import 'package:podcast_core/podcast_core.dart';

/// Persisted download state. The enum index is stored in `downloads.status`,
/// so never reorder; append only.
enum DownloadStatus { queued, running, paused, complete, failed, canceled }

/// Why a download failed, stored in `downloads.error` by name.
enum DownloadErrorKind {
  /// No connection, or it dropped.
  network,

  /// The device is full or the file could not be written.
  storage,

  /// The server refused or did not have the file.
  http,

  /// Anything else (bad URL, platform error).
  unknown;

  static DownloadErrorKind? parse(String? name) {
    for (final k in values) {
      if (k.name == name) return k;
    }
    return name == null ? null : unknown;
  }
}

/// One row of the `downloads` table.
@immutable
final class DownloadInfo {
  const DownloadInfo({
    required this.episodeId,
    required this.status,
    required this.updatedAt,
    this.taskId,
    this.relativePath,
    this.bytesTotal,
    this.bytesDone = 0,
    this.error,
    this.automatic = false,
  });

  final String episodeId;

  /// Identifies the platform task; changes with every (re)start so late
  /// events of an older task can be ignored.
  final String? taskId;
  final DownloadStatus status;

  /// Path below the downloads directory (never absolute: the app container
  /// can move between launches).
  final String? relativePath;
  final int? bytesTotal;
  final int bytesDone;
  final DownloadErrorKind? error;
  final DateTime updatedAt;

  /// Started by auto-download; false once the user asks for it too.
  final bool automatic;

  /// Queued, running or paused: a task exists or can be resumed.
  bool get isActive =>
      status == DownloadStatus.queued ||
      status == DownloadStatus.running ||
      status == DownloadStatus.paused;

  bool get isComplete => status == DownloadStatus.complete;

  /// 0..1, or `null` when the total size is not known.
  double? get fraction {
    final total = bytesTotal;
    if (total == null || total <= 0) return null;
    return (bytesDone / total).clamp(0.0, 1.0);
  }

  DownloadInfo copyWith({
    String? taskId,
    DownloadStatus? status,
    String? relativePath,
    int? bytesTotal,
    int? bytesDone,
    DownloadErrorKind? error,
    bool clearError = false,
    DateTime? updatedAt,
    bool? automatic,
  }) => DownloadInfo(
    episodeId: episodeId,
    taskId: taskId ?? this.taskId,
    status: status ?? this.status,
    relativePath: relativePath ?? this.relativePath,
    bytesTotal: bytesTotal ?? this.bytesTotal,
    bytesDone: bytesDone ?? this.bytesDone,
    error: clearError ? null : (error ?? this.error),
    updatedAt: updatedAt ?? this.updatedAt,
    automatic: automatic ?? this.automatic,
  );

  @override
  bool operator ==(Object other) =>
      other is DownloadInfo &&
      other.episodeId == episodeId &&
      other.taskId == taskId &&
      other.status == status &&
      other.relativePath == relativePath &&
      other.bytesTotal == bytesTotal &&
      other.bytesDone == bytesDone &&
      other.error == error &&
      other.updatedAt == updatedAt &&
      other.automatic == automatic;

  @override
  int get hashCode => Object.hash(
    episodeId,
    taskId,
    status,
    relativePath,
    bytesTotal,
    bytesDone,
    error,
    updatedAt,
    automatic,
  );

  @override
  String toString() =>
      'DownloadInfo($episodeId, $status, $bytesDone/$bytesTotal, $error)';
}

/// A download joined with its episode, for lists.
@immutable
final class DownloadEntry {
  const DownloadEntry({
    required this.info,
    required this.episode,
    this.podcast,
  });

  final DownloadInfo info;
  final Episode episode;
  final Podcast? podcast;
}

/// Outcome of a bulk removal: complete downloads removed, and downloads whose
/// file could not be deleted.
typedef DownloadRemoval = ({int removed, int failed});

/// Complete downloads: how many and how much space they use.
@immutable
final class DownloadUsage {
  const DownloadUsage({this.count = 0, this.bytes = 0, this.playedCount = 0});

  final int count;
  final int bytes;

  /// How many of the [count] episodes are marked played.
  final int playedCount;

  @override
  bool operator ==(Object other) =>
      other is DownloadUsage &&
      other.count == count &&
      other.bytes == bytes &&
      other.playedCount == playedCount;

  @override
  int get hashCode => Object.hash(count, bytes, playedCount);
}

/// Complete downloads aggregated per podcast for storage breakdown.
@immutable
final class PodcastStorageUsage {
  const PodcastStorageUsage({
    required this.feedUrl,
    required this.title,
    this.artworkUrl,
    required this.episodeCount,
    required this.bytes,
  });

  final String feedUrl;
  final String title;
  final String? artworkUrl;
  final int episodeCount;
  final int bytes;

  @override
  bool operator ==(Object other) =>
      other is PodcastStorageUsage &&
      other.feedUrl == feedUrl &&
      other.title == title &&
      other.artworkUrl == artworkUrl &&
      other.episodeCount == episodeCount &&
      other.bytes == bytes;

  @override
  int get hashCode =>
      Object.hash(feedUrl, title, artworkUrl, episodeCount, bytes);
}

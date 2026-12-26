import 'package:flutter/foundation.dart' show immutable;
import 'package:podcast_core/podcast_core.dart';

/// Per-podcast overrides for auto-download and episode retention.
@immutable
final class PodcastDownloadSettings {
  const PodcastDownloadSettings({
    required this.feedUrl,
    this.autoDownload,
    this.keepLatest,
  });

  final String feedUrl;

  /// `null` inherits the global auto-download default.
  final bool? autoDownload;

  /// `null` inherits the global keep-latest setting.
  final KeepLatestSetting? keepLatest;

  bool get isDefault => autoDownload == null && keepLatest == null;

  PodcastDownloadSettings copyWith({
    bool? autoDownload,
    bool clearAutoDownload = false,
    KeepLatestSetting? keepLatest,
    bool clearKeepLatest = false,
  }) => PodcastDownloadSettings(
    feedUrl: feedUrl,
    autoDownload: clearAutoDownload
        ? null
        : (autoDownload ?? this.autoDownload),
    keepLatest: clearKeepLatest ? null : (keepLatest ?? this.keepLatest),
  );

  @override
  bool operator ==(Object other) =>
      other is PodcastDownloadSettings &&
      other.feedUrl == feedUrl &&
      other.autoDownload == autoDownload &&
      other.keepLatest == keepLatest;

  @override
  int get hashCode => Object.hash(feedUrl, autoDownload, keepLatest);

  @override
  String toString() =>
      'PodcastDownloadSettings($feedUrl, auto=$autoDownload, keep=$keepLatest)';
}

import 'package:meta/meta.dart';

import '../net/safe_url.dart';
import 'episode.dart';
import 'podcast.dart';

/// One episode row of an iTunes episode search response.
@immutable
final class EpisodeSearchResult {
  const EpisodeSearchResult({
    required this.itunesId,
    required this.title,
    required this.feedUrl,
    required this.audioUrl,
    this.podcastTitle = '',
    this.podcastItunesId,
    this.guid,
    this.description = '',
    this.artworkUrl,
    this.duration,
    this.publishedAt,
  });

  /// Decodes one element of the iTunes `results` array for `podcastEpisode`.
  ///
  /// Throws [FormatException] when required identifiers or title are missing.
  factory EpisodeSearchResult.fromItunesJson(Map<String, Object?> json) {
    final id = json['trackId'];
    final title = json['trackName'];
    final feed = SafeUrl.httpsString(json['feedUrl'] as String?);
    final audio = SafeUrl.httpsString(json['episodeUrl'] as String?);
    if (id is! int || title is! String || feed == null || audio == null) {
      throw const FormatException(
        'iTunes episode result without id, title, feedUrl or episodeUrl',
      );
    }
    final millis = json['trackTimeMillis'] as int?;
    final release = json['releaseDate'] as String?;
    return EpisodeSearchResult(
      itunesId: id,
      title: title,
      feedUrl: feed,
      audioUrl: audio,
      podcastTitle: json['collectionName'] as String? ?? '',
      podcastItunesId: json['collectionId'] as int?,
      guid: json['episodeGuid'] as String?,
      description: json['description'] as String? ?? '',
      artworkUrl: SafeUrl.httpsString(
        json['artworkUrl600'] as String? ??
            json['artworkUrl160'] as String? ??
            json['artworkUrl60'] as String?,
      ),
      duration: millis != null && millis > 0
          ? Duration(milliseconds: millis)
          : null,
      publishedAt: release == null ? null : DateTime.tryParse(release)?.toUtc(),
    );
  }

  final int itunesId;
  final String title;
  final String feedUrl;
  final String audioUrl;
  final String podcastTitle;
  final int? podcastItunesId;
  final String? guid;
  final String description;
  final String? artworkUrl;
  final Duration? duration;
  final DateTime? publishedAt;

  /// Converts to an [Episode] model with a stable local id.
  Episode toEpisode() => Episode(
    id: Episode.idOf(feedUrl, guid ?? audioUrl),
    feedUrl: feedUrl,
    guid: guid,
    title: title,
    description: description,
    audioUrl: audioUrl,
    duration: duration,
    publishedAt: publishedAt,
    artworkUrl: artworkUrl,
  );

  /// Minimal [Podcast] metadata for ensuring the parent show exists locally.
  Podcast toPodcast() => Podcast(
    feedUrl: feedUrl,
    itunesId: podcastItunesId,
    title: podcastTitle.isNotEmpty ? podcastTitle : title,
    artworkUrl: artworkUrl,
  );

  @override
  bool operator ==(Object other) =>
      other is EpisodeSearchResult &&
      other.itunesId == itunesId &&
      other.title == title &&
      other.feedUrl == feedUrl &&
      other.audioUrl == audioUrl &&
      other.podcastTitle == podcastTitle &&
      other.podcastItunesId == podcastItunesId &&
      other.guid == guid &&
      other.description == description &&
      other.artworkUrl == artworkUrl &&
      other.duration == duration &&
      other.publishedAt == publishedAt;

  @override
  int get hashCode => Object.hash(
    itunesId,
    title,
    feedUrl,
    audioUrl,
    podcastTitle,
    podcastItunesId,
    guid,
    description,
    artworkUrl,
    duration,
    publishedAt,
  );

  @override
  String toString() => 'EpisodeSearchResult($itunesId, $title)';
}

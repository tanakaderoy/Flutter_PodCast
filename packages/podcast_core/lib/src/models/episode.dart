import 'package:meta/meta.dart';

import 'transcript_ref.dart';

/// One playable item of a feed. Identity is [id] = `idOf(feedUrl, guid ?? audioUrl)`.
@immutable
final class Episode {
  const Episode({
    required this.id,
    required this.feedUrl,
    required this.title,
    required this.audioUrl,
    this.guid,
    this.description = '',
    this.contentHtml,
    this.mimeType,
    this.lengthBytes,
    this.duration,
    this.publishedAt,
    this.artworkUrl,
    this.season,
    this.episodeNumber,
    this.link,
    this.chaptersUrl,
    this.transcripts = const [],
  });

  /// Stable episode key, unique across feeds.
  static String idOf(String feedUrl, String guidOrUrl) => '$feedUrl|$guidOrUrl';

  final String id;
  final String feedUrl;
  final String? guid;
  final String title;

  /// Plain-text summary.
  final String description;

  /// Raw show-notes HTML (`content:encoded` or the HTML description).
  final String? contentHtml;
  final String audioUrl;
  final String? mimeType;
  final int? lengthBytes;
  final Duration? duration;
  final DateTime? publishedAt;
  final String? artworkUrl;
  final int? season;
  final int? episodeNumber;
  final String? link;
  final String? chaptersUrl;
  final List<TranscriptRef> transcripts;

  Episode copyWith({
    String? id,
    String? feedUrl,
    String? guid,
    String? title,
    String? description,
    String? contentHtml,
    String? audioUrl,
    String? mimeType,
    int? lengthBytes,
    Duration? duration,
    DateTime? publishedAt,
    String? artworkUrl,
    int? season,
    int? episodeNumber,
    String? link,
    String? chaptersUrl,
    List<TranscriptRef>? transcripts,
  }) {
    return Episode(
      id: id ?? this.id,
      feedUrl: feedUrl ?? this.feedUrl,
      guid: guid ?? this.guid,
      title: title ?? this.title,
      description: description ?? this.description,
      contentHtml: contentHtml ?? this.contentHtml,
      audioUrl: audioUrl ?? this.audioUrl,
      mimeType: mimeType ?? this.mimeType,
      lengthBytes: lengthBytes ?? this.lengthBytes,
      duration: duration ?? this.duration,
      publishedAt: publishedAt ?? this.publishedAt,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      season: season ?? this.season,
      episodeNumber: episodeNumber ?? this.episodeNumber,
      link: link ?? this.link,
      chaptersUrl: chaptersUrl ?? this.chaptersUrl,
      transcripts: transcripts ?? this.transcripts,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Episode &&
      other.id == id &&
      other.feedUrl == feedUrl &&
      other.guid == guid &&
      other.title == title &&
      other.description == description &&
      other.contentHtml == contentHtml &&
      other.audioUrl == audioUrl &&
      other.mimeType == mimeType &&
      other.lengthBytes == lengthBytes &&
      other.duration == duration &&
      other.publishedAt == publishedAt &&
      other.artworkUrl == artworkUrl &&
      other.season == season &&
      other.episodeNumber == episodeNumber &&
      other.link == link &&
      other.chaptersUrl == chaptersUrl &&
      _listEquals(other.transcripts, transcripts);

  @override
  int get hashCode => Object.hash(
    id,
    feedUrl,
    guid,
    title,
    description,
    contentHtml,
    audioUrl,
    mimeType,
    lengthBytes,
    duration,
    publishedAt,
    artworkUrl,
    season,
    episodeNumber,
    link,
    chaptersUrl,
    Object.hashAll(transcripts),
  );

  @override
  String toString() => 'Episode($title, $id)';
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

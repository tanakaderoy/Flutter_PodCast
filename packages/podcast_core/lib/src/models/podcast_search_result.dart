import 'package:meta/meta.dart';

/// One row of an iTunes search or lookup response.
@immutable
final class PodcastSearchResult {
  const PodcastSearchResult({
    required this.itunesId,
    required this.title,
    this.author = '',
    this.feedUrl,
    this.artworkUrl,
    this.genre,
    this.trackCount,
  });

  /// Decodes one element of the iTunes `results` array.
  ///
  /// Throws [FormatException] when `collectionId` or a name is missing.
  factory PodcastSearchResult.fromItunesJson(Map<String, Object?> json) {
    final id = json['collectionId'] ?? json['trackId'];
    final title = json['collectionName'] ?? json['trackName'];
    if (id is! int || title is! String) {
      throw const FormatException('iTunes result without id or name');
    }
    return PodcastSearchResult(
      itunesId: id,
      title: title,
      author: json['artistName'] as String? ?? '',
      feedUrl: json['feedUrl'] as String?,
      artworkUrl:
          json['artworkUrl600'] as String? ??
          json['artworkUrl100'] as String? ??
          json['artworkUrl60'] as String?,
      genre: json['primaryGenreName'] as String?,
      trackCount: json['trackCount'] as int?,
    );
  }

  final int itunesId;
  final String title;
  final String author;
  final String? feedUrl;
  final String? artworkUrl;
  final String? genre;
  final int? trackCount;

  PodcastSearchResult copyWith({
    int? itunesId,
    String? title,
    String? author,
    String? feedUrl,
    String? artworkUrl,
    String? genre,
    int? trackCount,
  }) {
    return PodcastSearchResult(
      itunesId: itunesId ?? this.itunesId,
      title: title ?? this.title,
      author: author ?? this.author,
      feedUrl: feedUrl ?? this.feedUrl,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      genre: genre ?? this.genre,
      trackCount: trackCount ?? this.trackCount,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PodcastSearchResult &&
      other.itunesId == itunesId &&
      other.title == title &&
      other.author == author &&
      other.feedUrl == feedUrl &&
      other.artworkUrl == artworkUrl &&
      other.genre == genre &&
      other.trackCount == trackCount;

  @override
  int get hashCode => Object.hash(
    itunesId,
    title,
    author,
    feedUrl,
    artworkUrl,
    genre,
    trackCount,
  );

  @override
  String toString() => 'PodcastSearchResult($itunesId, $title)';
}

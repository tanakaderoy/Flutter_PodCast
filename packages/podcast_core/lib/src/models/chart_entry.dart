import 'package:meta/meta.dart';

/// One row of Apple's top-podcasts chart. Has no feed URL: resolve it with a
/// lookup by [itunesId] when opened.
@immutable
final class ChartEntry {
  const ChartEntry({
    required this.itunesId,
    required this.title,
    this.author = '',
    this.artworkUrl,
    this.genres = const [],
  });

  /// Decodes one element of `feed.results` from the marketing-tools RSS API.
  ///
  /// Throws [FormatException] when `id` or `name` is missing.
  factory ChartEntry.fromJson(Map<String, Object?> json) {
    final rawId = json['id'];
    final id = switch (rawId) {
      final int v => v,
      final String v => int.tryParse(v),
      _ => null,
    };
    final name = json['name'];
    if (id == null || name is! String) {
      throw const FormatException('chart entry without id or name');
    }
    final genres = <String>[];
    final rawGenres = json['genres'];
    if (rawGenres is List<Object?>) {
      for (final g in rawGenres) {
        if (g is Map<String, Object?>) {
          final genreName = g['name'];
          if (genreName is String && genreName != 'Podcasts') {
            genres.add(genreName);
          }
        }
      }
    }
    return ChartEntry(
      itunesId: id,
      title: name,
      author: json['artistName'] as String? ?? '',
      artworkUrl: upscaleArtwork(json['artworkUrl100'] as String?),
      genres: genres,
    );
  }

  final int itunesId;
  final String title;
  final String author;
  final String? artworkUrl;
  final List<String> genres;

  ChartEntry copyWith({
    int? itunesId,
    String? title,
    String? author,
    String? artworkUrl,
    List<String>? genres,
  }) {
    return ChartEntry(
      itunesId: itunesId ?? this.itunesId,
      title: title ?? this.title,
      author: author ?? this.author,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      genres: genres ?? this.genres,
    );
  }

  @override
  bool operator ==(Object other) {
    if (other is! ChartEntry ||
        other.itunesId != itunesId ||
        other.title != title ||
        other.author != author ||
        other.artworkUrl != artworkUrl ||
        other.genres.length != genres.length) {
      return false;
    }
    for (var i = 0; i < genres.length; i++) {
      if (other.genres[i] != genres[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(itunesId, title, author, artworkUrl, Object.hashAll(genres));

  @override
  String toString() => 'ChartEntry($itunesId, $title)';
}

/// Apple artwork URLs end in `.../100x100bb.png`; ask for a larger rendition.
String? upscaleArtwork(String? url, {int size = 600}) {
  if (url == null) return null;
  return url.replaceFirst(
    RegExp(r'/\d+x\d+(bb)?\.(png|jpg|jpeg|webp)$'),
    '/${size}x${size}bb.jpg',
  );
}

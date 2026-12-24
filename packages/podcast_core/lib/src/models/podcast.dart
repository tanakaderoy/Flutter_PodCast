import 'package:meta/meta.dart';

/// Feed-level metadata for a podcast. Identity is [feedUrl].
@immutable
final class Podcast {
  const Podcast({
    required this.feedUrl,
    required this.title,
    this.itunesId,
    this.author = '',
    this.description = '',
    this.artworkUrl,
    this.websiteUrl,
    this.categories = const [],
    this.explicit = false,
  });

  final String feedUrl;
  final int? itunesId;
  final String title;
  final String author;

  /// Plain text.
  final String description;
  final String? artworkUrl;
  final String? websiteUrl;
  final List<String> categories;
  final bool explicit;

  Podcast copyWith({
    String? feedUrl,
    int? itunesId,
    String? title,
    String? author,
    String? description,
    String? artworkUrl,
    String? websiteUrl,
    List<String>? categories,
    bool? explicit,
  }) {
    return Podcast(
      feedUrl: feedUrl ?? this.feedUrl,
      itunesId: itunesId ?? this.itunesId,
      title: title ?? this.title,
      author: author ?? this.author,
      description: description ?? this.description,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      websiteUrl: websiteUrl ?? this.websiteUrl,
      categories: categories ?? this.categories,
      explicit: explicit ?? this.explicit,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Podcast &&
      other.feedUrl == feedUrl &&
      other.itunesId == itunesId &&
      other.title == title &&
      other.author == author &&
      other.description == description &&
      other.artworkUrl == artworkUrl &&
      other.websiteUrl == websiteUrl &&
      _listEquals(other.categories, categories) &&
      other.explicit == explicit;

  @override
  int get hashCode => Object.hash(
    feedUrl,
    itunesId,
    title,
    author,
    description,
    artworkUrl,
    websiteUrl,
    Object.hashAll(categories),
    explicit,
  );

  @override
  String toString() => 'Podcast($title, $feedUrl)';
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

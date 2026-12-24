import 'package:meta/meta.dart';

/// A chapter marker (Podcasting 2.0 JSON chapters). Used by ticket #16.
@immutable
final class Chapter {
  const Chapter({
    required this.start,
    required this.title,
    this.url,
    this.imageUrl,
  });

  final Duration start;
  final String title;
  final String? url;
  final String? imageUrl;

  Chapter copyWith({
    Duration? start,
    String? title,
    String? url,
    String? imageUrl,
  }) {
    return Chapter(
      start: start ?? this.start,
      title: title ?? this.title,
      url: url ?? this.url,
      imageUrl: imageUrl ?? this.imageUrl,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Chapter &&
      other.start == start &&
      other.title == title &&
      other.url == url &&
      other.imageUrl == imageUrl;

  @override
  int get hashCode => Object.hash(start, title, url, imageUrl);

  @override
  String toString() => 'Chapter($start, $title)';
}

import 'package:meta/meta.dart';

/// A chapter marker (Podcasting 2.0 JSON chapters or Podlove Simple Chapters).
@immutable
final class Chapter {
  const Chapter({
    required this.start,
    required this.title,
    this.end,
    this.url,
    this.imageUrl,
    this.toc = true,
  });

  /// Decodes the map written by [toJson] (timestamps in milliseconds).
  ///
  /// For the Podcasting 2.0 JSON chapters wire format (seconds in
  /// `startTime`/`endTime` and `img`), use `ChaptersParser.parseJson`.
  ///
  /// Throws [FormatException] when `startMs` is missing or invalid.
  factory Chapter.fromJson(Map<String, Object?> json) {
    final startMs = json['startMs'];
    if (startMs is! int || startMs < 0) {
      throw const FormatException('chapter without valid startMs');
    }
    final endMs = json['endMs'];
    final title = json['title'];
    final url = json['url'];
    final imageUrl = json['imageUrl'];
    final toc = json['toc'];
    return Chapter(
      start: Duration(milliseconds: startMs),
      end: endMs is int && endMs >= startMs
          ? Duration(milliseconds: endMs)
          : null,
      title: title is String ? title : '',
      url: url is String ? url : null,
      imageUrl: imageUrl is String ? imageUrl : null,
      toc: toc is bool ? toc : true,
    );
  }

  final Duration start;
  final Duration? end;
  final String title;
  final String? url;
  final String? imageUrl;
  final bool toc;

  Chapter copyWith({
    Duration? start,
    Duration? end,
    String? title,
    String? url,
    String? imageUrl,
    bool? toc,
  }) {
    return Chapter(
      start: start ?? this.start,
      end: end ?? this.end,
      title: title ?? this.title,
      url: url ?? this.url,
      imageUrl: imageUrl ?? this.imageUrl,
      toc: toc ?? this.toc,
    );
  }

  /// Encodes this chapter using integer milliseconds (`startMs`, `endMs`).
  ///
  /// For the Podcasting 2.0 JSON chapters wire format (seconds in
  /// `startTime`/`endTime` and `img`), use `ChaptersParser.parseJson`.
  Map<String, Object?> toJson() => {
    'startMs': start.inMilliseconds,
    if (end != null) 'endMs': end!.inMilliseconds,
    'title': title,
    if (url != null) 'url': url,
    if (imageUrl != null) 'imageUrl': imageUrl,
    'toc': toc,
  };

  @override
  bool operator ==(Object other) =>
      other is Chapter &&
      other.start == start &&
      other.end == end &&
      other.title == title &&
      other.url == url &&
      other.imageUrl == imageUrl &&
      other.toc == toc;

  @override
  int get hashCode => Object.hash(start, end, title, url, imageUrl, toc);

  @override
  String toString() =>
      'Chapter($start${end != null ? '..$end' : ''}, $title'
      '${toc ? '' : ', toc: false'})';
}

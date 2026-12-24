import 'package:meta/meta.dart';

/// A `podcast:transcript` reference (Podcasting 2.0).
@immutable
final class TranscriptRef {
  const TranscriptRef({
    required this.url,
    required this.type,
    this.language,
    this.rel,
  });

  /// Decodes the map written by [toJson].
  factory TranscriptRef.fromJson(Map<String, Object?> json) => TranscriptRef(
    url: json['url'] as String? ?? '',
    type: json['type'] as String? ?? '',
    language: json['language'] as String?,
    rel: json['rel'] as String?,
  );

  final String url;

  /// MIME type, e.g. `text/vtt`, `application/srt`, `application/json`.
  final String type;
  final String? language;

  /// Optional relation, e.g. `captions`.
  final String? rel;

  Map<String, Object?> toJson() => {
    'url': url,
    'type': type,
    if (language != null) 'language': language,
    if (rel != null) 'rel': rel,
  };

  @override
  bool operator ==(Object other) =>
      other is TranscriptRef &&
      other.url == url &&
      other.type == type &&
      other.language == language &&
      other.rel == rel;

  @override
  int get hashCode => Object.hash(url, type, language, rel);

  @override
  String toString() => 'TranscriptRef($type, $url)';
}

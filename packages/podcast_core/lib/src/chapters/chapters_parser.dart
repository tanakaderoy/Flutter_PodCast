import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:xml/xml.dart';

import '../feed/feed_parser.dart' show FeedNamespaces;
import '../feed/itunes_duration.dart';
import '../models/chapter.dart';
import '../net/safe_url.dart';
import '../result.dart';

/// Parsed list of chapters sorted stably by [Chapter.start] ascending.
@immutable
final class ChapterList {
  ChapterList({
    required List<Chapter> chapters,
    String? version,
    String? author,
    String? title,
    String? podcastName,
  }) : this._(
         chapters: _sortByStart(chapters),
         version: version,
         author: author,
         title: title,
         podcastName: podcastName,
       );

  ChapterList._({
    required this.chapters,
    this.version,
    this.author,
    this.title,
    this.podcastName,
  }) : tocChapters = List.unmodifiable([
         for (final c in chapters)
           if (c.toc) c,
       ]);

  /// All chapters (including entries with `toc: false`), sorted by start time.
  final List<Chapter> chapters;

  /// Chapters visible in the table of contents (`toc == true`), sorted by
  /// start time.
  final List<Chapter> tocChapters;

  final String? version;
  final String? author;
  final String? title;
  final String? podcastName;

  /// Returns the active chapter at [position] using binary search, including
  /// chapters with `toc: false` so they can still drive artwork and titles.
  ///
  /// Returns `null` when [chapters] is empty, [position] precedes the first
  /// chapter, or the rightmost chapter with `start <= position` has an
  /// explicit [Chapter.end] with `position >= end`.
  Chapter? chapterAt(Duration position) {
    final idx = _rightmostStartAtOrBefore(chapters, position);
    if (idx < 0) return null;
    final candidate = chapters[idx];
    final end = candidate.end;
    if (end != null && position >= end) return null;
    return candidate;
  }

  /// Returns the first chapter starting strictly after [position].
  Chapter? nextChapter(Duration position, {bool tocOnly = true}) {
    final list = tocOnly ? tocChapters : chapters;
    final idx = _leftmostStartAfter(list, position);
    return idx < 0 ? null : list[idx];
  }

  /// Returns the chapter to jump to when pressing "previous chapter".
  ///
  /// If [position] is inside a chapter and past `current.start + restartThreshold`,
  /// returns `current` to restart it; otherwise returns the chapter preceding
  /// `current` (or `null` if none exists). When [position] falls in a gap after
  /// an explicit [Chapter.end], returns the chapter that ended before [position].
  Chapter? previousChapter(
    Duration position, {
    Duration restartThreshold = const Duration(seconds: 3),
    bool tocOnly = true,
  }) {
    final list = tocOnly ? tocChapters : chapters;
    final idx = _rightmostStartAtOrBefore(list, position);
    if (idx < 0) return null;
    final current = list[idx];
    final end = current.end;
    final inside = end == null || position < end;
    if (inside) {
      if (position - current.start > restartThreshold) return current;
      return idx > 0 ? list[idx - 1] : null;
    }
    return current;
  }

  @override
  bool operator ==(Object other) {
    if (other is! ChapterList ||
        other.version != version ||
        other.author != author ||
        other.title != title ||
        other.podcastName != podcastName ||
        other.chapters.length != chapters.length) {
      return false;
    }
    for (var i = 0; i < chapters.length; i++) {
      if (other.chapters[i] != chapters[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    version,
    author,
    title,
    podcastName,
    Object.hashAll(chapters),
  );

  @override
  String toString() =>
      'ChapterList(${chapters.length} chapters'
      '${title != null ? ', $title' : ''})';
}

/// Parser for Podcasting 2.0 JSON chapters and Podlove Simple Chapters XML.
final class ChaptersParser {
  const ChaptersParser();

  /// Maximum number of chapters retained from an untrusted file.
  static const maxChapters = 2000;

  /// Maximum length of a chapter title or top-level metadata string.
  static const maxTitleLength = 500;

  /// Parses a Podcasting 2.0 JSON chapters document.
  Result<ChapterList> parseJson(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(_stripBomAndLeadingWhitespace(raw));
    } on FormatException catch (e) {
      return Err(ParseFailure('Invalid JSON: ${e.message}'));
    }
    if (decoded is! Map<String, Object?>) {
      return const Err(ParseFailure('Chapters JSON must be an object'));
    }
    final rawChapters = decoded['chapters'];
    if (rawChapters is! List<Object?>) {
      return const Err(ParseFailure('Chapters JSON missing "chapters" list'));
    }
    final chapters = <Chapter>[];
    for (final entry in rawChapters) {
      if (entry is! Map<String, Object?>) continue;
      final start = _secondsToDuration(entry['startTime']);
      if (start == null) continue;
      final parsedEnd = _secondsToDuration(entry['endTime']);
      final end = parsedEnd != null && parsedEnd >= start ? parsedEnd : null;
      final rawTitle = entry['title'];
      final title = rawTitle is String
          ? _cap(rawTitle.trim(), maxTitleLength)
          : '';
      final rawImg = entry['img'];
      final rawUrl = entry['url'];
      final rawToc = entry['toc'];
      chapters.add(
        Chapter(
          start: start,
          end: end,
          title: title,
          url: rawUrl is String ? SafeUrl.parse(rawUrl)?.toString() : null,
          imageUrl: rawImg is String ? SafeUrl.httpsString(rawImg) : null,
          toc: rawToc is bool ? rawToc : true,
        ),
      );
      if (chapters.length >= maxChapters) break;
    }
    return Ok(
      ChapterList(
        chapters: chapters,
        version: _optionalText(decoded['version'], maxTitleLength),
        author: _optionalText(decoded['author'], maxTitleLength),
        title: _optionalText(decoded['title'], maxTitleLength),
        podcastName: _optionalText(decoded['podcastName'], maxTitleLength),
      ),
    );
  }

  /// Parses a Podlove Simple Chapters XML document or fragment.
  ///
  /// Elements are matched strictly by the [FeedNamespaces.podloveChapters]
  /// namespace URI, never by prefix.
  Result<ChapterList> parsePodloveXml(String xml) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(_stripBomAndLeadingWhitespace(xml));
    } on XmlException catch (e) {
      return Err(ParseFailure('Invalid XML: ${e.message}'));
    }
    try {
      final root = doc.rootElement;
      final XmlElement? chaptersElement;
      if (root.localName == 'chapters' &&
          root.namespaceUri == FeedNamespaces.podloveChapters) {
        chaptersElement = root;
      } else {
        chaptersElement = root
            .findAllElements(
              'chapters',
              namespaceUri: FeedNamespaces.podloveChapters,
            )
            .firstOrNull;
      }
      if (chaptersElement == null) {
        return const Err(ParseFailure('Missing Podlove chapters element'));
      }
      final chapters = <Chapter>[];
      for (final el in chaptersElement.findElements(
        'chapter',
        namespaceUri: FeedNamespaces.podloveChapters,
      )) {
        final start = parseItunesDuration(el.getAttribute('start'));
        if (start == null) continue;
        final rawTitle = el.getAttribute('title');
        final title = rawTitle == null
            ? ''
            : _cap(rawTitle.trim(), maxTitleLength);
        chapters.add(
          Chapter(
            start: start,
            title: title,
            url: SafeUrl.parse(el.getAttribute('href'))?.toString(),
            imageUrl: SafeUrl.httpsString(el.getAttribute('image')),
          ),
        );
        if (chapters.length >= maxChapters) break;
      }
      return Ok(
        ChapterList(
          chapters: chapters,
          version: _optionalText(
            chaptersElement.getAttribute('version'),
            maxTitleLength,
          ),
        ),
      );
    } on XmlException catch (e) {
      return Err(ParseFailure('Malformed chapters XML: ${e.message}'));
    }
  }
}

/// 100 years in milliseconds; fits safely inside IEEE-754 integer precision.
const _maxDurationMs = 100 * 365 * 24 * 60 * 60 * 1000;

Duration? _secondsToDuration(Object? raw) {
  if (raw is! num || raw.isNaN || raw.isInfinite || raw < 0) return null;
  final ms = raw * 1000;
  if (ms.isNaN || ms.isInfinite || ms > _maxDurationMs) return null;
  return Duration(milliseconds: ms.round());
}

String _stripBomAndLeadingWhitespace(String raw) {
  var s = raw;
  if (s.startsWith('\uFEFF')) s = s.substring(1);
  return s.trimLeft();
}

String _cap(String s, int max) => s.length <= max ? s : s.substring(0, max);

String? _optionalText(Object? raw, int max) {
  if (raw is! String) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  return _cap(trimmed, max);
}

List<Chapter> _sortByStart(List<Chapter> raw) {
  if (raw.length <= 1) return List.unmodifiable(raw);
  var sorted = true;
  for (var i = 1; i < raw.length; i++) {
    if (raw[i].start < raw[i - 1].start) {
      sorted = false;
      break;
    }
  }
  if (sorted) return List.unmodifiable(raw);
  final indexed = [for (var i = 0; i < raw.length; i++) (i, raw[i])];
  indexed.sort((a, b) {
    final cmp = a.$2.start.compareTo(b.$2.start);
    return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
  });
  return List.unmodifiable([for (final (_, c) in indexed) c]);
}

int _rightmostStartAtOrBefore(List<Chapter> list, Duration position) {
  if (list.isEmpty || position < list.first.start) return -1;
  var low = 0;
  var high = list.length - 1;
  while (low < high) {
    final mid = (low + high + 1) >> 1;
    if (list[mid].start <= position) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  return low;
}

int _leftmostStartAfter(List<Chapter> list, Duration position) {
  var low = 0;
  var high = list.length;
  while (low < high) {
    final mid = (low + high) >> 1;
    if (list[mid].start <= position) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return low < list.length ? low : -1;
}

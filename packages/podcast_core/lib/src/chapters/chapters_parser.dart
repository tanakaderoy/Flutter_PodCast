import 'dart:convert';

import 'package:meta/meta.dart';

import '../duration_limits.dart';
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
  /// If the latest chapter to start has already ended, this is the nearest
  /// earlier chapter that still covers [position], such as the segment around
  /// a short marker: one whose explicit [Chapter.end] is after [position], or a
  /// visible one without an end if only `toc: false` chapters started since.
  /// Returns `null` when there is none, including when [position] precedes the
  /// first chapter.
  ///
  /// With [tocOnly], only [tocChapters] are considered: this is the chapter to
  /// highlight in a list while a silent one is active. Unlike [nextChapter] and
  /// [previousChapter] it defaults to `false`.
  Chapter? chapterAt(Duration position, {bool tocOnly = false}) {
    final list = tocOnly ? tocChapters : chapters;
    final idx = _rightmostStartAtOrBefore(list, position);
    if (idx < 0) return null;
    final latest = list[idx];
    final latestEnd = latest.end;
    if (latestEnd == null || position < latestEnd) return latest;
    var onlySilentSince = !latest.toc;
    for (var i = idx - 1; i >= 0; i--) {
      final chapter = list[i];
      final end = chapter.end;
      final covers = end == null
          ? chapter.toc && onlySilentSince
          : position < end;
      if (covers) return chapter;
      if (chapter.toc) onlySilentSince = false;
    }
    return null;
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
      // Step past chapters sharing this start: seeking to one goes nowhere.
      var i = idx - 1;
      while (i >= 0 && list[i].start == current.start) {
        i--;
      }
      return i >= 0 ? list[i] : null;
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

/// Parser for Podcasting 2.0 JSON chapters.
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
      final end = parsedEnd != null && parsedEnd > start ? parsedEnd : null;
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
}

Duration? _secondsToDuration(Object? raw) {
  // Some generators quote the numbers ("60", "60.5").
  final seconds = switch (raw) {
    num() => raw,
    String() => double.tryParse(raw),
    _ => null,
  };
  if (seconds == null ||
      seconds.isNaN ||
      seconds < 0 ||
      seconds > maxMediaSeconds) {
    return null;
  }
  return Duration(milliseconds: (seconds * 1000).round());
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

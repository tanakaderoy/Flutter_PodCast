import 'dart:typed_data';

import '../feed/html_text.dart';
import '../models/episode.dart';

/// Finds episodes by the words of their title and notes, ignoring case and
/// accents.
///
/// Preparing the searchable text is the slow part for a long show, so it is
/// kept per episode and can be built elsewhere: pass [missing] to [textsOf]
/// (in an isolate if large) and hand the result to [add].
final class EpisodeSearch {
  final _entries = <String, _Entry>{};

  /// How many times an episode's text has been scanned for a query.
  int scans = 0;

  /// The words of [query], normalised. Empty means "everything matches".
  static List<String> termsOf(String query) =>
      _normalize(query).split(' ').where((t) => t.isNotEmpty).toList();

  /// The searchable text of each of [episodes].
  static List<String> textsOf(List<Episode> episodes) => [
    for (final e in episodes) _textFor(e),
  ];

  /// Those of [episodes] with no text yet, or whose words have changed.
  List<Episode> missing(Iterable<Episode> episodes) => [
    for (final e in episodes)
      if (_current(e) == null) e,
  ];

  /// Keeps [texts] (from [textsOf]) for [episodes].
  void add(List<Episode> episodes, List<String> texts) {
    for (var i = 0; i < episodes.length; i++) {
      _entries[episodes[i].id] = _Entry(episodes[i], texts[i]);
    }
  }

  /// Whether every one of [terms] (from [termsOf]) is in [episode]. The answer
  /// is remembered until the terms or the episode's words change.
  bool matches(Episode episode, List<String> terms) {
    if (terms.isEmpty) return true;
    var entry = _current(episode);
    if (entry == null) {
      entry = _Entry(episode, _textFor(episode));
      _entries[episode.id] = entry;
    }
    final query = terms.join(' ');
    if (entry.query != query) {
      scans++;
      entry
        ..query = query
        ..hit = terms.every(entry.text.contains);
    }
    return entry.hit;
  }

  _Entry? _current(Episode e) {
    final entry = _entries[e.id];
    if (entry == null) return null;
    final source = entry.source;
    if (identical(source, e)) return entry;
    if (source.title != e.title ||
        source.description != e.description ||
        source.contentHtml != e.contentHtml) {
      return null;
    }
    // Equal strings read again from the database: compare them only once.
    entry.source = e;
    return entry;
  }

  static String _textFor(Episode e) => _normalize(
    '${e.title}\n${e.description}\n${_stripTags(e.contentHtml ?? '')}',
  );
}

final class _Entry {
  _Entry(this.source, this.text);

  Episode source;
  final String text;
  String? query;
  bool hit = false;
}

/// Lower case, without accents, with straight quotes and single spaces. One
/// pass over the text: a regular expression per rule is several times slower
/// on the notes of a long show.
String _normalize(String s) {
  final lower = s.toLowerCase();
  final out = Uint16List(lower.length);
  var length = 0;
  var space = false;
  for (var i = 0; i < lower.length; i++) {
    var c = lower.codeUnitAt(i);
    if (c == 0x20 || (c >= 0x09 && c <= 0x0d)) {
      space = length > 0;
      continue;
    }
    if (c >= 0x80) {
      if (c == 0xa0 || (c >= 0x2000 && c <= 0x200a) || c == 0x202f) {
        space = length > 0;
        continue;
      }
      // Combining accents, as in decomposed "e" + U+0301.
      if (c >= 0x300 && c <= 0x36f) continue;
      c = _folded[c] ?? c;
    }
    if (space) {
      out[length++] = 0x20;
      space = false;
    }
    out[length++] = c;
  }
  return String.fromCharCodes(out, 0, length);
}

/// Curly quotes and accented Latin letters, by the plain character each is
/// typed as.
final _folded = <int, int>{
  for (final entry in const {
    "'": '\u2018\u2019',
    '"': '\u201c\u201d',
    'a': 'àáâãäåāăą',
    'c': 'çćĉċč',
    'd': 'ďđ',
    'e': 'èéêëēĕėęě',
    'g': 'ĝğġģ',
    'h': 'ĥħ',
    'i': 'ìíîïĩīĭįı',
    'j': 'ĵ',
    'k': 'ķ',
    'l': 'ĺļľŀł',
    'n': 'ñńņň',
    'o': 'òóôõöøōŏő',
    'r': 'ŕŗř',
    's': 'śŝşš',
    't': 'ţťŧ',
    'u': 'ùúûüũūŭůűų',
    'w': 'ŵ',
    'y': 'ýÿŷ',
    'z': 'źżž',
  }.entries)
    for (final accented in entry.value.codeUnits)
      accented: entry.key.codeUnitAt(0),
};

final _tagStart = RegExp('[a-zA-Z/!?]');
final _tagName = RegExp('[a-zA-Z0-9]+');
final _breakingTag = RegExp(
  r'^(p|div|br|li|ul|ol|h[1-6]|blockquote|pre|section|article|table|tr|td|th)$',
);
final _scriptEnd = RegExp('</script', caseSensitive: false);
final _styleEnd = RegExp('</style', caseSensitive: false);
final _entity = RegExp(r'&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[a-zA-Z]{2,31});');

/// The text of [html], much cheaper than [htmlToPlainText] (no DOM) because a
/// show can have thousands of long notes. One pass, so hostile markup cannot
/// make it quadratic.
String _stripTags(String html) {
  final out = StringBuffer();
  var i = 0;
  while (i < html.length) {
    final open = html.indexOf('<', i);
    if (open < 0) break;
    out.write(html.substring(i, open));
    i = open;
    // "a < b" is text, not a tag.
    if (open + 1 >= html.length || !html.startsWith(_tagStart, open + 1)) {
      out.write('<');
      i = open + 1;
      continue;
    }
    if (html.startsWith('<!--', open)) {
      final end = html.indexOf('-->', open + 4);
      i = end < 0 ? html.length : end + 3;
      continue;
    }
    final close = html.indexOf('>', open + 1);
    if (close < 0) break;
    final closing = html.startsWith('/', open + 1);
    final name = _tagName
        .matchAsPrefix(html, open + (closing ? 2 : 1))
        ?.group(0)
        ?.toLowerCase();
    if (name != null && _breakingTag.hasMatch(name)) out.write(' ');
    i = close + 1;
    if (!closing && (name == 'script' || name == 'style')) {
      final end = html.indexOf(name == 'script' ? _scriptEnd : _styleEnd, i);
      i = end < 0 ? html.length : end;
    }
  }
  if (i < html.length) out.write(html.substring(i));

  final decoded = <String, String>{};
  return out.toString().replaceAllMapped(_entity, (m) {
    final entity = m.group(0)!;
    return decoded[entity] ??= switch (htmlToPlainText(entity)) {
      '' => ' ', // &nbsp; and other spaces
      final text => text,
    };
  });
}

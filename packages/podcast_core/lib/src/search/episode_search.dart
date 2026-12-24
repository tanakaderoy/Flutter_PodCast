import '../feed/html_text.dart';
import '../models/episode.dart';

/// Finds episodes by the words of their title and notes, ignoring case.
///
/// Keeps each episode's searchable text, so typing does not strip the notes
/// HTML of a long show again on every keystroke.
final class EpisodeSearch {
  final _cache = <String, ({Episode source, String text})>{};

  /// The words of [query], normalised. Empty means "everything matches".
  static List<String> termsOf(String query) =>
      _normalize(query).split(' ').where((t) => t.isNotEmpty).toList();

  /// Whether every one of [terms] (from [termsOf]) is in [episode].
  bool matches(Episode episode, List<String> terms) {
    if (terms.isEmpty) return true;
    final text = _textOf(episode);
    return terms.every(text.contains);
  }

  String _textOf(Episode e) {
    final cached = _cache[e.id];
    if (cached != null &&
        cached.source.title == e.title &&
        cached.source.description == e.description &&
        cached.source.contentHtml == e.contentHtml) {
      return cached.text;
    }
    final text = _normalize(
      '${e.title}\n${e.description}\n${_stripTags(e.contentHtml ?? '')}',
    );
    _cache[e.id] = (source: e, text: text);
    return text;
  }
}

final _whitespace = RegExp(r'\s+');
final _singleQuotes = RegExp('[\u2018\u2019]');
final _doubleQuotes = RegExp('[\u201c\u201d]');

String _normalize(String s) => s
    .toLowerCase()
    .replaceAll(_singleQuotes, "'")
    .replaceAll(_doubleQuotes, '"')
    .replaceAll(_whitespace, ' ')
    .trim();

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

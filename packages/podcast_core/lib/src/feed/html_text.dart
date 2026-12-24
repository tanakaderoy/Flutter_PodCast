import 'package:html/dom.dart';
import 'package:html/parser.dart' show parseFragment;

import 'links.dart';

const _blockTags = {
  'p',
  'div',
  'li',
  'ul',
  'ol',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'blockquote',
  'pre',
  'section',
  'article',
  'table',
  'tr',
};

/// Plain text plus the links it contains.
final class RichNotes {
  const RichNotes(this.text, [this.links = const []]);

  /// Plain text whose bare URLs are detected.
  factory RichNotes.plain(String text) => RichNotes(text, findLinks(text));

  /// Converts [html] like [htmlToPlainText], keeping `<a href>` targets
  /// (http/https only) as link ranges over their text.
  factory RichNotes.fromHtml(String? html) {
    if (html == null || html.trim().isEmpty) return const RichNotes('');
    final buffer = StringBuffer();
    final hrefs = <String?>[];
    _write(parseFragment(html), buffer, hrefs);
    final marked = _normalize(buffer.toString());

    final text = StringBuffer();
    final anchors = <LinkMatch>[];
    var next = 0;
    int? open;
    for (final unit in marked.codeUnits) {
      if (unit == _anchorStart) {
        open = text.length;
      } else if (unit == _anchorEnd) {
        final href = next < hrefs.length ? hrefs[next] : null;
        next++;
        final start = open;
        open = null;
        final uri = normalizeLink(href);
        if (start != null && uri != null) {
          anchors.add(LinkMatch(start: start, end: text.length, uri: uri));
        }
      } else {
        text.writeCharCode(unit);
      }
    }
    final plain = text.toString();
    final links = <LinkMatch>[];
    for (final a in anchors) {
      var s = a.start;
      var e = a.end;
      while (s < e && plain[s].trim().isEmpty) {
        s++;
      }
      while (e > s && plain[e - 1].trim().isEmpty) {
        e--;
      }
      if (s < e) links.add(LinkMatch(start: s, end: e, uri: a.uri));
    }
    for (final b in findLinks(plain)) {
      if (!links.any((a) => b.start < a.end && a.start < b.end)) links.add(b);
    }
    links.sort((a, b) => a.start.compareTo(b.start));
    return RichNotes(plain, links);
  }

  /// The plain text (same as [htmlToPlainText]).
  final String text;

  /// Non-overlapping safe links in text order: HTML anchors first-class, plus
  /// bare URLs that are not inside an anchor.
  final List<LinkMatch> links;
}

const _anchorStart = 0x02;
const _anchorEnd = 0x03;
final _markers = RegExp('[\u0002\u0003]');

/// Converts an HTML fragment to plain text: entities decoded, whitespace
/// collapsed, block elements separated by blank lines, `<br>` kept as newline.
String htmlToPlainText(String? html) => RichNotes.fromHtml(html).text;

void _write(Node node, StringBuffer out, List<String?> hrefs) {
  for (final child in node.nodes) {
    if (child is Text) {
      out.write(child.text.replaceAll(_markers, ''));
    } else if (child is Element) {
      final tag = child.localName;
      if (tag == 'br') {
        out.write('\u0000');
      } else if (tag == 'script' || tag == 'style') {
        continue;
      } else if (_blockTags.contains(tag)) {
        out.write('\u0001');
        _write(child, out, hrefs);
        out.write('\u0001');
      } else if (tag == 'a' && child.text.trim().isNotEmpty) {
        hrefs.add(child.attributes['href']);
        out.writeCharCode(_anchorStart);
        _write(child, out, hrefs);
        out.writeCharCode(_anchorEnd);
      } else {
        _write(child, out, hrefs);
      }
    }
  }
}

String _normalize(String raw) {
  // Collapse whitespace (incl. source newlines) to single spaces.
  // Anchor markers are transparent to whitespace: a run keeps its end markers
  // first, then one space, then its start markers, so link ranges never
  // include the surrounding whitespace.
  final collapsed = raw.replaceAllMapped(
    RegExp('[ \\t\\r\\n\\f\u00a0\u0002\u0003]+'),
    (m) {
      final run = m.group(0)!;
      final ends = '\u0003' * '\u0003'.allMatches(run).length;
      final starts = '\u0002' * '\u0002'.allMatches(run).length;
      final hasSpace = run.length > ends.length + starts.length;
      return '$ends${hasSpace ? ' ' : ''}$starts';
    },
  );
  final paragraphs = collapsed
      .split(RegExp('\u0001+'))
      .map(
        (p) => p.split('\u0000').map((line) => line.trim()).join('\n').trim(),
      )
      .where((p) => p.isNotEmpty);
  return paragraphs.join('\n\n');
}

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
    final anchorOf = <({Object id, String? href})>[];
    _write(parseFragment(html), buffer, anchorOf, null);
    final marked = _normalize(buffer.toString());

    final text = StringBuffer();
    final anchors = <({Object id, LinkMatch link})>[];
    var next = 0;
    int? open;
    for (final unit in marked.codeUnits) {
      if (unit == _anchorStart) {
        open = text.length;
      } else if (unit == _anchorEnd) {
        final a = next < anchorOf.length ? anchorOf[next] : null;
        next++;
        final start = open;
        open = null;
        final uri = normalizeLink(a?.href);
        if (a != null && start != null && uri != null) {
          anchors.add((
            id: a.id,
            link: LinkMatch(start: start, end: text.length, uri: uri),
          ));
        }
      } else {
        text.writeCharCode(unit);
      }
    }
    final plain = text.toString();
    // Each text node of an anchor is its own range; trim whitespace off them
    // and join the ranges of one anchor that sit on the same line.
    final links = <LinkMatch>[];
    Object? lastId;
    for (final entry in anchors) {
      final a = entry.link;
      var s = a.start;
      var e = a.end;
      while (s < e && plain[s].trim().isEmpty) {
        s++;
      }
      while (e > s && plain[e - 1].trim().isEmpty) {
        e--;
      }
      if (s >= e) continue;
      if (lastId == entry.id &&
          links.isNotEmpty &&
          !plain.substring(links.last.end, s).contains('\n')) {
        final prev = links.removeLast();
        links.add(LinkMatch(start: prev.start, end: e, uri: prev.uri));
      } else {
        links.add(LinkMatch(start: s, end: e, uri: a.uri));
      }
      lastId = entry.id;
    }
    return RichNotes(plain, mergeLinks(links, findLinks(plain)));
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

void _write(
  Node node,
  StringBuffer out,
  List<({Object id, String? href})> anchors,
  ({Object id, String? href})? anchor,
) {
  for (final child in node.nodes) {
    if (child is Text) {
      final text = child.text.replaceAll(_markers, '');
      // Markers wrap each text node, never an element, so they can't end up
      // alone in a paragraph produced by a block element inside an anchor.
      if (anchor != null && text.trim().isNotEmpty) {
        anchors.add(anchor);
        out
          ..writeCharCode(_anchorStart)
          ..write(text)
          ..writeCharCode(_anchorEnd);
      } else {
        out.write(text);
      }
    } else if (child is Element) {
      final tag = child.localName;
      if (tag == 'br') {
        out.write('\u0000');
      } else if (tag == 'script' || tag == 'style') {
        continue;
      } else if (_blockTags.contains(tag)) {
        out.write('\u0001');
        _write(child, out, anchors, anchor);
        out.write('\u0001');
      } else if (tag == 'a') {
        _write(child, out, anchors, (
          id: child,
          href: child.attributes['href'],
        ));
      } else {
        _write(child, out, anchors, anchor);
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

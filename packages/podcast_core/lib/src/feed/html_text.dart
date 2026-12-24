import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse, parseFragment;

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
    final anchorOf = <_Anchor>[];
    _write(parseFragment(html), buffer, anchors: anchorOf);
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

typedef _Anchor = ({Object id, String? href});

/// Converts an HTML fragment to plain text: entities decoded, whitespace
/// collapsed, block elements separated by blank lines, `<br>` kept as newline.
String htmlToPlainText(String? html) {
  if (html == null || html.trim().isEmpty) return '';
  final buffer = StringBuffer();
  _write(parseFragment(html), buffer);
  return _normalize(buffer.toString());
}

/// Like [htmlToPlainText], for a whole transcript document: only the body is
/// kept, and `<cite>` speaker names and `<time>` stamps are set apart.
String transcriptHtmlToPlainText(String html) {
  final body = parse(html).body;
  if (body == null) return '';
  final buffer = StringBuffer();
  _write(body, buffer, transcript: true);
  return _normalize(buffer.toString());
}

final _leadingPunctuation = RegExp(r'^[:;,.!?)\]]');

/// Writes the text of [root] to [out]. With [anchors], text inside an `<a>` is
/// wrapped in markers and its anchor is added to the list, once per text node.
void _write(
  Node root,
  StringBuffer out, {
  List<_Anchor>? anchors,
  bool transcript = false,
}) {
  // An explicit stack of nodes and pending markers: recursion overflows on
  // deeply nested markup.
  final pending = <Object>[...root.nodes.reversed];
  _Anchor? anchor;
  // Set after a `<cite>` or `<time>`, until it's known what follows.
  var separate = false;
  const separator = #separator;
  while (pending.isNotEmpty) {
    final next = pending.removeLast();
    if (next is _LeaveAnchor) {
      anchor = next.outer;
      continue;
    }
    if (next == separator) {
      separate = true;
      continue;
    }
    if (separate) {
      separate = false;
      final punctuation =
          next is Text && _leadingPunctuation.hasMatch(next.text);
      if (!punctuation) out.write(' ');
    }
    if (next is String) {
      out.write(next);
    } else if (next is Text) {
      final text = next.text.replaceAll(_markers, '');
      // Markers wrap each text node, never an element, so they can't end up
      // alone in a paragraph produced by a block element inside an anchor.
      if (anchors != null && anchor != null && text.trim().isNotEmpty) {
        anchors.add(anchor);
        out
          ..writeCharCode(_anchorStart)
          ..write(text)
          ..writeCharCode(_anchorEnd);
      } else {
        out.write(text);
      }
    } else if (next is Element) {
      final tag = next.localName;
      if (tag == 'br') {
        out.write('\u0000');
      } else if (tag == 'script' ||
          tag == 'style' ||
          (transcript && tag == 'title')) {
        continue;
      } else {
        if (transcript && (tag == 'cite' || tag == 'time')) {
          out.write(' ');
          pending.add(separator);
        }
        if (_blockTags.contains(tag)) {
          out.write('\u0001');
          pending.add('\u0001');
        }
        if (tag == 'a') {
          pending.add(_LeaveAnchor(anchor));
          anchor = (id: next, href: next.attributes['href']);
        }
        pending.addAll(next.nodes.reversed);
      }
    }
  }
}

/// Marks the end of an `<a>` on the stack in [_write].
final class _LeaveAnchor {
  const _LeaveAnchor(this.outer);

  final _Anchor? outer;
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

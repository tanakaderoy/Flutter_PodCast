import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse, parseFragment;
import 'package:meta/meta.dart';

import 'links.dart';

const _blockTags = {
  'p',
  'div',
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

/// Inline/block text styling extracted from show notes HTML.
enum NoteFormatKind { bold, italic, h1, h2, h3 }

/// A formatted text range in [RichNotes.text].
@immutable
final class FormatSpan {
  const FormatSpan({
    required this.start,
    required this.end,
    required this.kind,
  });

  final int start;
  final int end;
  final NoteFormatKind kind;

  @override
  bool operator ==(Object other) =>
      other is FormatSpan &&
      other.start == start &&
      other.end == end &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(start, end, kind);

  @override
  String toString() => 'FormatSpan($start, $end, $kind)';
}

/// Plain text plus links and basic formatting ranges extracted from HTML.
final class RichNotes {
  const RichNotes(this.text, [this.links = const [], this.formats = const []]);

  /// Plain text whose bare URLs are detected.
  factory RichNotes.plain(String text) => RichNotes(text, findLinks(text));

  /// Converts [html] into normalized text, keeping `<a href>` targets
  /// (http/https only) as link ranges and basic formatting (bold, italic,
  /// headings, lists) over their text. Remote images are ignored.
  factory RichNotes.fromHtml(String? html) {
    if (html == null || html.trim().isEmpty) return const RichNotes('');
    final buffer = StringBuffer();
    final anchorOf = <_Anchor>[];
    final formatOf = <NoteFormatKind>[];
    _write(parseFragment(html), buffer, anchors: anchorOf, formats: formatOf);
    return _extractNotes(
      buffer.toString(),
      anchorOf: anchorOf,
      formatOf: formatOf,
      detectLinks: true,
    );
  }

  /// The normalized text (same as [htmlToPlainText], with bullets/numbers for
  /// list items).
  final String text;

  /// Non-overlapping safe links in text order: HTML anchors first-class, plus
  /// bare URLs that are not inside an anchor.
  final List<LinkMatch> links;

  /// Formatting spans (`bold`, `italic`, headings) in [text].
  final List<FormatSpan> formats;
}

const _lineBreak = 0x00;
const _blockBreak = 0x01;
const _anchorStart = 0x02;
const _anchorEnd = 0x03;
const _formatStart = 0x04;
const _formatEnd = 0x05;
const _listBreak = 0x06;
const _indentUnit = 0x07;
final _markers = RegExp('[\u0000-\u0007]');

typedef _Anchor = ({Object id, String? href});

/// Converts an HTML fragment to plain text: entities decoded, whitespace
/// collapsed, block elements separated by blank lines, `<br>` kept as newline.
String htmlToPlainText(String? html) {
  if (html == null || html.trim().isEmpty) return '';
  final buffer = StringBuffer();
  _write(parseFragment(html), buffer);
  return _extractNotes(buffer.toString()).text;
}

/// Like [htmlToPlainText], for a whole transcript document: only the body is
/// kept, and `<cite>` speaker names and `<time>` stamps are set apart.
String transcriptHtmlToPlainText(String html) {
  final body = parse(html).body;
  if (body == null) return '';
  final buffer = StringBuffer();
  _write(body, buffer, transcript: true);
  return _extractNotes(buffer.toString()).text;
}

final _leadingPunctuation = RegExp(r'^[:;,.!?)\]]');

NoteFormatKind? _formatForTag(String? tag) => switch (tag) {
  'b' || 'strong' => NoteFormatKind.bold,
  'i' || 'em' => NoteFormatKind.italic,
  'h1' => NoteFormatKind.h1,
  'h2' => NoteFormatKind.h2,
  'h3' || 'h4' || 'h5' || 'h6' => NoteFormatKind.h3,
  _ => null,
};

final class _ListContext {
  _ListContext({required this.ordered});
  final bool ordered;
  int index = 0;
}

/// Writes the text of [root] to [out]. With [anchors], text inside an `<a>` is
/// wrapped in markers and its anchor is added to the list, once per text node.
/// With [formats], inline/heading elements emit format markers.
void _write(
  Node root,
  StringBuffer out, {
  List<_Anchor>? anchors,
  List<NoteFormatKind>? formats,
  bool transcript = false,
}) {
  // An explicit stack of nodes and pending markers: recursion overflows on
  // deeply nested markup.
  final pending = <Object>[...root.nodes.reversed];
  final lists = <_ListContext>[];
  _Anchor? anchor;
  // Set after a `<cite>` or `<time>`, until it's known what follows.
  var separate = false;
  const separator = #separator;
  const leaveList = #leaveList;
  const leaveFormat = #leaveFormat;
  while (pending.isNotEmpty) {
    final next = pending.removeLast();
    if (next is _LeaveAnchor) {
      anchor = next.outer;
      continue;
    }
    if (next == leaveList) {
      if (lists.isNotEmpty) lists.removeLast();
      continue;
    }
    if (next == leaveFormat) {
      out.writeCharCode(_formatEnd);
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
        out.writeCharCode(_lineBreak);
      } else if (tag == 'script' ||
          tag == 'style' ||
          tag == 'img' ||
          (transcript && tag == 'title')) {
        continue;
      } else {
        if (transcript && (tag == 'cite' || tag == 'time')) {
          out.write(' ');
          pending.add(separator);
        }
        final isNestedList = (tag == 'ul' || tag == 'ol') && lists.isNotEmpty;
        if (isNestedList) {
          out.writeCharCode(_listBreak);
          pending.add('\u0006');
        } else if (_blockTags.contains(tag)) {
          out.writeCharCode(_blockBreak);
          pending.add('\u0001');
        }
        if (tag == 'ul' || tag == 'ol') {
          lists.add(_ListContext(ordered: tag == 'ol'));
          pending.add(leaveList);
        } else if (tag == 'li') {
          out.writeCharCode(_listBreak);
          pending.add('\u0006');
          if (formats != null) {
            final depth = lists.isEmpty ? 0 : lists.length - 1;
            for (var d = 0; d < depth; d++) {
              out.writeCharCode(_indentUnit);
            }
            final bullet = lists.isNotEmpty && lists.last.ordered
                ? '${++lists.last.index}. '
                : '• ';
            out.write(bullet);
          }
        }
        if (formats != null) {
          final kind = _formatForTag(tag);
          if (kind != null) {
            formats.add(kind);
            out.writeCharCode(_formatStart);
            pending.add(leaveFormat);
          }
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

bool _isWhitespaceUnit(int u) =>
    u == 0x20 || u == 0x09 || u == 0x0d || u == 0x0a || u == 0x0c || u == 0xa0;

RichNotes _extractNotes(
  String raw, {
  List<_Anchor> anchorOf = const [],
  List<NoteFormatKind> formatOf = const [],
  bool detectLinks = false,
}) {
  final text = StringBuffer();
  final rawAnchors = <({Object id, LinkMatch link})>[];
  final rawFormats = <FormatSpan>[];
  final openAnchors = <int?>[];
  final openFormats = <({NoteFormatKind kind, int start})>[];
  var nextAnchor = 0;
  var nextFormat = 0;

  var hasContent = false;
  var hasBlockBreak = false;
  var lineBreaks = 0;
  var hasListBreak = false;
  var indentCount = 0;
  var hasSpace = false;

  for (var i = 0; i < raw.length; i++) {
    final unit = raw.codeUnitAt(i);
    if (unit == _anchorStart) {
      openAnchors.add(text.length);
    } else if (unit == _anchorEnd) {
      final a = nextAnchor < anchorOf.length ? anchorOf[nextAnchor] : null;
      nextAnchor++;
      final start = openAnchors.isNotEmpty ? openAnchors.removeLast() : null;
      final uri = normalizeLink(a?.href);
      if (a != null && start != null && uri != null) {
        rawAnchors.add((
          id: a.id,
          link: LinkMatch(start: start, end: text.length, uri: uri),
        ));
      }
    } else if (unit == _formatStart) {
      final kind = nextFormat < formatOf.length ? formatOf[nextFormat] : null;
      nextFormat++;
      if (kind != null) {
        openFormats.add((kind: kind, start: text.length));
      }
    } else if (unit == _formatEnd) {
      if (openFormats.isNotEmpty) {
        final open = openFormats.removeLast();
        if (text.length > open.start) {
          rawFormats.add(
            FormatSpan(start: open.start, end: text.length, kind: open.kind),
          );
        }
      }
    } else if (unit == _blockBreak) {
      hasBlockBreak = true;
      indentCount = 0;
    } else if (unit == _lineBreak) {
      lineBreaks++;
      indentCount = 0;
    } else if (unit == _listBreak) {
      hasListBreak = true;
      indentCount = 0;
    } else if (unit == _indentUnit) {
      indentCount++;
    } else if (_isWhitespaceUnit(unit)) {
      hasSpace = true;
    } else {
      if (hasContent) {
        if (hasBlockBreak) {
          text.write('\n\n');
        } else if (lineBreaks > 0) {
          text.write('\n' * lineBreaks);
        } else if (hasListBreak) {
          text.write('\n');
        } else if (hasSpace) {
          text.write(' ');
        }
      }
      if ((hasListBreak || hasBlockBreak || !hasContent) && indentCount > 0) {
        text.write('  ' * indentCount);
      }
      hasContent = true;
      hasBlockBreak = false;
      lineBreaks = 0;
      hasListBreak = false;
      indentCount = 0;
      hasSpace = false;
      text.writeCharCode(unit);
    }
  }

  final plain = text.toString();
  final links = <LinkMatch>[];
  Object? lastId;
  for (final entry in rawAnchors) {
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

  final formats = <FormatSpan>[];
  for (final f in rawFormats) {
    var s = f.start;
    var e = f.end;
    while (s < e && plain[s].trim().isEmpty) {
      s++;
    }
    while (e > s && plain[e - 1].trim().isEmpty) {
      e--;
    }
    if (s >= e) continue;
    formats.add(FormatSpan(start: s, end: e, kind: f.kind));
  }

  final mergedLinks = detectLinks
      ? mergeLinks(links, findLinks(plain))
      : const <LinkMatch>[];
  return RichNotes(plain, mergedLinks, formats);
}

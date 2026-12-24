import 'package:html/dom.dart';
import 'package:html/parser.dart' show parseFragment;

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

/// Converts an HTML fragment to plain text: entities decoded, whitespace
/// collapsed, block elements separated by blank lines, `<br>` kept as newline.
String htmlToPlainText(String? html) {
  if (html == null || html.trim().isEmpty) return '';
  final fragment = parseFragment(html);
  final buffer = StringBuffer();
  _write(fragment, buffer);
  return _normalize(buffer.toString());
}

void _write(Node root, StringBuffer out) {
  // An explicit stack of nodes and pending markers: recursion overflows on
  // deeply nested markup.
  final pending = <Object>[...root.nodes.reversed];
  while (pending.isNotEmpty) {
    final next = pending.removeLast();
    if (next is String) {
      out.write(next);
    } else if (next is Text) {
      out.write(next.text);
    } else if (next is Element) {
      final tag = next.localName;
      if (tag == 'br') {
        out.write('\u0000');
      } else if (tag == 'script' || tag == 'style') {
        continue;
      } else {
        if (_blockTags.contains(tag)) {
          out.write('\u0001');
          pending.add('\u0001');
        }
        pending.addAll(next.nodes.reversed);
      }
    }
  }
}

String _normalize(String raw) {
  // Collapse whitespace (incl. source newlines) to single spaces.
  final collapsed = raw.replaceAll(RegExp(r'[ \t\r\n\f ]+'), ' ');
  final paragraphs = collapsed
      .split(RegExp('\u0001+'))
      .map(
        (p) => p.split('\u0000').map((line) => line.trim()).join('\n').trim(),
      )
      .where((p) => p.isNotEmpty);
  return paragraphs.join('\n\n');
}

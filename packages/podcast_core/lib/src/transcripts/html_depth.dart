/// Cheap pre-parse guard against hostile markup: `package:html` slows down
/// badly on deeply nested documents.
library;

final _tagStart = RegExp(r'<(/?)([a-zA-Z][^\s/>]*)');
final _doctype = RegExp('<!doctype', caseSensitive: false);
final _heading = RegExp(r'^h[1-6]$');

const _voidTags = {
  'area', 'base', 'basefont', 'bgsound', 'br', 'col', 'embed', 'frame', 'hr', //
  'image', 'img', 'input', 'keygen', 'link', 'meta', 'param', 'source', 'track',
  'wbr',
};
const _rawTextTags = {
  'iframe', 'noembed', 'noframes', 'plaintext', 'script', 'style', //
  'textarea', 'title', 'xmp',
};
const _formattingTags = {
  'a', 'b', 'big', 'code', 'em', 'font', 'i', 'nobr', 's', 'small', //
  'strike', 'strong', 'tt', 'u',
};
const _blockTags = {
  'address',
  'applet',
  'article',
  'aside',
  'blockquote',
  'button',
  'caption',
  'center',
  'colgroup',
  'dd',
  'details',
  'dialog',
  'dir',
  'div',
  'dl',
  'dt',
  'fieldset',
  'figcaption',
  'figure',
  'footer',
  'form',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'header',
  'li',
  'main',
  'marquee',
  'menu',
  'nav',
  'object',
  'ol',
  'p',
  'pre',
  'section',
  'summary',
  'table',
  'tbody',
  'td',
  'template',
  'tfoot',
  'th',
  'thead',
  'tr',
  'ul',
};
const _closesParagraph = {
  'address', 'article', 'aside', 'blockquote', 'center', 'dd', 'details', //
  'dialog', 'dir', 'div', 'dl', 'dt', 'fieldset', 'figcaption', 'figure',
  'footer', 'form', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'header', 'hr', 'li',
  'main', 'menu', 'nav', 'ol', 'p', 'pre', 'section', 'summary', 'table', 'ul',
};
const _tableSections = {'tbody', 'thead', 'tfoot'};
const _cellBoundaries = {'table', 'td', 'th', 'caption', 'template'};

/// Longest tag name and doctype let through. `package:html` takes quadratic
/// time to read either; real ones are far shorter.
const _maxTagName = 100;
const _maxDoctype = 2000;

/// Whether parsing [html] would nest elements more than [maxDepth] deep, or
/// meet a tag name or doctype too long to read quickly.
///
/// A linear approximation of the HTML tree builder that knows about void
/// elements and implied end tags, so ordinary unclosed `<p>`, `<li>` or table
/// rows do not count as nesting.
bool exceedsHtmlDepth(String html, {int maxDepth = 500}) {
  final open = _OpenElements();
  var i = html.indexOf('<');
  while (i != -1) {
    var next = i + 1;
    final match = _tagStart.matchAsPrefix(html, i);
    if (html.startsWith('<!--', i)) {
      next = _after(html, '-->', i + 2);
    } else if (html.startsWith('<!', i) || html.startsWith('<?', i)) {
      next = _after(html, '>', i + 2);
      if (next - i > _maxDoctype && _doctype.matchAsPrefix(html, i) != null) {
        return true;
      }
    } else if (match != null) {
      if (match[2]!.length > _maxTagName) return true;
      next = _tagEnd(html, match.end);
      final name = match[2]!.toLowerCase();
      if (match[1] == '/') {
        open.end(name);
      } else if (_rawTextTags.contains(name)) {
        next = _rawTextEnd(html, name, next);
      } else {
        open.start(
          name,
          html.substring(i, next),
          selfClosing: html.startsWith('/>', next - 2),
        );
        if (open.length > maxDepth) return true;
      }
    }
    i = html.indexOf('<', next);
  }
  return false;
}

int _after(String html, String end, int from) {
  final found = html.indexOf(end, from);
  return found == -1 ? html.length : found + end.length;
}

/// The offset after the `>` closing a tag, skipping quoted attribute values.
int _tagEnd(String html, int from) {
  var afterEquals = false;
  for (var i = from; i < html.length; i++) {
    final char = html[i];
    if (char == '>') return i + 1;
    if (afterEquals && (char == '"' || char == "'")) {
      i = html.indexOf(char, i + 1);
      if (i == -1) break;
      afterEquals = false;
    } else if (char.trim().isNotEmpty) {
      afterEquals = char == '=';
    }
  }
  return html.length;
}

int _rawTextEnd(String html, String name, int from) {
  if (name == 'plaintext') return html.length;
  final close = RegExp('</${RegExp.escape(name)}', caseSensitive: false);
  final matches = close.allMatches(html, from).iterator;
  return matches.moveNext() ? matches.current.start : html.length;
}

class _OpenElements {
  final _stack = <({String name, String tag})>[];
  var _foreign = 0;

  int get length => _stack.length;

  void start(String name, String tag, {required bool selfClosing}) {
    if (name == 'html' || name == 'head' || name == 'body') return;
    if (_closesParagraph.contains(name)) {
      _close((n) => n == 'p', (n) => _cellBoundaries.contains(n));
    }
    switch (name) {
      case 'li':
        _close((n) => n == 'li', _endsListSearch);
      case 'dd' || 'dt':
        _close((n) => n == 'dd' || n == 'dt', _endsListSearch);
      case 'tr':
        _close((n) => n == 'tr', (n) => n == 'table' || n == 'template');
      case 'td' || 'th':
        _close(
          (n) => n == 'td' || n == 'th',
          (n) => n == 'tr' || n == 'table' || n == 'template',
        );
      case 'tbody' || 'thead' || 'tfoot':
        _close(_tableSections.contains, (n) => n == 'table');
      case 'a' || 'nobr':
        _close((n) => n == name, _cellBoundaries.contains);
      case 'button':
        _close((n) => n == name, (n) => false);
      case 'option' || 'optgroup' || 'rp' || 'rt':
        _close((n) => n == name, (n) => true);
      default:
        if (_heading.hasMatch(name)) _close(_heading.hasMatch, (n) => true);
    }
    if (_voidTags.contains(name) || (selfClosing && _foreign > 0)) return;
    if (name == 'svg' || name == 'math') {
      if (selfClosing) return;
      _foreign++;
    }
    _stack.add((name: name, tag: tag));
  }

  void end(String name) {
    if (_voidTags.contains(name)) return;
    if (_formattingTags.contains(name)) {
      // The adoption agency removes it even across open blocks.
      final index = _stack.lastIndexWhere((e) => e.name == name);
      if (index != -1) _stack.removeAt(index);
    } else if (_heading.hasMatch(name)) {
      _close(_heading.hasMatch, _cellBoundaries.contains);
    } else if (_blockTags.contains(name)) {
      final inTable =
          _cellBoundaries.contains(name) ||
          _tableSections.contains(name) ||
          name == 'tr';
      _close(
        (n) => n == name,
        inTable ? (n) => n == 'template' : _cellBoundaries.contains,
      );
    } else {
      _close((n) => n == name, _blockTags.contains);
    }
  }

  static bool _endsListSearch(String name) =>
      _blockTags.contains(name) &&
      name != 'address' &&
      name != 'div' &&
      name != 'p';

  /// Closes the nearest element matching [matches], unless [stops] is hit
  /// first. Formatting elements above it are reopened by the tree builder, at
  /// most three identical ones.
  void _close(bool Function(String) matches, bool Function(String) stops) {
    var index = _stack.length - 1;
    while (index >= 0 && !matches(_stack[index].name)) {
      if (stops(_stack[index].name)) return;
      index--;
    }
    if (index < 0) return;
    if (index == _stack.length - 1) {
      _forget(_stack.removeLast().name);
      return;
    }
    final above = _stack.sublist(index + 1);
    _forget(_stack[index].name);
    _stack.length = index;
    final copies = <String, int>{};
    for (final element in _stack) {
      copies.update(element.tag, (n) => n + 1, ifAbsent: () => 1);
    }
    for (final element in above) {
      if (_formattingTags.contains(element.name) &&
          copies.update(element.tag, (n) => n + 1, ifAbsent: () => 1) <= 3) {
        _stack.add(element);
      } else {
        _forget(element.name);
      }
    }
  }

  void _forget(String name) {
    if (name == 'svg' || name == 'math') _foreign--;
  }
}

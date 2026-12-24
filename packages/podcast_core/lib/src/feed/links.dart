import '../net/safe_url.dart';

/// A web link found in free text (show notes) or taken from an HTML anchor.
final class LinkMatch {
  const LinkMatch({required this.start, required this.end, required this.uri});

  /// Inclusive start offset in the text.
  final int start;

  /// Exclusive end offset in the text.
  final int end;

  /// The normalized, safe (http/https) target.
  final Uri uri;

  @override
  bool operator ==(Object other) =>
      other is LinkMatch &&
      other.start == start &&
      other.end == end &&
      other.uri == uri;

  @override
  int get hashCode => Object.hash(start, end, uri);

  @override
  String toString() => 'LinkMatch($start, $end, $uri)';
}

// Bare URLs start at a word boundary: "https://", "http://" or "www.".
final _bareUrl = RegExp(
  r'(?<![\w./@:-])(?:https?://|www\.)[^\s<>"]+',
  caseSensitive: false,
);

const _trailing = '.,;:!?\'"*_~>';
const _pairs = {')': '(', ']': '[', '}': '{'};

String _trimTrailing(String url) {
  var s = url;
  while (s.isNotEmpty) {
    final last = s[s.length - 1];
    if (_trailing.contains(last)) {
      s = s.substring(0, s.length - 1);
    } else if (_pairs[last] case final open?) {
      final opens = open.allMatches(s).length;
      final closes = last.allMatches(s).length;
      if (closes > opens) {
        s = s.substring(0, s.length - 1);
      } else {
        break;
      }
    } else {
      break;
    }
  }
  return s;
}

/// Normalizes link text or an `href` to a safe web URI, or `null`.
///
/// Only `http` and `https` are accepted; `www.` gets an `https://` prefix.
Uri? normalizeLink(String? raw) {
  final s = raw?.trim();
  if (s == null || s.isEmpty) return null;
  if (s.toLowerCase().startsWith('www.')) {
    final uri = SafeUrl.parse('https://$s');
    if (uri == null) return null;
    final labels = uri.host.split('.');
    if (labels.length < 3 || labels.any((l) => l.isEmpty)) return null;
    return uri;
  }
  return SafeUrl.parse(s);
}

/// Finds bare `https://…`, `http://…` and `www.…` links in [text].
///
/// Trailing punctuation and unbalanced closing brackets are left out of the
/// match. Only http(s) targets are returned. Matches are in text order.
List<LinkMatch> findLinks(String text) {
  final out = <LinkMatch>[];
  for (final m in _bareUrl.allMatches(text)) {
    final raw = _trimTrailing(m.group(0)!);
    final uri = normalizeLink(raw);
    if (uri == null) continue;
    out.add(LinkMatch(start: m.start, end: m.start + raw.length, uri: uri));
  }
  return out;
}

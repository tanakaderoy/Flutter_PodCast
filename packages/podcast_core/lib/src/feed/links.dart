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

const _trailing = '.,;:!?\'"*_~>。、，．！？」』）';
const _closers = {')': '(', ']': '[', '}': '{'};

/// [url] without trailing punctuation and unbalanced closing brackets.
/// Linear: bracket counts are taken once and updated as characters drop.
String _trimTrailing(String url) {
  final opens = <String, int>{for (final o in _closers.values) o: 0};
  final closes = <String, int>{for (final c in _closers.keys) c: 0};
  for (var i = 0; i < url.length; i++) {
    final ch = url[i];
    if (opens.containsKey(ch)) opens[ch] = opens[ch]! + 1;
    if (closes.containsKey(ch)) closes[ch] = closes[ch]! + 1;
  }
  var end = url.length;
  while (end > 0) {
    final last = url[end - 1];
    if (_trailing.contains(last)) {
      end--;
    } else if (_closers[last] case final open?) {
      if (closes[last]! > opens[open]!) {
        closes[last] = closes[last]! - 1;
        end--;
      } else {
        break;
      }
    } else {
      break;
    }
  }
  return url.substring(0, end);
}

final _hrefWhitespace = RegExp(r'[\t\r\n]');

bool _dottedHost(Uri uri) {
  final labels = uri.host.split('.');
  return labels.length >= 2 && labels.every((l) => l.isNotEmpty);
}

/// Normalizes link text or an `href` to a safe web URI, or `null`.
///
/// Only `http` and `https` are accepted; `www.` gets an `https://` prefix.
/// Tabs and line breaks are dropped, as HTML does for URLs.
Uri? normalizeLink(String? raw) {
  final s = raw?.replaceAll(_hrefWhitespace, '').trim();
  if (s == null || s.isEmpty) return null;
  if (s.toLowerCase().startsWith('www.')) {
    final uri = SafeUrl.parse('https://$s');
    if (uri == null || uri.host.split('.').length < 3 || !_dottedHost(uri)) {
      return null;
    }
    return uri;
  }
  return SafeUrl.parse(s);
}

/// [primary] plus the [secondary] links that overlap none of it, in text
/// order. Both lists must be sorted and internally non-overlapping. Linear.
List<LinkMatch> mergeLinks(List<LinkMatch> primary, List<LinkMatch> secondary) {
  final out = <LinkMatch>[];
  var i = 0;
  var p = 0;
  for (final b in secondary) {
    while (p < primary.length && primary[p].end <= b.start) {
      p++;
    }
    if (p < primary.length && primary[p].start < b.end) continue;
    while (i < primary.length && primary[i].start < b.start) {
      out.add(primary[i++]);
    }
    out.add(b);
  }
  while (i < primary.length) {
    out.add(primary[i++]);
  }
  return out;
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
    if (uri == null || !_dottedHost(uri)) continue;
    out.add(LinkMatch(start: m.start, end: m.start + raw.length, uri: uri));
  }
  return out;
}

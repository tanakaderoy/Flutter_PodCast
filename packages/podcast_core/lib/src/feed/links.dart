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

/// Top-level domains recognised in links written without a scheme or `www.`
/// ("patreon.com/show"). Deliberately a short list of common ones: anything
/// else ("file.txt", "node.js", "e.g.") stays plain text.
const _bareTlds = <String>{
  'com', 'org', 'net', 'edu', 'gov', 'io', 'co', 'fm', 'tv', 'me', 'app',
  'dev', 'ly', 'gg', 'to', 'be', 'ai', 'us', 'uk', 'co.uk', 'ca', 'au', 'de',
  'fr', 'es', 'it', 'nl', 'jp', 'in', 'br', 'info', 'biz', 'xyz', 'link',
  'show', 'live', 'store', 'shop', 'news', 'media', 'studio', 'page', 'site',
  'online', 'pod', 'audio', 'art', //
};

final _tldPattern =
    (_bareTlds.toList()..sort((a, b) => b.length.compareTo(a.length)))
        .map((t) => t.replaceAll('.', r'\.'))
        .join('|');

// Either a scheme/www URL (group 1) or a bare domain (group 2). Both start at
// a word boundary that is not part of a longer token, path or e-mail address.
final _linkCandidate = RegExp(
  r'(?<![\w./@:%-])(?:'
  r'((?:https?://|www\.)[^\s<>"]+)'
  r'|'
  '((?:[a-z0-9][a-z0-9-]*\\.)+(?:$_tldPattern)'
  r'(?![\w@\x27\u2019-]|\.\w)(?::\d{1,5}(?!\d))?(?:[/?#][^\s<>"]*)?)'
  r')',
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

/// Finds bare `https://…`, `http://…`, `www.…` and scheme-less `domain.tld/…`
/// (common TLDs only) links in [text].
///
/// Trailing punctuation and unbalanced closing brackets are left out of the
/// match. Only http(s) targets are returned. Matches are in text order.
List<LinkMatch> findLinks(String text) {
  final out = <LinkMatch>[];
  for (final m in _linkCandidate.allMatches(text)) {
    final bare = m.group(2) != null;
    final raw = _trimTrailing(m.group(0)!);
    final uri = normalizeLink(bare ? 'https://$raw' : raw);
    if (uri == null || !_dottedHost(uri)) continue;
    // "1.5.com", "3.14.in": every label needs a letter.
    if (bare && uri.host.split('.').any((l) => !l.contains(_letter))) continue;
    out.add(LinkMatch(start: m.start, end: m.start + raw.length, uri: uri));
  }
  return out;
}

final _letter = RegExp('[a-z]', caseSensitive: false);

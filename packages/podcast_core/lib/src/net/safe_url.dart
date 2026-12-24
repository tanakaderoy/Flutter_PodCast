/// Validation for URLs that come from untrusted sources (feeds, iTunes).
///
/// Only absolute `http`/`https` URLs with a host and without user info are
/// accepted. Everything else (`javascript:`, `intent:`, `file:`, `content:`,
/// `data:`, relative paths) is rejected.
abstract final class SafeUrl {
  /// Max accepted URL length.
  static const maxLength = 2048;

  /// Parses [raw] and returns the URI if it is safe to open or fetch.
  static Uri? parse(String? raw) {
    final s = raw?.trim();
    if (s == null || s.isEmpty || s.length > maxLength) return null;
    final uri = Uri.tryParse(s);
    if (uri == null || !uri.hasScheme) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    if (uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
    return uri;
  }

  /// Like [parse] but upgrades `http` to `https` (cleartext is disabled in the
  /// app's network policy).
  static Uri? parseHttps(String? raw) {
    final uri = parse(raw);
    if (uri == null) return null;
    return uri.scheme == 'https'
        ? uri
        : uri.replace(scheme: 'https', port: uri.port == 80 ? 443 : uri.port);
  }

  /// [parseHttps] as a string, or `null`.
  static String? httpsString(String? raw) => parseHttps(raw)?.toString();

  /// Returns the canonical feed URL key for [raw]: upgraded to `https://` via
  /// [httpsString] when valid, otherwise trimmed as-is.
  static String canonicalFeedUrl(String raw) => httpsString(raw) ?? raw.trim();
}

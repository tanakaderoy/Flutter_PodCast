const _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

/// Offsets in minutes east of UTC.
const _zones = {
  'UT': 0,
  'UTC': 0,
  'GMT': 0,
  'Z': 0,
  'EST': -5 * 60,
  'EDT': -4 * 60,
  'CST': -6 * 60,
  'CDT': -5 * 60,
  'MST': -7 * 60,
  'MDT': -6 * 60,
  'PST': -8 * 60,
  'PDT': -7 * 60,
};

final _rfc822 = RegExp(
  r'^(?:[A-Za-z]{2,9},?\s+)?' // optional weekday
  r'(\d{1,2})\s+([A-Za-z]{3,9})\.?\s+(\d{2,4})' // day month year
  r'(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?' // optional time
  r'(?:\s*([A-Za-z]{1,5}|[+-]\d{2}:?\d{2}))?$', // optional zone
);

/// Parses an RFC 822 / RSS `pubDate`, tolerating common real-world variations.
/// Falls back to ISO 8601. Returns UTC, or `null` if unparseable.
DateTime? parseRfc822(String? raw) {
  final s = raw?.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (s == null || s.isEmpty) return null;
  final m = _rfc822.firstMatch(s);
  if (m == null) return DateTime.tryParse(s)?.toUtc();

  final day = int.parse(m.group(1)!);
  final month = _months[m.group(2)!.substring(0, 3).toLowerCase()];
  var year = int.parse(m.group(3)!);
  if (month == null || m.group(3)!.length == 3) return null;
  if (year < 100) year += year < 50 ? 2000 : 1900;
  final hour = int.tryParse(m.group(4) ?? '') ?? 0;
  final minute = int.tryParse(m.group(5) ?? '') ?? 0;
  final second = int.tryParse(m.group(6) ?? '') ?? 0;
  if (day < 1 || day > 31 || hour > 23 || minute > 59 || second > 60) {
    return null;
  }

  final offsetMinutes = _offset(m.group(7));
  if (offsetMinutes == null) return null;
  final local = DateTime.utc(year, month, day, hour, minute, second);
  if (local.month != month) return null; // e.g. 31 Feb
  return local.subtract(Duration(minutes: offsetMinutes));
}

int? _offset(String? zone) {
  if (zone == null || zone.isEmpty) return 0;
  if (zone.startsWith('+') || zone.startsWith('-')) {
    final digits = zone.substring(1).replaceAll(':', '');
    final h = int.parse(digits.substring(0, 2));
    final m = int.parse(digits.substring(2, 4));
    final sign = zone.startsWith('-') ? -1 : 1;
    return sign * (h * 60 + m);
  }
  final upper = zone.toUpperCase();
  // Unknown alphabetic zones are treated as UTC rather than rejecting the date.
  return _zones[upper] ?? 0;
}

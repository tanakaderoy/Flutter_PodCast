/// A playback timestamp found in free text (show notes).
final class TimestampMatch {
  const TimestampMatch({
    required this.start,
    required this.end,
    required this.position,
  });

  /// Inclusive start offset in the text (includes an enclosing bracket).
  final int start;

  /// Exclusive end offset in the text (includes an enclosing bracket).
  final int end;

  /// The time the text refers to.
  final Duration position;

  @override
  bool operator ==(Object other) =>
      other is TimestampMatch &&
      other.start == start &&
      other.end == end &&
      other.position == position;

  @override
  int get hashCode => Object.hash(start, end, position);

  @override
  String toString() => 'TimestampMatch($start, $end, $position)';
}

// h:mm:ss or m:ss. Seconds (and minutes when hours are present) are two
// digits 00-59, which rules out ratios and scores like "3:2". The lookbehind
// rejects times glued to other tokens (dates, versions, prices, ids); the
// lookahead rejects longer colon chains, decimals and trailing word chars.
final _timestamp = RegExp(
  r'(?<![\w:.,/$€£#@=])(?<![A-Za-z_][-–—])(?:(\d{1,2}):([0-5]\d):([0-5]\d)|(\d{1,3}):([0-5]\d))'
  r'(?![\w:/%]|[.,]\d)',
);

final _meridiem = RegExp(r'^\s?[ap]\.?\s?m\b\.?', caseSensitive: false);

// "10:30-11:45 pm": the first time of a clock range, the second is caught by
// the meridiem check.
final _clockRange = RegExp(
  r'^\s?[-–—]\s?\d{1,2}:[0-5]\d(?::[0-5]\d)?\s?[ap]\.?\s?m\b',
  caseSensitive: false,
);

// "10:30 EST", "9:00 UTC": a time of day with a timezone abbreviation.
final _timezone = RegExp(
  r'^\s?(?:EST|EDT|ET|CST|CDT|CT|MST|MDT|MT|PST|PDT|PT|UTC|GMT|BST|CET)\b',
);

final _clockWord = RegExp(r'\b(?:noon|midnight)\s+$', caseSensitive: false);

final _leadingPunctuation = RegExp('^[(\\[<"\']+');
final _domainPath = RegExp(r'^[\w-]+(?:\.[\w-]+)+/');

/// Whether the whitespace-delimited token around [start] is a URL.
bool _insideUrl(String text, int start, int end) {
  var a = start;
  while (a > 0 && !_isSpace(text.codeUnitAt(a - 1))) {
    a--;
  }
  var b = end;
  while (b < text.length && !_isSpace(text.codeUnitAt(b))) {
    b++;
  }
  final token = text.substring(a, b).replaceFirst(_leadingPunctuation, '');
  return token.contains('://') ||
      token.toLowerCase().startsWith('www.') ||
      _domainPath.hasMatch(token);
}

bool _isSpace(int c) => c == 0x20 || (c >= 0x09 && c <= 0x0d) || c == 0xa0;

/// Finds `h:mm:ss`, `hh:mm:ss`, `m:ss` and `mm:ss` timestamps in [text].
///
/// Times of day ("10:30 AM", "10:30-11:45 pm", "9:00 EST", "noon 12:00"),
/// anything inside a URL, dates, prices, versions and ratios
/// are not matched. A timestamp wrapped in `()` or `[]` includes the brackets
/// in its range. Matches are in text order and never overlap.
List<TimestampMatch> findTimestamps(String text) {
  final out = <TimestampMatch>[];
  for (final m in _timestamp.allMatches(text)) {
    final after = text.substring(m.end);
    if (_meridiem.hasMatch(after) ||
        _clockRange.hasMatch(after) ||
        _timezone.hasMatch(after) ||
        _clockWord.hasMatch(text.substring(0, m.start)) ||
        _insideUrl(text, m.start, m.end)) {
      continue;
    }
    final Duration position;
    if (m.group(1) != null) {
      position = Duration(
        hours: int.parse(m.group(1)!),
        minutes: int.parse(m.group(2)!),
        seconds: int.parse(m.group(3)!),
      );
    } else {
      position = Duration(
        minutes: int.parse(m.group(4)!),
        seconds: int.parse(m.group(5)!),
      );
    }
    var start = m.start;
    var end = m.end;
    if (start > 0 && end < text.length) {
      final open = text[start - 1];
      final close = text[end];
      if ((open == '(' && close == ')') || (open == '[' && close == ']')) {
        start--;
        end++;
      }
    }
    out.add(TimestampMatch(start: start, end: end, position: position));
  }
  return out;
}

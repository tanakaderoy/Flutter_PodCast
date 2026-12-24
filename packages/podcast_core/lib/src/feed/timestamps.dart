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
  r'(?<![\w:.,/$€£#@])(?:(\d{1,2}):([0-5]\d):([0-5]\d)|(\d{1,3}):([0-5]\d))'
  r'(?![\w:/%]|[.,]\d)',
);

final _meridiem = RegExp(r'^\s?[ap]\.?\s?m\b\.?', caseSensitive: false);

/// Finds `h:mm:ss`, `hh:mm:ss`, `m:ss` and `mm:ss` timestamps in [text].
///
/// Times of day ("10:30 AM", "7:05 p.m."), dates, prices, versions and ratios
/// are not matched. A timestamp wrapped in `()` or `[]` includes the brackets
/// in its range. Matches are in text order and never overlap.
List<TimestampMatch> findTimestamps(String text) {
  final out = <TimestampMatch>[];
  for (final m in _timestamp.allMatches(text)) {
    if (_meridiem.hasMatch(text.substring(m.end))) continue;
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

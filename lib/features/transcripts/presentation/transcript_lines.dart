import 'package:flutter/foundation.dart' show immutable;
import 'package:podcast_core/podcast_core.dart';

/// Longest stretch of untimed text shown as one paragraph.
const _maxParagraph = 500;

/// One row of the transcript: a timed cue, or a paragraph of static text.
@immutable
final class TranscriptLine {
  const TranscriptLine(this.text, {this.start, this.speaker});

  final String text;
  final Duration? start;
  final String? speaker;
}

/// One search hit: characters [start] to [end] of line [line].
typedef TranscriptMatch = ({int line, int start, int end});

/// The rows of [transcript]. For a timed one, row indices are cue indices.
List<TranscriptLine> transcriptLines(Transcript transcript) {
  if (transcript.isTimed) {
    return [
      for (final cue in transcript.cues)
        TranscriptLine(cue.text, start: cue.start, speaker: cue.speaker),
    ];
  }
  return [
    for (final paragraph in (transcript.plainText ?? '').split('\n'))
      for (final part in _split(paragraph.trim())) TranscriptLine(part),
  ];
}

/// Breaks an overlong paragraph at spaces, so it builds lazily and a search
/// match can be scrolled to.
Iterable<String> _split(String paragraph) sync* {
  var from = 0;
  while (paragraph.length - from > _maxParagraph) {
    // Only the window is searched: looking back through the whole paragraph
    // takes quadratic time on text without spaces.
    final window = paragraph.substring(from, from + _maxParagraph + 1);
    var cut = from + window.lastIndexOf(' ');
    if (cut <= from) {
      cut = from + _maxParagraph;
      // Not between the halves of a surrogate pair.
      if ((paragraph.codeUnitAt(cut) & 0xFC00) == 0xDC00) cut--;
    }
    yield paragraph.substring(from, cut);
    from = paragraph[cut] == ' ' ? cut + 1 : cut;
  }
  if (from < paragraph.length) yield paragraph.substring(from);
}

/// The row of [lines] that stands for [line], which was row [index] of an
/// older copy: the nearest one with the same text, else the one playing then.
int sameLineIn(List<TranscriptLine> lines, TranscriptLine line, int index) {
  int? same;
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].text == line.text &&
        (same == null || (i - index).abs() < (same - index).abs())) {
      same = i;
    }
  }
  if (same != null) return same;
  final start = line.start;
  if (start != null) {
    final playing = lines.lastIndexWhere((l) {
      final other = l.start;
      return other != null && other <= start;
    });
    if (playing >= 0) return playing;
  }
  return index < lines.length ? index : lines.length - 1;
}

/// Every case-insensitive occurrence of [query] in [lines], in reading order.
List<TranscriptMatch> searchLines(List<TranscriptLine> lines, String query) {
  final needle = query.trim();
  if (needle.isEmpty) return const [];
  final pattern = RegExp(RegExp.escape(needle), caseSensitive: false);
  return [
    for (var i = 0; i < lines.length; i++)
      for (final match in pattern.allMatches(lines[i].text))
        (line: i, start: match.start, end: match.end),
  ];
}

import '../models/transcript.dart';

/// A silence this long ends a line.
const _pause = Duration(seconds: 1);

/// The longest line made from single words, in time and in characters.
const _maxDuration = Duration(seconds: 10);
const _maxLength = 120;

/// The share of one-word cues from which a transcript counts as word by word.
const _wordShare = 0.8;

/// Fewer cues than this say nothing about how a file is cut.
const _minCues = 5;

final _whitespace = RegExp(r'\s');
final _leadingWhitespace = RegExp(r'^\s');
final _sentenceEnd = RegExp(r'''[.!?…]["'”’)\]]*$''');
// Never starts a line: closing punctuation, a hyphenated ending, a contraction.
final _closing = RegExp(r'''^[.,!?;:%…)\]}”]+$''');
final _suffix = RegExp(r'''^(?:-\w|['’](?:s|t|d|m|re|ve|ll)\b)''');
final _opening = RegExp(r'[(\[{“]$');

/// Joins the cues of a word-by-word transcript into readable lines. A line ends
/// at a change of speaker, the end of a sentence, a pause, or its longest
/// length. Cues that already hold phrases are returned as they are, apart from
/// surrounding whitespace.
///
/// [cues] must be sorted by start time.
List<TranscriptCue> groupWordCues(List<TranscriptCue> cues) {
  var words = 0;
  var spaced = 0;
  for (final cue in cues) {
    if (!cue.text.trim().contains(_whitespace)) words++;
    if (cue.text.startsWith(_leadingWhitespace)) spaced++;
  }
  if (cues.length < _minCues || words < cues.length * _wordShare) {
    return [for (final cue in cues) cue.copyWith(text: cue.text.trim())];
  }
  // Where a space marks each new word, a token without one continues the last.
  final spaceMarksWords = spaced * 2 >= cues.length;

  final lines = <TranscriptCue>[];
  final text = StringBuffer();
  late TranscriptCue first;
  late TranscriptCue last;
  String? speaker;
  var tail = '';

  void close() {
    lines.add(
      TranscriptCue(
        start: first.start,
        end: last.end,
        text: text.toString(),
        speaker: speaker,
      ),
    );
    text.clear();
  }

  for (final cue in cues) {
    final word = cue.text.trim();
    if (word.isEmpty) continue;
    final joined =
        _closing.hasMatch(word) ||
        _suffix.hasMatch(word) ||
        (spaceMarksWords && !cue.text.startsWith(_leadingWhitespace));
    if (text.isNotEmpty) {
      final otherSpeaker = cue.speaker != null && cue.speaker != speaker;
      final full =
          _sentenceEnd.hasMatch(tail) ||
          cue.start - (last.end ?? last.start) > _pause ||
          (cue.end ?? cue.start) - first.start > _maxDuration ||
          text.length + word.length + 1 > _maxLength;
      // A token that belongs to the word before stays with it.
      if (otherSpeaker || (full && !joined)) close();
    }
    if (text.isEmpty) {
      first = cue;
      speaker = cue.speaker;
    } else if (!joined && !_opening.hasMatch(tail)) {
      text.write(' ');
    }
    text.write(word);
    tail = word;
    last = cue;
  }
  if (text.isNotEmpty) close();
  return lines;
}

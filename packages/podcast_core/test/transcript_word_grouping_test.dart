import 'dart:convert';

import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

/// Words a tenth of a second apart; [at] sets a start in seconds.
Map<String, Object> _word(String body, double at, [String? speaker]) => {
  'startTime': at,
  'endTime': at + 0.3,
  'body': body,
  'speaker': ?speaker,
};

List<TranscriptCue> _parse(List<Map<String, Object>> segments) =>
    const TranscriptParser()
        .parseJson(jsonEncode({'version': '1.0.0', 'segments': segments}))
        .valueOrNull!
        .cues;

List<Map<String, Object>> _words(List<String> words) => [
  for (final (i, word) in words.indexed) _word(word, i * 0.4),
];

List<String> _texts(List<TranscriptCue> cues) => [for (final c in cues) c.text];

void main() {
  test('words make sentences, from the first start to the last end', () {
    final cues = _parse(_words(['Coming', 'up,', 'news.', 'Then', 'more.']));

    expect(_texts(cues), ['Coming up, news.', 'Then more.']);
    expect(cues.first.start, Duration.zero);
    expect(cues.first.end, const Duration(milliseconds: 1100));
    expect(cues.last.start, const Duration(milliseconds: 1200));
  });

  test('a new speaker starts a line', () {
    final cues = _parse([
      _word('so', 0, 'Ada'),
      _word('yes', 0.4, 'Grace'),
      _word('indeed', 0.8, 'Grace'),
      _word('it', 1.2, 'Grace'),
      _word('is', 1.6, 'Grace'),
    ]);

    expect(_texts(cues), ['so', 'yes indeed it is']);
    expect([for (final c in cues) c.speaker], ['Ada', 'Grace']);
  });

  test('a pause starts a line', () {
    final cues = _parse([
      _word('one', 0),
      _word('two', 0.4),
      _word('three', 3),
      _word('four', 3.4),
      _word('five', 3.8),
    ]);

    expect(_texts(cues), ['one two', 'three four five']);
  });

  test('unbroken speech is cut by length and by duration', () {
    final long = _parse(_words(List.filled(100, 'abcdefghi')));
    expect(long.every((c) => c.text.length <= 120), isTrue);
    expect(long.length, greaterThan(5));

    final slow = _parse([for (var i = 0; i < 40; i++) _word('a', i * 1.0)]);
    expect(
      slow.every((c) => c.end! - c.start <= const Duration(seconds: 10)),
      isTrue,
    );
    expect(slow.length, greaterThan(3));
  });

  test('punctuation and word endings join without a space', () {
    expect(
      _texts(
        _parse(
          _words(['It', '’s', 'well', '-known', ',', '(', 'so', ')', '.']),
        ),
      ),
      ['It’s well-known, (so).'],
    );
  });

  test('leading spaces mark words, and other tokens continue them', () {
    expect(
      _texts(_parse(_words([' Pod', 'cast', 'ing', ' is', ' fun', '.']))),
      ['Podcasting is fun.'],
    );
  });

  test('phrase cues are left as they are', () {
    final cues = _parse(
      _words([
        'All right, Jordan.',
        '[Laughter]',
        'and you put',
        ' this ',
        'together.',
      ]),
    );

    expect(_texts(cues), [
      'All right, Jordan.',
      '[Laughter]',
      'and you put',
      'this',
      'together.',
    ]);
  });

  test('the cue cap counts lines, not words', () {
    final cues = _parse([
      for (var i = 0; i < TranscriptParser.maxCues + 10; i++)
        _word(i.isEven ? 'a' : 'b.', i * 0.4),
    ]);

    expect(cues.length, (TranscriptParser.maxCues + 10) ~/ 2);
  });
}

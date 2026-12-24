import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

List<Duration> found(String s) => [
  for (final m in findTimestamps(s)) m.position,
];

void main() {
  group('matches', () {
    test('m:ss and mm:ss', () {
      expect(found('at 5:07 we start'), [
        const Duration(minutes: 5, seconds: 7),
      ]);
      expect(found('12:34 intro'), [const Duration(minutes: 12, seconds: 34)]);
      expect(found('75:00 outro'), [const Duration(minutes: 75)]);
    });

    test('h:mm:ss and hh:mm:ss', () {
      expect(found('1:02:03 deep dive'), [
        const Duration(hours: 1, minutes: 2, seconds: 3),
      ]);
      expect(found('10:00:59'), [const Duration(hours: 10, seconds: 59)]);
    });

    test('reports offsets and handles several per text', () {
      const text = 'Intro 0:00\nTopic 12:34 and 1:00:00.';
      final ms = findTimestamps(text);
      expect(ms.map((m) => text.substring(m.start, m.end)), [
        '0:00',
        '12:34',
        '1:00:00',
      ]);
    });

    test('brackets and parens are part of the range', () {
      const text = 'See (12:34) and [1:02:03] ok';
      final ms = findTimestamps(text);
      expect(ms.map((m) => text.substring(m.start, m.end)), [
        '(12:34)',
        '[1:02:03]',
      ]);
    });

    test('unbalanced brackets are left out', () {
      const text = '(12:34]';
      final m = findTimestamps(text).single;
      expect(text.substring(m.start, m.end), '12:34');
    });

    test('ranges and punctuation', () {
      expect(found('12:34-14:20'), hasLength(2));
      expect(found('Start 3:15, then 4:00.'), hasLength(2));
      expect(found('- 00:45 - Welcome'), hasLength(1));
    });
  });

  group('rejects', () {
    for (final s in [
      '10:30 AM',
      '10:30AM',
      '10:30 pm',
      '7:05 p.m.',
      '7:05 a.m',
      '9:00 P.M. EST',
      '10:30–11:45 AM',
      '10:30-11:45 pm',
      '10:30 - 11:45 PM',
      '10:30 EST',
      '9:00 UTC',
      '3:15 PT',
      '8:00 GMT',
      '8:00 BST',
      '7:30 CET',
      'noon 12:00',
      'Midnight 0:00',
      'https://youtu.be/abc?t=12:34',
      'see (https://x.test/watch?v=1&t=1:02:03)',
      'www.example.com/ep/12:34',
      'youtu.be/abc/12:34',
      'https://x.test/a?t=5:30',
      'x.test/p?time=5:30',
      '3:2',
      '3:2 ratio',
      '12:60',
      '1:75:00',
      '12/10 5:99',
      '2024-10-12T10:30:00Z',
      '12:34:56:78',
      r'$12:30',
      '€1:30',
      'v1.2:30',
      '1.12:30',
      '10,12:30',
      'http://host:8080',
      'a:30',
      '12:345',
      '12:34.5',
      '12:34s',
      'ab12:34',
      '12:34/5',
      '50:30%',
      '',
      'no times here',
    ]) {
      test('"$s"', () => expect(findTimestamps(s), isEmpty));
    }
  });

  test('real show notes fixture', () {
    const text =
        'PLEASE be aware time-codes below may shift due to any inserted ads. '
        'Maybe skip a few extra minutes for spoiler sections.\n\n'
        '00:00 The Start\n\n'
        '05:44 New Star Trek HBO Series\n\n'
        '11:33 Attack on Titan Movie Details\n\n'
        '15:03 Warcraft Series Announced\n\n'
        '18:39 Halo Movie Happening\n\n'
        "21:21 Narnia: The Magician's Nephew Trailer\n\n"
        '24:50 LOTR: The Hunt for Gollum Trailer\n\n'
        '31:11 Rogue Trooper Movie Trailer\n\n'
        '33:24 Avengers: Doomsday Movie Review\n\n'
        '01:06:55 Avengers: Doomsday Spoiler Segment\n\n'
        '01:36:42 Dune Part Three Movie Review';
    final ms = findTimestamps(text);
    expect(ms.map((m) => m.position), [
      Duration.zero,
      const Duration(minutes: 5, seconds: 44),
      const Duration(minutes: 11, seconds: 33),
      const Duration(minutes: 15, seconds: 3),
      const Duration(minutes: 18, seconds: 39),
      const Duration(minutes: 21, seconds: 21),
      const Duration(minutes: 24, seconds: 50),
      const Duration(minutes: 31, seconds: 11),
      const Duration(minutes: 33, seconds: 24),
      const Duration(hours: 1, minutes: 6, seconds: 55),
      const Duration(hours: 1, minutes: 36, seconds: 42),
    ]);
    for (final m in ms) {
      expect(text.substring(m.start, m.end), matches(r'^[\d:]+$'));
    }
  });
}

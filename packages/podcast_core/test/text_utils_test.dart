import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

void main() {
  group('parseItunesDuration', () {
    final cases = <String?, Duration?>{
      '1:02:03': const Duration(hours: 1, minutes: 2, seconds: 3),
      '62:03': const Duration(minutes: 62, seconds: 3),
      '3723': const Duration(seconds: 3723),
      '3723.5': const Duration(seconds: 3723, milliseconds: 500),
      ' 05:00 ': const Duration(minutes: 5),
      'bogus': null,
      '': null,
      null: null,
      '1:2:3:4': null,
      '-5': null,
      '1:xx': null,
      // Too large for a Duration: must not overflow to a negative value.
      '99999999999999999': null,
      '1e300': null,
      '999999999999:00:00': null,
      '3153600000': const Duration(days: 36500),
    };
    cases.forEach((raw, expected) {
      test('"$raw"', () => expect(parseItunesDuration(raw), expected));
    });
  });

  group('parseRfc822', () {
    final cases = <String, DateTime?>{
      'Tue, 10 Jun 2003 04:00:00 GMT': DateTime.utc(2003, 6, 10, 4),
      'Tue, 10 Jun 2003 04:00:00 +0000': DateTime.utc(2003, 6, 10, 4),
      'Wed, 02 Oct 2002 08:00:00 EST': DateTime.utc(2002, 10, 2, 13),
      'Wed, 02 Oct 2002 13:00:00 PDT': DateTime.utc(2002, 10, 2, 20),
      '2 Oct 2002 08:00 -0130': DateTime.utc(2002, 10, 2, 9, 30),
      'Mon, 5 Feb 24 10:20:30 Z': DateTime.utc(2024, 2, 5, 10, 20, 30),
      'Mon, 05 Feb 2024 10:20:30 +05:30': DateTime.utc(2024, 2, 5, 4, 50, 30),
      'Thursday, 01 January 1998 00:00:00 UT': DateTime.utc(1998),
      '01 Sept 2020 12:00:00 CDT': DateTime.utc(2020, 9, 1, 17),
      '2024-03-01T12:00:00Z': DateTime.utc(2024, 3, 1, 12),
      '2024-03-01T12:00:00+02:00': DateTime.utc(2024, 3, 1, 10),
      'not a date': null,
      '': null,
      '31 Feb 2020 00:00:00 GMT': null,
    };
    cases.forEach((raw, expected) {
      test('"$raw"', () {
        final parsed = parseRfc822(raw);
        expect(parsed, expected);
        if (parsed != null) expect(parsed.isUtc, isTrue);
      });
    });
  });

  group('htmlToPlainText', () {
    test('decodes entities and strips tags', () {
      expect(htmlToPlainText('<b>Tom &amp; Jerry</b> &lt;3'), 'Tom & Jerry <3');
    });
    test('keeps paragraph breaks and br', () {
      expect(
        htmlToPlainText('<p>One\n  two</p><p>Three<br>four</p>'),
        'One two\n\nThree\nfour',
      );
    });
    test('drops scripts and handles empty input', () {
      expect(htmlToPlainText('<script>x()</script>Hi'), 'Hi');
      expect(htmlToPlainText(null), '');
      expect(htmlToPlainText('   '), '');
    });
    test('plain text passes through', () {
      expect(htmlToPlainText('Just text'), 'Just text');
    });
  });
}

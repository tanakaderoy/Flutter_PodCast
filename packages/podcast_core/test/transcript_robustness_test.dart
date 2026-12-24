import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

const _timing = '00:00.000 --> 00:01.000';

void main() {
  const parser = TranscriptParser();

  group('transcripts without usable cues', () {
    test('empty or unusable JSON and VTT are ParseFailures', () {
      for (final raw in [
        '{"segments":[]}',
        '{"segments":[{"body":"no time"}]}',
      ]) {
        expect(parser.parseJson(raw).failureOrNull, isA<ParseFailure>());
      }
      for (final raw in ['WEBVTT', 'WEBVTT\n\nNOTE nothing here\n']) {
        expect(parser.parseVtt(raw).failureOrNull, isA<ParseFailure>());
      }
    });

    test('fetchPreferred falls back past an empty JSON and VTT', () async {
      final client = TranscriptClient(
        MockClient((request) async {
          return switch (request.url.path) {
            '/t.json' => http.Response('{"segments":[]}', 200),
            '/t.vtt' => http.Response('WEBVTT\n', 200),
            _ => http.Response('1\n00:00:00,000 --> 00:00:01,000\nHi\n', 200),
          };
        }),
      );
      final result = await client.fetchPreferred(const [
        TranscriptRef(
          url: 'https://example.com/t.json',
          type: 'application/json',
        ),
        TranscriptRef(url: 'https://example.com/t.vtt', type: 'text/vtt'),
        TranscriptRef(url: 'https://example.com/t.srt', type: 'text/srt'),
      ]);
      expect(result.valueOrNull?.format, TranscriptFormat.srt);
    });
  });

  group('cue times', () {
    test('accepts numeric strings', () {
      final cue = parser
          .parseJson(
            '{"segments":[{"startTime":"1.5","endTime":" 2 ","body":"a"}]}',
          )
          .valueOrNull!
          .cues
          .single;
      expect(cue.start, const Duration(milliseconds: 1500));
      expect(cue.end, const Duration(seconds: 2));
    });

    test('skips times over 100 years instead of overflowing', () {
      final cues = parser
          .parseJson(
            '{"segments":['
            '{"startTime":1e300,"body":"huge"},'
            '{"startTime":9223372036854775807,"body":"max int"},'
            '{"startTime":"Infinity","body":"inf"},'
            '{"startTime":1,"endTime":1e17,"body":"ok"}]}',
          )
          .valueOrNull!
          .cues;
      expect(cues.single.text, 'ok');
      expect(cues.single.end, isNull);

      expect(
        parser
            .parseVtt(
              'WEBVTT\n\n99999999999999:00:00.000 --> '
              '99999999999999:00:01.000\nhuge',
            )
            .failureOrNull,
        isA<ParseFailure>(),
      );
    });
  });

  group('deeply nested markup', () {
    test('returns ParseFailure instead of overflowing', () {
      final sw = Stopwatch()..start();
      for (final tag in [
        '<div>',
        '<span>',
        '<b>',
        '<div/>',
        '<ul><li>',
        '<blockquote><li>',
        '<span><div></span>',
        '<div title="</div>">',
      ]) {
        expect(
          parser.parseHtml('${tag * 15000}x').failureOrNull,
          isA<ParseFailure>(),
          reason: tag,
        );
      }
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('drops a hostile cue line but keeps the rest', () {
      final cues = parser
          .parseVtt('WEBVTT\n\n$_timing\n${'<div>' * 15000}x\nkept\n')
          .valueOrNull!
          .cues;
      expect(cues.single.text, 'kept');
    });

    test('htmlToPlainText does not recurse over nested elements', () {
      expect(htmlToPlainText('${'<span>' * 15000}deep'), 'deep');
    });

    test('does not reject ordinary documents with unclosed tags', () {
      for (final body in [
        '<p>x',
        '<p><i>x</p>',
        '<p><font color="red">x</p>',
        '<b><p>x</b></p>',
        'x<br>y<br/><img src="a.png"><hr><input>',
        '<ul><li>x<li><p>y</ul>',
        '<dl><dt>x<dd>y</dl>',
        '<table><thead><tr><th>x<tbody><tr><td>y<td>z</table>',
        '<h2>x<h3>y',
        '<a href="#">x',
        '<select><option>x<option>y</select>',
        '<cite>A:</cite><time>0:00</time><p>x</p>',
        '<!-- <div> --><script>"<div>"</script><p title="<div>">x</p>',
        '<svg><path/><circle /></svg>x',
      ]) {
        expect(
          parser.parseHtml('<html><body>${body * 2000}').failureOrNull,
          isNull,
          reason: body,
        );
      }
    });
  });

  group('oversized markup tokens', () {
    test('are rejected before the slow HTML parser sees them', () {
      final sw = Stopwatch()..start();
      final long = 'a' * 1000000;
      expect(parser.parseHtml('<$long>Hi').isOk, isFalse);
      expect(parser.parseHtml('Hi</$long>').isOk, isFalse);
      expect(parser.parseHtml('<!DOCTYPE $long>Hi').isOk, isFalse);
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('a voice tag with endless classes loses only its own line', () {
      final sw = Stopwatch()..start();
      final cue = parser
          .parseVtt('WEBVTT\n\n$_timing\n<v${'.a' * 500000}\nHi\n')
          .valueOrNull!
          .cues
          .single;
      expect(cue.text, 'Hi');
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('ordinary doctypes and custom elements still parse', () {
      final transcript = parser
          .parseHtml(
            '<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Strict//EN" '
            '"http://www.w3.org/TR/xhtml1/DTD/xhtml1-strict.dtd">'
            '<my-transcript-element>Hi</my-transcript-element>',
          )
          .valueOrNull!;
      expect(transcript.plainText, 'Hi');
    });
  });

  group('cue boundaries', () {
    test('cues without blank lines do not merge', () {
      const vtt =
          'WEBVTT\n\n'
          '00:00.000 --> 00:01.000\nOne\n'
          '00:01.000 --> 00:02.000\nTwo\n'
          '7\n'
          '00:02.000 --> 00:03.000\nThree\n';
      expect(parser.parseVtt(vtt).valueOrNull!.cues.map((c) => c.text), [
        'One',
        'Two',
        'Three',
      ]);
      const srt =
          '1\n00:00:00,000 --> 00:00:01,000\nOne\n'
          '2\n00:00:01,000 --> 00:00:02,000\nTwo\n'
          '00:00:02,000 --> 00:00:03,000\n1984\n';
      expect(parser.parseSrt(srt).valueOrNull!.cues.map((c) => c.text), [
        'One',
        'Two',
        '1984',
      ]);
    });

    test('SRT keeps text separated from its timing by a blank line', () {
      const srt =
          '1\n00:00:00,000 --> 00:00:01,000\n\nOne\n\n'
          '2\n00:00:01,000 --> 00:00:02,000\n\n'
          '3\n00:00:02,000 --> 00:00:03,000\nThree\n';
      expect(parser.parseSrt(srt).valueOrNull!.cues.map((c) => c.text), [
        'One',
        'Three',
      ]);
    });

    test('keeps the first cue when nothing separates it from the header', () {
      for (final raw in [
        'WEBVTT\n$_timing\nFirst\n',
        'WEBVTT\nKind: captions\nintro\n$_timing\nFirst\n',
      ]) {
        expect(parser.parseVtt(raw).valueOrNull!.cues.single.text, 'First');
      }
    });
  });

  group('HTML transcripts', () {
    test('keep only the body and set cite and time apart', () {
      final text = parser
          .parseHtml(
            '<html><head><title>Page title</title></head><body>'
            '<cite>Alex:</cite><time>0:00</time><p>Hello</p>'
            '<cite>Sam</cite>: <time>0:05</time>Hi'
            '</body></html>',
          )
          .valueOrNull!
          .plainText;
      expect(text, 'Alex: 0:00\n\nHello\n\nSam: 0:05 Hi');
    });

    test('a title without a head tag stays out of the text', () {
      expect(
        parser
            .parseHtml('<title>Nope</title><p>Yes</p>')
            .valueOrNull!
            .plainText,
        'Yes',
      );
      expect(
        parser.parseHtml('<title>Nope</title>').failureOrNull,
        isA<ParseFailure>(),
      );
    });
  });

  group('format and language choice', () {
    test('a ref with no language beats a different language', () {
      const refs = [
        TranscriptRef(url: 'https://x/fr', type: 'text/vtt', language: 'fr'),
        TranscriptRef(url: 'https://x/none', type: 'text/vtt'),
      ];
      expect(
        selectPreferredTranscript(refs, preferredLanguage: 'en')?.url,
        'https://x/none',
      );
    });

    test('accepts MIME aliases and extension fallbacks', () {
      for (final (mime, url, format) in [
        ('text/json', null, TranscriptFormat.json),
        ('application/vtt', null, TranscriptFormat.vtt),
        ('text/x-subrip', null, TranscriptFormat.srt),
        ('application/x-srt', null, TranscriptFormat.srt),
        ('text/plain', 'https://x/t.srt', TranscriptFormat.srt),
        ('text/plain', 'https://x/t.VTT?a=1', TranscriptFormat.vtt),
        ('text/plain', 'https://x/t.json', TranscriptFormat.plainText),
        ('text/whatever', 'https://x/t.vtt', TranscriptFormat.vtt),
        ('application/xml', 'https://x/t.vtt', null),
      ]) {
        expect(classifyTranscriptFormat(mime, url: url), format, reason: mime);
      }
    });
  });

  group('activeCueIndexAt', () {
    TranscriptCue cue(int start, int? end) => TranscriptCue(
      start: Duration(seconds: start),
      end: end == null ? null : Duration(seconds: end),
      text: '$start',
    );
    int at(List<TranscriptCue> cues, int seconds) => Transcript(
      format: TranscriptFormat.vtt,
      cues: cues,
    ).activeCueIndexAt(Duration(seconds: seconds));

    test('falls back to an earlier cue that still covers the position', () {
      final cues = [cue(0, 10), cue(2, 3)];
      expect(at(cues, 2), 1);
      expect(at(cues, 5), 0);
      expect(at(cues, 10), -1);
    });

    test('returns the first of an equal-start group', () {
      final cues = [cue(0, 9), cue(1, 3), cue(1, 3), cue(1, 3)];
      expect(at(cues, 2), 1);
      expect(at(cues, 4), 0);
    });

    test('a cue without an end lasts until the next later start', () {
      final cues = [cue(0, null), cue(2, 3), cue(5, null), cue(5, null)];
      expect(at(cues, 1), 0);
      expect(at(cues, 4), -1);
      expect(at(cues, 99), 2);
    });

    test('matches a linear scan over overlapping cues', () {
      final cues = [
        for (var i = 0; i < 37; i++) cue(i ~/ 2, i ~/ 2 + (i * 7) % 11),
      ];
      for (var second = 0; second < 35; second++) {
        var expected = -1;
        for (var i = 0; i < cues.length; i++) {
          final covers =
              cues[i].start.inSeconds <= second &&
              cues[i].end!.inSeconds > second;
          if (covers &&
              (expected == -1 || cues[i].start > cues[expected].start)) {
            expected = i;
          }
        }
        expect(at(cues, second), expected, reason: 'at $second');
      }
    });

    test('stays fast when one long cue spans tens of thousands', () {
      final transcript = Transcript(
        format: TranscriptFormat.vtt,
        cues: [cue(0, 1000000), for (var i = 1; i < 50000; i++) cue(i, i)],
      );
      final sw = Stopwatch()..start();
      for (var i = 1; i < 50000; i++) {
        expect(transcript.activeCueIndexAt(Duration(seconds: i)), 0);
      }
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
    });
  });

  group('voice tags', () {
    test('hostile voice tags do not backtrack catastrophically', () {
      final sw = Stopwatch()..start();
      parser.parseVtt('WEBVTT\n\n$_timing\n<v${'.a' * 50000}\n');
      parser.parseVtt('WEBVTT\n\n$_timing\n<v${' ' * 50000}x\n');
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('splits several voices into one cue each', () {
      final cues = parser
          .parseVtt(
            'WEBVTT\n\n$_timing\n'
            '- <v Alex>Hi</v>\n- <v.loud Sam>Hello <i>there</i></v>\n',
          )
          .valueOrNull!
          .cues;
      expect(cues.map((c) => (c.speaker, c.text)), [
        ('Alex', 'Hi'),
        ('Sam', 'Hello there'),
      ]);
      expect(cues.map((c) => c.start).toSet(), {Duration.zero});
      expect(cues.map((c) => c.end).toSet(), {const Duration(seconds: 1)});
    });

    test('finds a voice tag that is not at the start', () {
      final cues = parser
          .parseVtt('WEBVTT\n\n$_timing\n(Music) <v Alex>Hi\n')
          .valueOrNull!
          .cues;
      expect(cues.map((c) => (c.speaker, c.text)), [
        (null, '(Music)'),
        ('Alex', 'Hi'),
      ]);
    });

    test('many unclosed voice tags stay fast', () {
      final sw = Stopwatch()..start();
      parser.parseVtt('WEBVTT\n\n$_timing\n${'<v a' * 100000}\n');
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('classes and multi-word names still parse', () {
      final cue = parser
          .parseVtt('WEBVTT\n\n$_timing\n<v.loud.first Mary Jane>Hi</v>\n')
          .valueOrNull!
          .cues
          .single;
      expect(cue.speaker, 'Mary Jane');
      expect(cue.text, 'Hi');
    });
  });
}

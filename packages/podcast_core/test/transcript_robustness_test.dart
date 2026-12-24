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

  group('voice tags', () {
    test('hostile voice tags do not backtrack catastrophically', () {
      final sw = Stopwatch()..start();
      parser.parseVtt('WEBVTT\n\n$_timing\n<v${'.a' * 50000}\n');
      parser.parseVtt('WEBVTT\n\n$_timing\n<v${' ' * 50000}x\n');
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

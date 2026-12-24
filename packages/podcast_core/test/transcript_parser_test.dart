import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

void main() {
  const parser = TranscriptParser();

  group('TranscriptRef.rel', () {
    test('json round trip preserves rel when present and omits when null', () {
      const withRel = TranscriptRef(
        url: 'https://example.com/t.vtt',
        type: 'text/vtt',
        language: 'en',
        rel: 'captions',
      );
      final encoded = withRel.toJson();
      expect(encoded['rel'], 'captions');
      expect(TranscriptRef.fromJson(encoded), withRel);
      expect(TranscriptRef.fromJson(encoded).hashCode, withRel.hashCode);

      const withoutRel = TranscriptRef(
        url: 'https://example.com/t.vtt',
        type: 'text/vtt',
      );
      expect(withoutRel.toJson().containsKey('rel'), isFalse);
      expect(TranscriptRef.fromJson(withoutRel.toJson()), withoutRel);
      expect(withRel, isNot(withoutRel));
    });

    test('FeedParser extracts podcast:transcript rel attribute', () {
      const xml = '''
<rss version="2.0" xmlns:podcast="https://podcastindex.org/namespace/1.0">
  <channel>
    <title>Show</title>
    <item>
      <guid>ep1</guid>
      <enclosure url="https://example.com/ep1.mp3" type="audio/mpeg" />
      <podcast:transcript
        url="https://example.com/ep1.vtt"
        type="text/vtt"
        language="en-US"
        rel="captions" />
    </item>
  </channel>
</rss>''';
      final result = const FeedParser().parse(
        xml,
        feedUrl: 'https://example.com/feed.xml',
      );
      final transcript = result.valueOrNull!.episodes.single.transcripts.single;
      expect(
        transcript,
        const TranscriptRef(
          url: 'https://example.com/ep1.vtt',
          type: 'text/vtt',
          language: 'en-US',
          rel: 'captions',
        ),
      );
    });
  });

  group('classifyTranscriptFormat', () {
    test('classifies supported MIME types and strips parameters', () {
      expect(
        classifyTranscriptFormat('application/json; charset=utf-8'),
        TranscriptFormat.json,
      );
      expect(
        classifyTranscriptFormat('  TEXT/VTT ; charset=UTF-8 '),
        TranscriptFormat.vtt,
      );
      expect(classifyTranscriptFormat('application/srt'), TranscriptFormat.srt);
      expect(
        classifyTranscriptFormat('application/x-subrip'),
        TranscriptFormat.srt,
      );
      expect(classifyTranscriptFormat('text/srt'), TranscriptFormat.srt);
      expect(classifyTranscriptFormat('text/html'), TranscriptFormat.html);
      expect(
        classifyTranscriptFormat('text/plain; charset=utf-8'),
        TranscriptFormat.plainText,
      );
      expect(classifyTranscriptFormat('application/pdf'), isNull);
    });

    test(
      'falls back to URL extension only when MIME is empty or octet-stream',
      () {
        expect(
          classifyTranscriptFormat('', url: 'https://x.test/a/b.JSON?sig=1'),
          TranscriptFormat.json,
        );
        expect(
          classifyTranscriptFormat(
            'application/octet-stream',
            url: 'https://x.test/t.vtt#top',
          ),
          TranscriptFormat.vtt,
        );
        expect(
          classifyTranscriptFormat('', url: 'https://x.test/t.srt'),
          TranscriptFormat.srt,
        );
        expect(
          classifyTranscriptFormat('', url: 'https://x.test/t.html'),
          TranscriptFormat.html,
        );
        expect(
          classifyTranscriptFormat('', url: 'https://x.test/t.htm'),
          TranscriptFormat.html,
        );
        expect(
          classifyTranscriptFormat('', url: 'https://x.test/t.txt'),
          TranscriptFormat.plainText,
        );
        expect(
          classifyTranscriptFormat(
            'application/xml',
            url: 'https://x.test/t.json',
          ),
          isNull,
        );
        expect(
          classifyTranscriptFormat('', url: 'https://x.test/no-ext'),
          isNull,
        );
      },
    );
  });

  group('ranking and selection', () {
    test(
      'ranks JSON > VTT > SRT > HTML > plainText and ignores unsupported',
      () {
        const refs = [
          TranscriptRef(url: 'https://x/t.txt', type: 'text/plain'),
          TranscriptRef(url: 'https://x/t.pdf', type: 'application/pdf'),
          TranscriptRef(url: 'https://x/t.html', type: 'text/html'),
          TranscriptRef(url: 'https://x/t.srt', type: 'application/x-subrip'),
          TranscriptRef(url: 'https://x/t.vtt', type: 'text/vtt'),
          TranscriptRef(url: 'https://x/t.json', type: 'application/json'),
        ];
        final ranked = rankTranscriptRefs(refs);
        expect(ranked.map((r) => r.type), [
          'application/json',
          'text/vtt',
          'application/x-subrip',
          'text/html',
          'text/plain',
        ]);
        expect(selectPreferredTranscript(refs)?.type, 'application/json');
        expect(
          selectPreferredTranscript(const [
            TranscriptRef(url: 'https://x/t.pdf', type: 'application/pdf'),
          ]),
          isNull,
        );
      },
    );

    test('prioritizes exact language > primary subtag > other/unspecified', () {
      const refs = [
        TranscriptRef(
          url: 'https://x/fr.json',
          type: 'application/json',
          language: 'fr',
        ),
        TranscriptRef(url: 'https://x/none.json', type: 'application/json'),
        TranscriptRef(
          url: 'https://x/en.srt',
          type: 'application/srt',
          language: 'en',
        ),
        TranscriptRef(
          url: 'https://x/en-gb.json',
          type: 'application/json',
          language: 'en-GB',
        ),
        TranscriptRef(
          url: 'https://x/en-us.vtt',
          type: 'text/vtt',
          language: 'en-us',
        ),
        TranscriptRef(
          url: 'https://x/en-us.html',
          type: 'text/html',
          language: 'EN-US',
        ),
      ];
      final ranked = rankTranscriptRefs(refs, preferredLanguage: 'en-US');
      expect(ranked.map((r) => r.url), [
        'https://x/en-us.vtt',
        'https://x/en-us.html',
        'https://x/en-gb.json',
        'https://x/en.srt',
        'https://x/fr.json',
        'https://x/none.json',
      ]);
    });

    test('preserves feed order on ties', () {
      const refs = [
        TranscriptRef(url: 'https://x/first.json', type: 'application/json'),
        TranscriptRef(url: 'https://x/second.json', type: 'application/json'),
      ];
      expect(rankTranscriptRefs(refs).map((r) => r.url), [
        'https://x/first.json',
        'https://x/second.json',
      ]);
    });

    test('selects JSON first from podcastindex_2_0.xml fixture', () {
      final parsed = const FeedParser().parse(
        fixture('podcastindex_2_0.xml'),
        feedUrl: 'https://rss.buzzsprout.com/1.rss',
      );
      final refs = parsed.valueOrNull!.episodes.first.transcripts;
      final selected = selectPreferredTranscript(refs);
      expect(selected?.type, 'application/json');
      expect(selected?.url, endsWith('/transcript.json'));
    });
  });

  group('TranscriptParser.parseJson', () {
    test('parses Podcasting 2.0 fixture', () {
      final result = parser.parseJson(
        fixture('transcript_sample.json'),
        language: 'en',
      );
      final transcript = result.valueOrNull!;
      expect(transcript.format, TranscriptFormat.json);
      expect(transcript.language, 'en');
      expect(transcript.isTimed, isTrue);
      expect(transcript.isEmpty, isFalse);
      expect(transcript.cues, hasLength(3));
      expect(
        transcript.cues[0],
        const TranscriptCue(
          start: Duration.zero,
          end: Duration(milliseconds: 4250),
          text: 'Welcome back to the show.',
          speaker: 'Alex',
        ),
      );
      expect(transcript.cues[2].speaker, isNull);
      expect(transcript.cues[2].end, isNull);
    });

    test(
      'strips BOM, skips malformed/blank entries, stably sorts, and caps',
      () {
        const raw =
            '\uFEFF{'
            '"version":"1.0.0",'
            '"segments":['
            '  "not-an-object",'
            '  {"startTime": 5.0, "endTime": 6.0, "body": "first-at-5"},'
            '  {"startTime": 5.0, "endTime": 6.5, "body": "second-at-5"},'
            '  {"startTime": 2.0, "endTime": 1.0, "body": "reversed-end"},'
            '  {"startTime": 3.0, "body": "   "},'
            '  {"startTime": -1.0, "body": "negative"},'
            '  {"body": "missing-start"},'
            '  {"startTime": 1.0, "body": "earliest", "speaker": "  Sam  "}'
            ']'
            '}';
        final t = parser.parseJson(raw).valueOrNull!;
        expect(t.cues.map((c) => c.text), [
          'earliest',
          'reversed-end',
          'first-at-5',
          'second-at-5',
        ]);
        expect(t.cues[0].speaker, 'Sam');
        expect(t.cues[1].end, isNull);

        final tooMany = jsonEncode({
          'version': '1.0.0',
          'segments': [
            for (var i = 0; i < TranscriptParser.maxCues + 5; i++)
              {'startTime': i, 'body': 'cue $i'},
          ],
        });
        final capped = parser.parseJson(tooMany).valueOrNull!;
        expect(capped.cues, hasLength(TranscriptParser.maxCues));
      },
    );

    test('returns ParseFailure for invalid JSON or shape', () {
      expect(parser.parseJson('{bad').failureOrNull, isA<ParseFailure>());
      expect(parser.parseJson('[]').failureOrNull, isA<ParseFailure>());
      expect(
        parser.parseJson('{"version":"1.0.0"}').failureOrNull,
        isA<ParseFailure>(),
      );
      expect(
        parser.parseJson('{"segments":"nope"}').failureOrNull,
        isA<ParseFailure>(),
      );
    });
  });

  group('TranscriptParser.parseVtt', () {
    test(
      'parses fixture with BOM, metadata blocks, speakers, and entities',
      () {
        final transcript = parser
            .parse(
              fixture('transcript_sample.vtt'),
              format: TranscriptFormat.vtt,
              language: 'en',
            )
            .valueOrNull!;
        expect(transcript.format, TranscriptFormat.vtt);
        expect(transcript.cues, hasLength(3));
        expect(
          transcript.cues[0],
          const TranscriptCue(
            start: Duration(milliseconds: 500),
            end: Duration(milliseconds: 3250),
            text: 'Hello & welcome\nto "PodCast" \'today\'.',
            speaker: 'Alex',
          ),
        );
        expect(
          transcript.cues[1],
          const TranscriptCue(
            start: Duration(
              hours: 1,
              minutes: 2,
              seconds: 3,
              milliseconds: 400,
            ),
            end: Duration(hours: 1, minutes: 2, seconds: 7, milliseconds: 900),
            text: 'Second line with <brackets> and "quotes".\nContinued here.',
            speaker: 'Jordan',
          ),
        );
        expect(
          transcript.cues[2].text,
          'Cue id starting with NOTE should be kept.',
        );
        expect(transcript.cues[2].speaker, isNull);
      },
    );

    test(
      'tolerates comma decimal, unsorted cues, and rejects missing header',
      () {
        const raw =
            'WEBVTT\n\n'
            '00:05,000 --> 00:07,250\n'
            'Later\n\n'
            '00:01,500 --> 00:02,000\n'
            'Earlier\n';
        final t = parser.parseVtt(raw).valueOrNull!;
        expect(t.cues.map((c) => c.text), ['Earlier', 'Later']);
        expect(t.cues.first.start, const Duration(milliseconds: 1500));

        expect(
          parser.parseVtt('00:00.000 --> 00:01.000\nNope').failureOrNull,
          isA<ParseFailure>(),
        );
        expect(parser.parseVtt('').failureOrNull, isA<ParseFailure>());
        expect(
          parser
              .parseVtt('WEBVTTX\n\n00:00.000 --> 00:01.000\nHi')
              .failureOrNull,
          isA<ParseFailure>(),
        );
      },
    );
  });

  group('TranscriptParser.parseSrt', () {
    test('parses CRLF line endings', () {
      const raw =
          '1\r\n00:00:01,000 --> 00:00:02,000\r\nOne\r\nTwo\r\n\r\n'
          '2\r\n00:00:03,000 --> 00:00:04,000\r\nThree\r\n';
      final cues = parser.parseSrt(raw).valueOrNull!.cues;
      expect(cues.map((c) => c.text), ['One\nTwo', 'Three']);
    });

    test('parses fixture with tags, entities, and multi-line cues', () {
      final transcript = parser
          .parseSrt(fixture('transcript_sample.srt'))
          .valueOrNull!;
      expect(transcript.format, TranscriptFormat.srt);
      expect(transcript.cues, hasLength(3));
      expect(
        transcript.cues[0],
        const TranscriptCue(
          start: Duration(seconds: 1),
          end: Duration(milliseconds: 4500),
          text: 'Welcome back & thanks!\nLine two of cue one.',
        ),
      );
      expect(transcript.cues[1].text, "Podcasting 2.0 'SRT' test");
      expect(
        transcript.cues[2].end,
        const Duration(hours: 1, seconds: 3, milliseconds: 125),
      );
    });

    test(
      'handles missing sequence numbers, unsorted cues, and invalid input',
      () {
        const raw =
            '\uFEFF00:10,000 --> 00:12,000\nSecond\n\n'
            '00:02,000 --> 00:04,000\nFirst\n';
        final t = parser.parseSrt(raw).valueOrNull!;
        expect(t.cues.map((c) => c.text), ['First', 'Second']);
        expect(
          parser.parseSrt('not an srt file').failureOrNull,
          isA<ParseFailure>(),
        );
        expect(parser.parseSrt('   ').failureOrNull, isA<ParseFailure>());
      },
    );
  });

  group('TranscriptParser.parseHtml & parsePlainText', () {
    test(
      'parseHtml strips script/style, decodes entities, preserves blocks',
      () {
        final t = parser
            .parseHtml(fixture('transcript_sample.html'), language: 'en')
            .valueOrNull!;
        expect(t.format, TranscriptFormat.html);
        expect(t.isTimed, isFalse);
        expect(t.language, 'en');
        expect(t.plainText, isNot(contains('ignore me')));
        expect(t.plainText, isNot(contains('color: #111')));
        expect(t.plainText, contains('Alex: Welcome & thanks for listening.'));
        expect(t.plainText, contains('\nJordan: Happy to be here'));
        expect(
          t.plainText,
          contains('Second paragraph with "quotes" and <tags>.'),
        );

        expect(
          parser.parseHtml('<script>x()</script>   ').failureOrNull,
          isA<ParseFailure>(),
        );
      },
    );

    test('parsePlainText normalizes newlines, strips BOM, and caps length', () {
      final t = parser
          .parsePlainText('\uFEFFLine 1\r\nLine 2\rLine 3  ')
          .valueOrNull!;
      expect(t.format, TranscriptFormat.plainText);
      expect(t.plainText, 'Line 1\nLine 2\nLine 3');

      final huge = 'a' * (TranscriptParser.maxPlainTextLength + 100);
      expect(
        parser.parsePlainText(huge).valueOrNull!.plainText!.length,
        TranscriptParser.maxPlainTextLength,
      );
      expect(
        parser.parsePlainText('\uFEFF  \r\n ').failureOrNull,
        isA<ParseFailure>(),
      );
    });

    test('parseHtml caps length at maxPlainTextLength', () {
      final huge = '<p>${'b' * (TranscriptParser.maxPlainTextLength + 50)}</p>';
      expect(
        parser.parseHtml(huge).valueOrNull!.plainText!.length,
        TranscriptParser.maxPlainTextLength,
      );
    });
  });

  group('TranscriptCue serialization & Transcript binary/text search', () {
    test('TranscriptCue copyWith, equality, and json round trip', () {
      const cue = TranscriptCue(
        start: Duration(milliseconds: 1200),
        end: Duration(milliseconds: 3400),
        text: 'Hello',
        speaker: 'Host',
      );
      expect(TranscriptCue.fromJson(cue.toJson()), cue);
      expect(TranscriptCue.fromJson(cue.toJson()).hashCode, cue.hashCode);
      expect(cue.copyWith(text: 'Updated').text, 'Updated');
      expect(cue.copyWith(text: 'Updated'), isNot(cue));
    });

    test('activeCueIndexAt & activeCueAt handle all boundary cases', () {
      const empty = Transcript(format: TranscriptFormat.vtt);
      expect(empty.activeCueIndexAt(Duration.zero), -1);
      expect(empty.activeCueAt(Duration.zero), isNull);

      const t = Transcript(
        format: TranscriptFormat.json,
        cues: [
          TranscriptCue(
            start: Duration(seconds: 2),
            end: Duration(seconds: 5),
            text: 'A',
          ),
          TranscriptCue(
            start: Duration(seconds: 7),
            end: Duration(seconds: 10),
            text: 'B',
          ),
          TranscriptCue(start: Duration(seconds: 12), text: 'C'),
        ],
      );
      expect(t.activeCueIndexAt(const Duration(seconds: 1)), -1);
      expect(t.activeCueIndexAt(const Duration(seconds: 2)), 0);
      expect(t.activeCueIndexAt(const Duration(seconds: 3)), 0);
      expect(t.activeCueIndexAt(const Duration(seconds: 5)), -1);
      expect(t.activeCueIndexAt(const Duration(seconds: 6)), -1);
      expect(t.activeCueIndexAt(const Duration(seconds: 7)), 1);
      expect(t.activeCueAt(const Duration(seconds: 9))?.text, 'B');
      expect(t.activeCueIndexAt(const Duration(seconds: 10)), -1);
      expect(t.activeCueIndexAt(const Duration(seconds: 12)), 2);
      expect(t.activeCueIndexAt(const Duration(hours: 1)), 2);
    });

    test('activeCueIndexAt works accurately and quickly on 10,000 cues', () {
      final cues = [
        for (var i = 0; i < 10000; i++)
          TranscriptCue(
            start: Duration(seconds: i * 2),
            end: Duration(seconds: i * 2 + 1),
            text: 'Cue $i',
          ),
      ];
      final t = Transcript(format: TranscriptFormat.json, cues: cues);
      final sw = Stopwatch()..start();
      for (var i = 0; i < 10000; i++) {
        expect(t.activeCueIndexAt(Duration(seconds: i * 2)), i);
        expect(t.activeCueIndexAt(Duration(seconds: i * 2 + 1)), -1);
      }
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });

    test('searchCueIndices matches text and speaker case-insensitively', () {
      const t = Transcript(
        format: TranscriptFormat.json,
        cues: [
          TranscriptCue(
            start: Duration.zero,
            text: 'Welcome to the show',
            speaker: 'Alice',
          ),
          TranscriptCue(
            start: Duration(seconds: 5),
            text: 'Alice mentioned Flutter',
            speaker: 'Bob',
          ),
          TranscriptCue(start: Duration(seconds: 10), text: 'Goodbye everyone'),
        ],
      );
      expect(t.searchCueIndices('   '), isEmpty);
      expect(t.searchCueIndices('ALICE'), [0, 1]);
      expect(t.searchCueIndices('flutter'), [1]);
      expect(t.searchCueIndices('bob'), [1]);
      expect(t.searchCueIndices('missing'), isEmpty);
    });

    test('searchPlainText returns non-overlapping case-insensitive spans', () {
      const t = Transcript(
        format: TranscriptFormat.plainText,
        plainText: 'AAAA Test aaaa test',
      );
      expect(t.searchPlainText(''), isEmpty);
      expect(t.searchPlainText('   '), isEmpty);
      expect(t.searchPlainText('aa'), [
        (start: 0, end: 2),
        (start: 2, end: 4),
        (start: 10, end: 12),
        (start: 12, end: 14),
      ]);
      expect(t.searchPlainText('test'), [
        (start: 5, end: 9),
        (start: 15, end: 19),
      ]);
    });
  });

  group('TranscriptClient', () {
    test('fetchRef downloads and parses a valid transcript', () async {
      final client = TranscriptClient(
        MockClient(
          (_) async => http.Response(fixture('transcript_sample.json'), 200),
        ),
      );
      final result = await client.fetchRef(
        const TranscriptRef(
          url: 'https://example.com/t.json',
          type: 'application/json',
          language: 'en',
        ),
      );
      final t = result.valueOrNull!;
      expect(t.format, TranscriptFormat.json);
      expect(t.cues, hasLength(3));
    });

    test('fetchPreferred falls back from failing JSON to VTT', () async {
      final requested = <Uri>[];
      final client = TranscriptClient(
        MockClient((req) async {
          requested.add(req.url);
          if (req.url.path.endsWith('.json')) {
            return http.Response('error', 500);
          }
          return http.Response.bytes(
            utf8.encode(fixture('transcript_sample.vtt')),
            200,
          );
        }),
      );
      final result = await client.fetchPreferred(const [
        TranscriptRef(url: 'https://example.com/t.vtt', type: 'text/vtt'),
        TranscriptRef(
          url: 'https://example.com/t.json',
          type: 'application/json',
        ),
      ]);
      expect(requested.map((u) => u.path), ['/t.json', '/t.vtt']);
      expect(result.valueOrNull!.format, TranscriptFormat.vtt);
    });

    test('fetchPreferred falls back when JSON body is invalid', () async {
      final requested = <Uri>[];
      final client = TranscriptClient(
        MockClient((req) async {
          requested.add(req.url);
          if (req.url.path.endsWith('.json')) {
            return http.Response('{not json', 200);
          }
          return http.Response.bytes(
            utf8.encode(fixture('transcript_sample.srt')),
            200,
          );
        }),
      );
      final result = await client.fetchPreferred(const [
        TranscriptRef(
          url: 'https://example.com/t.json',
          type: 'application/json',
        ),
        TranscriptRef(
          url: 'https://example.com/t.srt',
          type: 'application/x-subrip',
        ),
      ]);
      expect(requested.map((u) => u.path), ['/t.json', '/t.srt']);
      expect(result.valueOrNull!.format, TranscriptFormat.srt);
    });

    test('fetchRef maps 404, oversized response, and unsafe URL', () async {
      final notFoundClient = TranscriptClient(
        MockClient((_) async => http.Response('missing', 404)),
      );
      final notFound = await notFoundClient.fetchRef(
        const TranscriptRef(url: 'https://example.com/t.vtt', type: 'text/vtt'),
      );
      expect(notFound.failureOrNull, isA<HttpStatusFailure>());
      expect((notFound.failureOrNull! as HttpStatusFailure).statusCode, 404);

      final smallClient = TranscriptClient(
        MockClient((_) async => http.Response('0123456789', 200)),
        maxBytes: 4,
      );
      final tooLarge = await smallClient.fetchRef(
        const TranscriptRef(
          url: 'https://example.com/t.txt',
          type: 'text/plain',
        ),
      );
      expect(tooLarge.failureOrNull, isA<ResponseTooLargeFailure>());

      final unsafe = await smallClient.fetchRef(
        const TranscriptRef(url: 'file:///etc/passwd', type: 'text/plain'),
      );
      expect(unsafe.failureOrNull, isA<ParseFailure>());
    });

    test(
      'fetchPreferred returns NotFoundFailure when no supported refs',
      () async {
        final client = TranscriptClient(
          MockClient((_) async => fail('Should not hit network')),
        );
        final empty = await client.fetchPreferred(const []);
        expect(empty.failureOrNull, isA<NotFoundFailure>());

        final unsupported = await client.fetchPreferred(const [
          TranscriptRef(
            url: 'https://example.com/t.pdf',
            type: 'application/pdf',
          ),
        ]);
        expect(unsupported.failureOrNull, isA<NotFoundFailure>());
      },
    );

    test(
      'fetchPreferred returns last failure when all candidates fail',
      () async {
        final client = TranscriptClient(
          MockClient((req) async {
            if (req.url.path.endsWith('.json')) {
              return http.Response('server down', 500);
            }
            return http.Response('missing', 404);
          }),
        );
        final result = await client.fetchPreferred(const [
          TranscriptRef(
            url: 'https://example.com/t.json',
            type: 'application/json',
          ),
          TranscriptRef(url: 'https://example.com/t.vtt', type: 'text/vtt'),
        ]);
        final failure = result.failureOrNull;
        expect(failure, isA<HttpStatusFailure>());
        expect((failure! as HttpStatusFailure).statusCode, 404);
      },
    );
  });
}

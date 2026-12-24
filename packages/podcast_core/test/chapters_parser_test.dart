import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

ChaptersClient clientReturning(
  String body, {
  int status = 200,
  List<http.Request>? requests,
  int maxBytes = BodyLimits.apiBytes,
  Duration timeout = const Duration(seconds: 15),
}) {
  return ChaptersClient(
    MockClient((req) async {
      requests?.add(req);
      return http.Response(body, status);
    }),
    maxBytes: maxBytes,
    timeout: timeout,
  );
}

final class FakeChaptersApi implements ChaptersApi {
  @override
  Future<Result<ChapterList>> fetch(String url) async =>
      Ok(ChapterList(chapters: const []));
}

void main() {
  const parser = ChaptersParser();

  group('Chapter model', () {
    test('defaults keep backwards compatibility', () {
      const c = Chapter(start: Duration(seconds: 10), title: 'Intro');
      expect(c.end, isNull);
      expect(c.url, isNull);
      expect(c.imageUrl, isNull);
      expect(c.toc, isTrue);
      expect(c.toString(), 'Chapter(0:00:10.000000, Intro)');
    });

    test('equality, hashCode, copyWith and toString', () {
      const a = Chapter(
        start: Duration(seconds: 5),
        end: Duration(seconds: 15),
        title: 'Sponsor',
        url: 'https://example.com',
        imageUrl: 'https://example.com/img.png',
        toc: false,
      );
      const b = Chapter(
        start: Duration(seconds: 5),
        end: Duration(seconds: 15),
        title: 'Sponsor',
        url: 'https://example.com',
        imageUrl: 'https://example.com/img.png',
        toc: false,
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.copyWith(toc: true), isNot(a));
      expect(a.copyWith(end: const Duration(seconds: 20)), isNot(a));
      expect(
        a.toString(),
        'Chapter(0:00:05.000000..0:00:15.000000, Sponsor, toc: false)',
      );
    });

    test('toJson / fromJson round-trip uses milliseconds', () {
      const full = Chapter(
        start: Duration(milliseconds: 12345),
        end: Duration(milliseconds: 67890),
        title: 'Topic',
        url: 'https://example.com/topic',
        imageUrl: 'https://cdn.example.com/topic.png',
        toc: false,
      );
      final encoded = full.toJson();
      expect(encoded['startMs'], 12345);
      expect(encoded['endMs'], 67890);
      expect(encoded['toc'], isFalse);
      expect(Chapter.fromJson(encoded), full);

      const minimal = Chapter(start: Duration.zero, title: 'Start');
      expect(Chapter.fromJson(minimal.toJson()), minimal);
      expect(
        Chapter.fromJson({'startMs': 0}),
        const Chapter(start: Duration.zero, title: ''),
      );
      expect(Chapter.fromJson({'startMs': 5000, 'endMs': 2000}).end, isNull);
      expect(
        () => Chapter.fromJson({'title': 'missing start'}),
        throwsFormatException,
      );
      expect(() => Chapter.fromJson({'startMs': -1}), throwsFormatException);
    });
  });

  group('ChaptersParser.parseJson', () {
    test('parses spec fixture with sorting, filtering and URL sanitization', () {
      final result = parser.parseJson(fixture('chapters_spec.json'));
      final list = result.valueOrNull!;

      expect(list.version, '1.2.0');
      expect(list.author, 'Jane Host');
      expect(list.title, 'Episode 42: Deep Dive');
      expect(list.podcastName, 'Example Pod');
      expect(list.chapters, hasLength(4));
      expect(list.tocChapters, hasLength(3));

      final c0 = list.chapters[0];
      expect(c0.start, Duration.zero);
      expect(c0.end, const Duration(seconds: 60));
      expect(c0.title, 'Intro');
      expect(c0.imageUrl, 'https://cdn.example.com/intro.jpg');
      expect(c0.url, isNull); // javascript: stripped
      expect(c0.toc, isTrue);

      final c1 = list.chapters[1];
      expect(c1.start, const Duration(seconds: 60));
      expect(c1.end, const Duration(seconds: 90));
      expect(c1.title, 'Hidden Sponsor Image');
      expect(c1.imageUrl, isNull); // file: stripped
      expect(c1.url, 'http://sponsor.example.com/deal');
      expect(c1.toc, isFalse);

      final c2 = list.chapters[2];
      expect(c2.start, const Duration(milliseconds: 120500));
      expect(c2.end, isNull);
      expect(c2.title, 'Main Topic');
      expect(c2.imageUrl, 'https://cdn.example.com/topic.png'); // upgraded
      expect(c2.url, 'https://example.com/topic');
      expect(c2.toc, isTrue);

      final c3 = list.chapters[3];
      expect(c3.start, const Duration(seconds: 300));
      expect(c3.end, isNull); // endTime < startTime ignored
      expect(c3.title, 'Bad End Time Ignored');
      expect(c3.url, 'https://example.com/outro');

      // toc: false chapter is excluded from tocChapters but active in chapterAt
      expect(list.tocChapters.map((c) => c.title), [
        'Intro',
        'Main Topic',
        'Bad End Time Ignored',
      ]);
      expect(list.chapterAt(const Duration(seconds: 75)), c1);
      // Gap between end (90s) and next start (120.5s) returns null
      expect(list.chapterAt(const Duration(seconds: 100)), isNull);
    });

    test('strips BOM and leading whitespace', () {
      const raw = '\uFEFF  \n{"version":"1.2.0","chapters":[]}';
      final list = parser.parseJson(raw).valueOrNull!;
      expect(list.version, '1.2.0');
      expect(list.chapters, isEmpty);
    });

    test('skips non-map and invalid startTime entries', () {
      final raw = jsonEncode({
        'chapters': [
          'not-a-map',
          null,
          {'title': 'missing start'},
          {'startTime': -5, 'title': 'negative'},
          {'startTime': 'ten', 'title': 'not a number'},
          {'startTime': '-5', 'title': 'negative string'},
          {'startTime': 'NaN', 'title': 'nan string'},
          {'startTime': 'Infinity', 'title': 'infinite string'},
          {'startTime': '18446744073709552', 'title': 'huge string'},
          {'startTime': true, 'title': 'boolean'},
          {'startTime': 1e308, 'title': 'overflow'},
          {'startTime': 12}, // missing title defaults to ''
          {'startTime': 25, 'title': 42, 'toc': 'no'},
        ],
      });
      final list = parser.parseJson(raw).valueOrNull!;
      expect(list.chapters, [
        const Chapter(start: Duration(seconds: 12), title: ''),
        const Chapter(start: Duration(seconds: 25), title: ''),
      ]);
    });

    test('drops times that would wrap when converted to milliseconds', () {
      // 18446744073709552 * 1000 wraps a 64-bit int to 384.
      const raw =
          '{"chapters": ['
          '{"startTime": 18446744073709552, "title": "wraps"},'
          '{"startTime": 3153600001, "title": "over the cap"},'
          '{"startTime": 1, "endTime": 18446744073709552, "title": "end"}'
          ']}';
      expect(parser.parseJson(raw).valueOrNull!.chapters, const [
        Chapter(start: Duration(seconds: 1), title: 'end'),
      ]);
    });

    test('accepts numeric strings for startTime and endTime', () {
      const raw =
          '{"chapters": ['
          '{"startTime": "60", "endTime": "60.5", "title": "quoted"}'
          ']}';
      expect(parser.parseJson(raw).valueOrNull!.chapters, const [
        Chapter(
          start: Duration(seconds: 60),
          end: Duration(milliseconds: 60500),
          title: 'quoted',
        ),
      ]);
    });

    test('treats an endTime equal to startTime as unset', () {
      const raw =
          '{"chapters": [{"startTime": 10, "endTime": 10, "title": "A"}]}';
      final list = parser.parseJson(raw).valueOrNull!;
      expect(list.chapters.single.end, isNull);
      expect(list.chapterAt(const Duration(seconds: 10))?.title, 'A');
      expect(Chapter.fromJson({'startMs': 5000, 'endMs': 5000}).end, isNull);
    });

    test('rejects invalid JSON, non-object root and missing chapters list', () {
      expect(parser.parseJson('not json').failureOrNull, isA<ParseFailure>());
      expect(parser.parseJson('').failureOrNull, isA<ParseFailure>());
      expect(parser.parseJson('[]').failureOrNull, isA<ParseFailure>());
      expect(parser.parseJson('42').failureOrNull, isA<ParseFailure>());
      expect(parser.parseJson('{}').failureOrNull, isA<ParseFailure>());
      expect(
        parser.parseJson('{"chapters": "nope"}').failureOrNull,
        isA<ParseFailure>(),
      );
    });

    test('caps chapter count and title length', () {
      final raw = jsonEncode({
        'title': 'a' * 900,
        'chapters': [
          for (var i = 0; i < ChaptersParser.maxChapters + 25; i++)
            {'startTime': i, 'title': 't' * 900},
        ],
      });
      final list = parser.parseJson(raw).valueOrNull!;
      expect(list.chapters, hasLength(ChaptersParser.maxChapters));
      expect(list.title!.length, ChaptersParser.maxTitleLength);
      expect(list.chapters.first.title.length, ChaptersParser.maxTitleLength);
    });
  });

  group('ChapterList lookup & navigation', () {
    test('chapterAt edge cases', () {
      final empty = ChapterList(chapters: const []);
      expect(empty.chapterAt(Duration.zero), isNull);

      final list = ChapterList(
        chapters: const [
          Chapter(
            start: Duration(seconds: 10),
            end: Duration(seconds: 20),
            title: 'A',
          ),
          Chapter(start: Duration(seconds: 30), title: 'B'),
          Chapter(start: Duration(seconds: 30), title: 'C'),
          Chapter(start: Duration(seconds: 50), title: 'D'),
        ],
      );

      expect(list.chapterAt(Duration.zero), isNull);
      expect(list.chapterAt(const Duration(seconds: 9)), isNull);
      expect(list.chapterAt(const Duration(seconds: 10))?.title, 'A');
      expect(list.chapterAt(const Duration(seconds: 19))?.title, 'A');
      expect(list.chapterAt(const Duration(seconds: 20)), isNull); // end bound
      expect(list.chapterAt(const Duration(seconds: 25)), isNull); // gap
      expect(
        list.chapterAt(const Duration(seconds: 30))?.title,
        'C',
      ); // rightmost
      expect(list.chapterAt(const Duration(seconds: 40))?.title, 'C');
      expect(list.chapterAt(const Duration(minutes: 99))?.title, 'D');
    });

    test('chapterAt returns to the enclosing chapter after a marker ends', () {
      final list = ChapterList(
        chapters: const [
          Chapter(
            start: Duration.zero,
            end: Duration(seconds: 600),
            title: 'Main',
          ),
          Chapter(
            start: Duration(seconds: 60),
            end: Duration(seconds: 90),
            title: 'Marker',
            toc: false,
          ),
          Chapter(start: Duration(seconds: 600), title: 'Next'),
        ],
      );
      expect(list.chapterAt(const Duration(seconds: 75))?.title, 'Marker');
      expect(list.chapterAt(const Duration(seconds: 90))?.title, 'Main');
      expect(list.chapterAt(const Duration(seconds: 100))?.title, 'Main');
      expect(list.chapterAt(const Duration(seconds: 600))?.title, 'Next');
    });

    test('chapterAt returns to an open-ended chapter after silent markers', () {
      Chapter at(int start, String title, {int? end, bool toc = true}) =>
          Chapter(
            start: Duration(seconds: start),
            end: end == null ? null : Duration(seconds: end),
            title: title,
            toc: toc,
          );
      final list = ChapterList(
        chapters: [
          at(0, 'Main'),
          at(60, 'Marker 1', end: 90, toc: false),
          at(120, 'Marker 2', end: 150, toc: false),
          at(200, 'Visible', end: 210),
          at(220, 'Marker 3', end: 230, toc: false),
        ],
      );
      String? title(int s) => list.chapterAt(Duration(seconds: s))?.title;
      expect(title(75), 'Marker 1');
      expect(title(100), 'Main');
      expect(title(160), 'Main');
      // A visible chapter does end it.
      expect(title(215), isNull);
      expect(title(240), isNull);
    });

    test('chapterAt with tocOnly skips the active silent chapter', () {
      final list = ChapterList(
        chapters: const [
          Chapter(start: Duration.zero, title: 'Main'),
          Chapter(start: Duration(seconds: 60), title: 'Silent', toc: false),
        ],
      );
      const position = Duration(seconds: 75);
      expect(list.chapterAt(position)?.title, 'Silent');
      expect(list.chapterAt(position, tocOnly: true)?.title, 'Main');
    });

    test('sorts stably across duplicate timestamps in large lists', () {
      final raw = [
        for (var i = 0; i < 60; i++)
          Chapter(
            start: Duration(seconds: (59 - i) ~/ 3),
            title: 'item-$i',
          ),
      ];
      final list = ChapterList(chapters: raw);
      for (var i = 1; i < list.chapters.length; i++) {
        final prev = list.chapters[i - 1];
        final curr = list.chapters[i];
        expect(curr.start >= prev.start, isTrue);
        if (curr.start == prev.start) {
          final prevIdx = int.parse(prev.title.split('-').last);
          final currIdx = int.parse(curr.title.split('-').last);
          expect(currIdx, greaterThan(prevIdx));
        }
      }
    });

    test('2000-chapter binary search matches linear scan', () {
      final chapters = [
        for (var i = 0; i < ChaptersParser.maxChapters; i++)
          Chapter(
            start: Duration(seconds: i * 10),
            end: i.isEven ? Duration(seconds: i * 10 + 8) : null,
            title: 'Ch $i',
          ),
      ];
      final list = ChapterList(chapters: chapters);

      Chapter? linearAt(Duration pos) {
        Chapter? match;
        for (final c in chapters) {
          if (c.start <= pos) {
            match = c;
          } else {
            break;
          }
        }
        if (match == null) return null;
        if (match.end != null && pos >= match.end!) return null;
        return match;
      }

      for (var sec = -1; sec <= 20010; sec += 9) {
        final pos = Duration(seconds: sec);
        expect(list.chapterAt(pos), linearAt(pos), reason: 'at ${sec}s');
      }
      expect(list.chapterAt(const Duration(seconds: 0)), chapters[0]);
      expect(list.chapterAt(const Duration(seconds: 8)), isNull);
      expect(list.chapterAt(const Duration(seconds: 19999)), chapters[1999]);
    });

    test('nextChapter and previousChapter respect tocOnly and threshold', () {
      final list = ChapterList(
        chapters: const [
          Chapter(
            start: Duration(seconds: 10),
            end: Duration(seconds: 30),
            title: 'One',
          ),
          Chapter(start: Duration(seconds: 20), title: 'Hidden', toc: false),
          Chapter(start: Duration(seconds: 40), title: 'Two'),
        ],
      );

      // nextChapter
      expect(list.nextChapter(Duration.zero)?.title, 'One');
      expect(list.nextChapter(const Duration(seconds: 10))?.title, 'Two');
      expect(
        list.nextChapter(const Duration(seconds: 10), tocOnly: false)?.title,
        'Hidden',
      );
      expect(list.nextChapter(const Duration(seconds: 40)), isNull);

      // previousChapter
      expect(list.previousChapter(Duration.zero), isNull);
      expect(list.previousChapter(const Duration(seconds: 12)), isNull);
      expect(list.previousChapter(const Duration(seconds: 13)), isNull);
      expect(list.previousChapter(const Duration(seconds: 14))?.title, 'One');
      // At 25s with tocOnly: true, current toc chapter is One (10..30)
      expect(list.previousChapter(const Duration(seconds: 25))?.title, 'One');
      // At 25s with tocOnly: false, current chapter is Hidden (20..), 5s > 3s
      expect(
        list
            .previousChapter(const Duration(seconds: 25), tocOnly: false)
            ?.title,
        'Hidden',
      );
      // At 22s with tocOnly: false, 2s <= 3s -> jumps back to One
      expect(
        list
            .previousChapter(const Duration(seconds: 22), tocOnly: false)
            ?.title,
        'One',
      );
      // In gap after One (35s) with tocOnly: true -> returns One
      expect(list.previousChapter(const Duration(seconds: 35))?.title, 'One');
      // Custom threshold on Two (start 40s)
      expect(
        list
            .previousChapter(
              const Duration(seconds: 45),
              restartThreshold: const Duration(seconds: 10),
            )
            ?.title,
        'One',
      );
    });

    test('previousChapter steps back past duplicate start times', () {
      final list = ChapterList(
        chapters: const [
          Chapter(start: Duration.zero, title: 'A'),
          Chapter(start: Duration(seconds: 30), title: 'B'),
          Chapter(start: Duration(seconds: 30), title: 'C'),
        ],
      );
      expect(list.previousChapter(const Duration(seconds: 30))?.title, 'A');
      expect(list.previousChapter(const Duration(seconds: 32))?.title, 'A');
      expect(list.previousChapter(const Duration(seconds: 40))?.title, 'C');

      final atZero = ChapterList(
        chapters: const [
          Chapter(start: Duration.zero, title: 'A'),
          Chapter(start: Duration.zero, title: 'B'),
        ],
      );
      expect(atZero.previousChapter(Duration.zero), isNull);
    });

    test('ChapterList equality, hashCode and toString', () {
      final a = ChapterList(
        chapters: const [Chapter(start: Duration.zero, title: 'A')],
        title: 'Ep',
      );
      final b = ChapterList(
        chapters: const [Chapter(start: Duration.zero, title: 'A')],
        title: 'Ep',
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.toString(), 'ChapterList(1 chapters, Ep)');
      expect(
        () => a.chapters.add(const Chapter(start: Duration.zero, title: 'B')),
        throwsUnsupportedError,
      );
      expect(
        () =>
            a.tocChapters.add(const Chapter(start: Duration.zero, title: 'B')),
        throwsUnsupportedError,
      );
    });
  });

  group('ChaptersClient', () {
    test('can be faked through ChaptersApi', () async {
      expect(clientReturning('{}'), isA<ChaptersApi>());
      final ChaptersApi api = FakeChaptersApi();
      final result = await api.fetch('https://example.com/c.json');
      expect(result.valueOrNull!.chapters, isEmpty);
    });

    test('fetches over HTTPS, upgrades http URL, and parses JSON', () async {
      final requests = <http.Request>[];
      final client = clientReturning(
        fixture('chapters_spec.json'),
        requests: requests,
      );
      final result = await client.fetch('http://example.com/chapters.json');
      expect(result.valueOrNull!.chapters, hasLength(4));
      expect(
        requests.single.url.toString(),
        'https://example.com/chapters.json',
      );
      expect(requests.single.headers['Accept'], contains('json'));
    });

    test('rejects unsafe URLs without hitting the network', () async {
      final requests = <http.Request>[];
      final client = clientReturning('{}', requests: requests);
      for (final bad in ['', 'javascript:alert(1)', 'file:///tmp/c.json']) {
        final result = await client.fetch(bad);
        expect(result.failureOrNull, isA<ParseFailure>());
      }
      expect(requests, isEmpty);
    });

    test('non-200 maps to HttpStatusFailure', () async {
      final result = await clientReturning(
        'nope',
        status: 404,
      ).fetch('https://example.com/c.json');
      final failure = result.failureOrNull! as HttpStatusFailure;
      expect(failure.statusCode, 404);
    });

    test('network errors and timeout map to NetworkFailure', () async {
      final socket = ChaptersClient(
        MockClient((_) async => throw const SocketException('down')),
      );
      expect(
        (await socket.fetch('https://example.com/c.json')).failureOrNull,
        isA<NetworkFailure>(),
      );
      final clientErr = ChaptersClient(
        MockClient((_) async => throw http.ClientException('boom')),
      );
      expect(
        (await clientErr.fetch('https://example.com/c.json')).failureOrNull,
        isA<NetworkFailure>(),
      );
      final slow = ChaptersClient(
        MockClient((_) => Completer<http.Response>().future),
        timeout: const Duration(milliseconds: 20),
      );
      expect(
        (await slow.fetch('https://example.com/c.json')).failureOrNull,
        isA<NetworkFailure>(),
      );
    });

    test('oversized response maps to ResponseTooLargeFailure', () async {
      final client = clientReturning('x' * 64, maxBytes: 16);
      final result = await client.fetch('https://example.com/c.json');
      expect(result.failureOrNull, isA<ResponseTooLargeFailure>());
    });

    test('malformed JSON maps to ParseFailure', () async {
      final result = await clientReturning('{bad')
          .fetch('https://example.com/c.json');
      expect(result.failureOrNull, isA<ParseFailure>());
    });
  });

  group('FeedParser chaptersUrl integration', () {
    test('extracts chaptersUrl from podcastindex_2_0.xml fixture', () {
      final feed = const FeedParser()
          .parse(
            fixture('podcastindex_2_0.xml'),
            feedUrl: 'https://rss.buzzsprout.com/1.rss',
          )
          .valueOrNull!;
      expect(feed.episodes[0].chaptersUrl, isNull);
      expect(
        feed.episodes[1].chaptersUrl,
        'https://www.buzzsprout.com/1/10167133/chapters.json',
      );
      expect(
        feed.episodes[2].chaptersUrl,
        'https://www.buzzsprout.com/1/10166258/chapters.json',
      );
    });

    test('prefers JSON when multiple podcast:chapters elements exist', () {
      const xml = '''
<rss xmlns:podcast="https://podcastindex.org/namespace/1.0">
  <channel><title>T</title>
    <item>
      <guid>g1</guid>
      <enclosure url="https://example.com/1.mp3"/>
      <podcast:chapters url="javascript:alert(1)" type="application/json"/>
      <podcast:chapters url="https://example.com/ch.xml" type="application/xml"/>
      <podcast:chapters url="https://example.com/ch.json" type="application/json+chapters"/>
    </item>
    <item>
      <guid>g2</guid>
      <enclosure url="https://example.com/2.mp3"/>
      <podcast:chapters url="https://example.com/only.psc" type="application/xml"/>
    </item>
    <item>
      <guid>g3</guid>
      <enclosure url="https://example.com/3.mp3"/>
      <podcast:chapters url="https://example.com/ch.xml" type="text/xml"/>
      <podcast:chapters url="http://example.com/untyped"/>
    </item>
  </channel>
</rss>''';
      final feed = const FeedParser()
          .parse(xml, feedUrl: 'https://example.com/feed.xml')
          .valueOrNull!;
      expect(feed.episodes[0].chaptersUrl, 'https://example.com/ch.json');
      expect(feed.episodes[1].chaptersUrl, isNull);
      expect(feed.episodes[2].chaptersUrl, 'https://example.com/untyped');
    });
  });
}

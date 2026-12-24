import 'dart:io';

import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

ParsedFeed parseOk(String name, {String feedUrl = 'https://feed.test/rss'}) {
  final result = const FeedParser().parse(fixture(name), feedUrl: feedUrl);
  expect(result, isA<Ok<ParsedFeed>>(), reason: '$result');
  return result.valueOrNull!;
}

void main() {
  group('npr_planet_money.xml (typical itunes feed)', () {
    late ParsedFeed feed;
    setUpAll(() => feed = parseOk('npr_planet_money.xml'));

    test('channel metadata', () {
      final p = feed.podcast;
      expect(p.title, 'Planet Money');
      expect(p.author, 'NPR');
      expect(p.feedUrl, 'https://feed.test/rss');
      expect(p.artworkUrl, startsWith('https://media.npr.org/'));
      expect(p.websiteUrl, 'https://www.npr.org/podcasts/510289/planet-money');
      expect(p.categories, containsAll(['Business', 'News']));
      expect(p.description, isNot(contains('<')));
      expect(p.description, contains('Planet Money'));
      expect(p.explicit, isFalse);
    });

    test('episodes', () {
      expect(feed.episodes, hasLength(3));
      final e = feed.episodes.first;
      expect(e.title, 'The Santa Suit (update)');
      expect(e.guid, '06fed2ca-9c53-491e-9848-bd9b2e4f80a9');
      expect(
        e.id,
        'https://feed.test/rss|06fed2ca-9c53-491e-9848-bd9b2e4f80a9',
      );
      expect(e.publishedAt, DateTime.utc(2026, 12, 23, 8));
      expect(e.duration, const Duration(seconds: 1151));
      expect(e.mimeType, 'audio/mpeg');
      expect(e.lengthBytes, 18418712);
      expect(e.audioUrl, startsWith('https://'));
      expect(e.artworkUrl, startsWith('https://npr.brightspotcdn.com/'));
      expect(e.contentHtml, isNotNull);
      expect(e.description, isNotEmpty);
      expect(e.link, contains('the-santa-suit-update'));
    });
  });

  group('podcastindex_2_0.xml (Podcasting 2.0)', () {
    late ParsedFeed feed;
    setUpAll(() => feed = parseOk('podcastindex_2_0.xml'));

    test('parses channel despite stylesheet and script noise', () {
      expect(feed.podcast.title, 'How to Start a Podcast');
      expect(feed.episodes, hasLength(3));
    });

    test('chapters and transcripts', () {
      final withChapters = feed.episodes.where((e) => e.chaptersUrl != null);
      expect(withChapters, isNotEmpty);
      final withTranscripts = feed.episodes.where(
        (e) => e.transcripts.isNotEmpty,
      );
      expect(withTranscripts, isNotEmpty);
      final types = withTranscripts.first.transcripts.map((t) => t.type);
      expect(types, contains('application/json'));
    });
  });

  group('edge_cases.xml', () {
    late ParsedFeed feed;
    setUpAll(() => feed = parseOk('edge_cases.xml', feedUrl: 'F'));

    Episode byTitle(String prefix) =>
        feed.episodes.firstWhere((e) => e.title.startsWith(prefix));

    test('BOM, leading whitespace and prefix-independent namespaces', () {
      expect(feed.podcast.title, 'Edge & <Cases>');
      expect(feed.podcast.author, 'Edgy Author');
    });

    test('channel without itunes:image falls back to <image><url>', () {
      expect(feed.podcast.artworkUrl, 'https://edge.example.com/fallback.jpg');
    });

    test('channel explicit=true and nested categories', () {
      expect(feed.podcast.explicit, isTrue);
      expect(feed.podcast.categories, ['Technology', 'Comedy']);
    });

    test('entity-encoded html description becomes plain text', () {
      expect(feed.podcast.description, 'Show & tell bold');
    });

    test('items without enclosure are skipped', () {
      expect(feed.episodes, hasLength(4));
      expect(feed.episodes.any((e) => e.guid == 'edge-skip'), isFalse);
    });

    test('entities in titles and CDATA description', () {
      final e = byTitle('Tom');
      expect(e.title, 'Tom & Jerry\'s "Episode"');
      expect(e.description, 'First para\n\nSecond');
      expect(e.contentHtml, contains('<a href="https://x">notes</a>'));
      expect(e.artworkUrl, 'https://edge.example.com/ep1.jpg');
      expect(e.season, 2);
      expect(e.episodeNumber, 7);
      expect(e.lengthBytes, 12345);
    });

    test('missing guid falls back to enclosure url', () {
      final e = byTitle('No guid');
      expect(e.guid, isNull);
      expect(e.id, 'F|https://edge.example.com/2.mp3');
      expect(e.lengthBytes, isNull);
      expect(e.mimeType, isNull);
    });

    test('durations in all formats', () {
      expect(
        byTitle('Tom').duration,
        const Duration(hours: 1, minutes: 2, seconds: 3),
      );
      expect(
        byTitle('No guid').duration,
        const Duration(minutes: 62, seconds: 3),
      );
      expect(byTitle('Seconds').duration, const Duration(seconds: 3723));
      expect(byTitle('Bogus').duration, isNull);
    });

    test('odd pubDates', () {
      expect(byTitle('Tom').publishedAt, DateTime.utc(2003, 6, 10, 4));
      expect(byTitle('No guid').publishedAt, DateTime.utc(2024, 2, 5, 15, 20));
      expect(
        byTitle('Seconds').publishedAt,
        DateTime.utc(2024, 2, 5, 4, 50, 30),
      );
      expect(byTitle('Bogus').publishedAt, isNull);
    });

    test('podcast namespace by URI with a custom prefix', () {
      final e = byTitle('Seconds');
      expect(e.chaptersUrl, 'https://edge.example.com/3.json');
      expect(e.transcripts, [
        const TranscriptRef(
          url: 'https://edge.example.com/3.vtt',
          type: 'text/vtt',
          language: 'en',
        ),
      ]);
    });

    test('whitespace is trimmed from titles and urls', () {
      final e = byTitle('Bogus');
      expect(e.title, 'Bogus values');
      expect(e.audioUrl, 'https://edge.example.com/4.mp3');
    });
  });

  group('failures', () {
    Failure? failureOf(String xml) =>
        const FeedParser().parse(xml, feedUrl: 'F').failureOrNull;

    test('HTML page returns ParseFailure', () {
      expect(failureOf(fixture('not_rss.html')), isA<ParseFailure>());
    });

    test('Atom feed returns ParseFailure', () {
      expect(failureOf(fixture('atom.xml')), isA<ParseFailure>());
    });

    test('rss without channel returns ParseFailure', () {
      expect(failureOf('<rss version="2.0"></rss>'), isA<ParseFailure>());
    });

    test('garbage and empty input return ParseFailure', () {
      expect(failureOf('not xml at all <<<'), isA<ParseFailure>());
      expect(failureOf(''), isA<ParseFailure>());
    });
  });

  test('duplicate items are deduplicated by id', () {
    const xml = '''
<rss><channel><title>T</title>
<item><guid>a</guid><enclosure url="https://h/u1"/></item>
<item><guid>a</guid><enclosure url="https://h/u2"/></item>
</channel></rss>''';
    final r = const FeedParser().parse(xml, feedUrl: 'F');
    expect(r.valueOrNull!.episodes, hasLength(1));
    expect(r.valueOrNull!.podcast.title, 'T');
  });

  test('canonicalizes http feedUrl on podcast and episodes', () {
    const xml = '''
<rss><channel><title>Show</title>
<item><guid>ep1</guid><enclosure url="https://h/u1"/></item>
</channel></rss>''';
    final feed = const FeedParser()
        .parse(xml, feedUrl: 'http://Example.COM:80/feed.xml')
        .valueOrNull!;
    expect(feed.podcast.feedUrl, 'https://example.com/feed.xml');
    expect(feed.episodes.single.feedUrl, 'https://example.com/feed.xml');
    expect(feed.episodes.single.id, 'https://example.com/feed.xml|ep1');
  });

  group('untrusted content hardening', () {
    ParsedFeed parse(String items) => const FeedParser()
        .parse(
          '<rss><channel><title>T</title><link>javascript:alert(1)</link>'
          '$items</channel></rss>',
          feedUrl: 'F',
        )
        .valueOrNull!;

    test('unsafe links are dropped, http enclosures upgraded', () {
      final feed = parse(
        '<item><guid>g</guid><link>intent://x</link>'
        '<enclosure url="http://h.com/a.mp3"/></item>'
        '<item><guid>h</guid><enclosure url="file:///sdcard/x.mp3"/></item>',
      );
      expect(feed.podcast.websiteUrl, isNull);
      expect(feed.episodes, hasLength(1));
      expect(feed.episodes.single.audioUrl, 'https://h.com/a.mp3');
      expect(feed.episodes.single.link, isNull);
    });

    test('episode count and title length are capped', () {
      final items = StringBuffer();
      for (var i = 0; i < FeedLimits.maxEpisodes + 3; i++) {
        items.write(
          '<item><guid>$i</guid><enclosure url="https://h/$i"/></item>',
        );
      }
      items.write('');
      final feed = parse(items.toString());
      expect(feed.episodes, hasLength(FeedLimits.maxEpisodes));
      final long = parse(
        '<item><title>${'x' * 5000}</title><enclosure url="https://h/1"/></item>',
      );
      expect(long.episodes.single.title.length, FeedLimits.maxTitle);
    });
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/podcast/data/feed_fetcher.dart';
import 'package:pod_cast_app/features/podcast/data/sqflite_podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/test_database.dart';

const feedUrl = 'https://edge.test/feed.xml';

class FakeFetcher implements FeedFetcher {
  Result<FeedResponse> next = Ok(
    FeedBody(File('test/fixtures/feed.xml').readAsStringSync(), etag: 'v1'),
  );
  final calls = <(String?, String?)>[];

  @override
  Future<Result<FeedResponse>> fetch(
    String feedUrl, {
    String? etag,
    String? lastModified,
  }) async {
    calls.add((etag, lastModified));
    return next;
  }
}

void main() {
  late Database db;
  late FakeFetcher fetcher;
  late TableChangeBus bus;
  late SqflitePodcastRepository repo;
  var now = DateTime.utc(2026, 1, 1);

  setUp(() async {
    db = await openTestDatabase();
    fetcher = FakeFetcher();
    bus = TableChangeBus();
    now = DateTime.utc(2026, 1, 1);
    repo = SqflitePodcastRepository(
      db,
      fetcher,
      bus,
      clock: () => now,
      parse: (xml, url) async => const FeedParser().parse(xml, feedUrl: url),
    );
  });
  tearDown(() async {
    await bus.dispose();
    await db.close();
  });

  test('refresh stores podcast and episodes', () async {
    expect(await repo.refresh(feedUrl), const Ok<void>(null));
    final p = await repo.podcast(feedUrl);
    expect(p!.title, 'Edge & <Cases>');
    final episodes = await repo.watchEpisodes(feedUrl).first;
    expect(episodes, hasLength(4));
    expect(
      episodes.first.episode.publishedAt,
      DateTime.utc(2024, 2, 5, 15, 20),
    );
    expect(episodes.every((e) => e.state == null), isTrue);
    final ep = await repo.episode(episodes.first.episode.id);
    expect(ep, episodes.first.episode);
  });

  test('second refresh sends the etag; 304 is a no-op success', () async {
    await repo.refresh(feedUrl);
    fetcher.next = const Ok(FeedNotModified());
    expect(await repo.refresh(feedUrl), isA<Ok<void>>());
    expect(fetcher.calls.last.$1, 'v1');
    expect(await repo.watchEpisodes(feedUrl).first, hasLength(4));
  });

  test('refresh preserves first_seen_at, subscription and state', () async {
    await repo.refresh(feedUrl);
    await db.update('podcasts', {'subscribed': 1, 'subscribed_at': 5});
    final first = await db.query('episodes', columns: ['id', 'first_seen_at']);
    final id = first.first['id']! as String;
    await db.insert('episode_state', {
      'episode_id': id,
      'feed_url': feedUrl,
      'position_ms': 42000,
      'updated_at': 1,
    });

    now = now.add(const Duration(hours: 2));
    await repo.refresh(feedUrl);

    final p = await db.query('podcasts');
    expect(p.single['subscribed'], 1);
    expect(p.single['subscribed_at'], 5);
    final after = await db.query('episodes', columns: ['id', 'first_seen_at']);
    expect(after, first);
    final withState = (await repo.watchEpisodes(feedUrl).first).firstWhere(
      (e) => e.episode.id == id,
    );
    expect(withState.state!.position, const Duration(seconds: 42));
  });

  test('failures are returned and nothing is stored', () async {
    fetcher.next = const Err(NetworkFailure('down'));
    expect((await repo.refresh(feedUrl)).failureOrNull, isA<NetworkFailure>());
    fetcher.next = const Ok(FeedBody('<html></html>'));
    expect((await repo.refresh(feedUrl)).failureOrNull, isA<ParseFailure>());
    expect(await repo.podcast(feedUrl), isNull);
  });

  test('staleness and ensurePodcast', () async {
    expect(await repo.isStale(feedUrl), isTrue);
    await repo.ensurePodcast(
      const Podcast(feedUrl: feedUrl, title: 'Hint', itunesId: 9),
    );
    expect((await repo.podcast(feedUrl))!.title, 'Hint');
    await repo.refresh(feedUrl);
    expect(await repo.isStale(feedUrl), isFalse);
    // Feed has no iTunes id; the one from search is kept.
    expect((await repo.podcast(feedUrl))!.itunesId, 9);
    await repo.ensurePodcast(const Podcast(feedUrl: feedUrl, title: 'Other'));
    expect((await repo.podcast(feedUrl))!.title, 'Edge & <Cases>');
    now = now.add(const Duration(minutes: 31));
    expect(await repo.isStale(feedUrl), isTrue);
  });

  test('watchPodcast re-emits after refresh', () async {
    final emitted = <String?>[];
    final sub = repo.watchPodcast(feedUrl).listen((p) => emitted.add(p?.title));
    await pumpEventQueue();
    await repo.refresh(feedUrl);
    await pumpEventQueue();
    expect(emitted, [null, 'Edge & <Cases>']);
    await sub.cancel();
  });

  test('http and https feed urls share one canonical row', () async {
    const httpFeed = 'http://edge.test/feed.xml';
    await repo.ensurePodcast(
      const Podcast(feedUrl: httpFeed, title: 'Hint', itunesId: 7),
    );
    expect((await repo.podcast(feedUrl))!.title, 'Hint');
    expect((await repo.podcast(httpFeed))!.itunesId, 7);

    expect(await repo.refresh(httpFeed), const Ok<void>(null));
    expect(await db.query('podcasts'), hasLength(1));
    expect((await db.query('podcasts')).single['feed_url'], feedUrl);
    expect(await repo.isStale(httpFeed), isFalse);
    expect(await repo.watchEpisodes(httpFeed).first, hasLength(4));
    expect((await repo.watchPodcast(httpFeed).first)!.feedUrl, feedUrl);
  });

  group('HttpFeedFetcher', () {
    test('refuses non-http feed urls', () async {
      final f = HttpFeedFetcher(
        MockClient((_) async => http.Response('', 200)),
      );
      expect(
        (await f.fetch('file:///etc/passwd')).failureOrNull,
        isA<ParseFailure>(),
      );
    });

    test('upgrades to https and sends conditional headers', () async {
      late http.BaseRequest seen;
      final f = HttpFeedFetcher(
        MockClient((req) async {
          seen = req;
          return http.Response('', 304);
        }),
      );
      final r = await f.fetch('http://a.test/feed', etag: 'e1');
      expect(r.valueOrNull, isA<FeedNotModified>());
      expect(seen.url.toString(), 'https://a.test/feed');
      expect(seen.headers['If-None-Match'], 'e1');
      expect(seen.headers.containsKey('If-Modified-Since'), isFalse);
    });

    test('maps 200, 404 and 500', () async {
      Future<Result<FeedResponse>> get(int code) => HttpFeedFetcher(
        MockClient(
          (_) async => http.Response('<rss/>', code, headers: {'etag': 'x'}),
        ),
      ).fetch('https://a.test/feed');
      final ok = (await get(200)).valueOrNull! as FeedBody;
      expect(ok.body, '<rss/>');
      expect(ok.etag, 'x');
      expect((await get(404)).failureOrNull, isA<NotFoundFailure>());
      expect((await get(500)).failureOrNull, isA<HttpStatusFailure>());
    });
  });
}

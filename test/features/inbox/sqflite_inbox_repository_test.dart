import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/inbox/data/sqflite_inbox_repository.dart';
import 'package:pod_cast_app/features/inbox/domain/feed_refresh_service.dart';
import 'package:pod_cast_app/features/library/data/sqflite_library_repository.dart';
import 'package:pod_cast_app/features/podcast/data/feed_fetcher.dart';
import 'package:pod_cast_app/features/podcast/data/sqflite_podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/test_database.dart';

const _a = 'https://a.test/feed.xml';
const _b = 'https://b.test/feed.xml';

/// Serves a feed made of the given (guid, publish day) pairs.
class _Feeds implements FeedFetcher {
  final items = <String, List<(String, int?)>>{};

  @override
  Future<Result<FeedResponse>> fetch(
    String feedUrl, {
    String? etag,
    String? lastModified,
  }) async {
    final entries = [
      for (final (guid, day) in items[feedUrl]!)
        '<item><title>$guid</title><guid>$guid</guid>'
            '${day == null ? '' : '<pubDate>${day.toString().padLeft(2, '0')} '
                      'Jan 2026 10:00:00 GMT</pubDate>'}'
            '<enclosure url="https://cdn.test/$guid.mp3" type="audio/mpeg"/>'
            '</item>',
    ].join();
    return Ok(
      FeedBody(
        '<rss version="2.0"><channel><title>Show ${Uri.parse(feedUrl).host}'
        '</title>$entries</channel></rss>',
      ),
    );
  }
}

void main() {
  late Database db;
  late TableChangeBus bus;
  late _Feeds feeds;
  late SqflitePodcastRepository podcasts;
  late SqfliteLibraryRepository library;
  late SqfliteInboxRepository inbox;
  var now = DateTime.utc(2026, 1, 20);

  setUp(() async {
    db = await openTestDatabase();
    bus = TableChangeBus();
    now = DateTime.utc(2026, 1, 20);
    feeds = _Feeds()
      ..items[_a] = [('a1', 5), ('a2', 10)]
      ..items[_b] = [('b1', 7), ('undated', null)];
    podcasts = SqflitePodcastRepository(
      db,
      feeds,
      bus,
      clock: () => now,
      parse: (xml, url) async => const FeedParser().parse(xml, feedUrl: url),
    );
    library = SqfliteLibraryRepository(db, bus, clock: () => now);
    inbox = SqfliteInboxRepository(db, bus, clock: () => now);
  });
  tearDown(() async {
    await bus.dispose();
    await db.close();
  });

  Future<void> follow(String url) async {
    await library.subscribe(Podcast(feedUrl: url, title: url));
    await podcasts.refresh(url);
  }

  Future<List<String>> titles({int limit = 100}) async => [
    for (final i in await inbox.watch(limit: limit).first) i.episode.title,
  ];

  Future<FeedRefreshService> run() async => FeedRefreshService(
    library: library,
    podcasts: podcasts,
    inbox: inbox,
    onRefreshed: (_) async {},
    clock: () => now,
  );

  test('lists followed shows only, newest first, undated last', () async {
    await follow(_a);
    await podcasts.refresh(_b); // Opened, not followed.
    expect(await titles(), ['a2', 'a1']);

    await library.subscribe(const Podcast(feedUrl: _b, title: 'B'));
    expect(await titles(), ['a2', 'b1', 'a1', 'undated']);
    expect(await titles(limit: 2), ['a2', 'b1']);
    final first = (await inbox.watch(limit: 1).first).single;
    expect(first.podcastTitle, 'Show a.test');
  });

  test('mark played stores the state and undo restores it', () async {
    await follow(_a);
    final episode = (await inbox.watch(limit: 1).first).single.episode;

    final previous = await inbox.markPlayed(episode);
    expect(previous, isNull);
    var state = (await inbox.watch(limit: 1).first).single.entry.state!;
    expect(state.played, isTrue);
    expect(state.lastPlayedAt, isNull);

    await inbox.restoreState(episode.id, previous);
    expect((await inbox.watch(limit: 1).first).single.entry.state, isNull);

    await db.insert('episode_state', {
      'episode_id': episode.id,
      'feed_url': _a,
      'position_ms': 9000,
      'last_played_at': 3,
      'updated_at': 3,
    });
    final half = await inbox.markPlayed(episode);
    await inbox.restoreState(episode.id, half);
    state = (await inbox.watch(limit: 1).first).single.entry.state!;
    expect(state.position, const Duration(seconds: 9));
    expect(state.played, isFalse);
  });

  test('a refresh reports only episodes that are new', () async {
    await follow(_a);
    await follow(_b);
    final service = await run();

    now = now.add(const Duration(hours: 6));
    expect((await service.refreshAll()).newEpisodes, isEmpty);

    now = now.add(const Duration(hours: 6));
    // One new, one republished back catalogue entry under a fresh guid.
    feeds.items[_a] = [('a1', 5), ('a2', 10), ('a3', 12), ('old', 1)];
    final found = (await service.refreshAll()).newEpisodes;
    expect([for (final e in found) e.title], ['a3']);
    expect(found.single.podcastTitle, 'Show a.test');
  });

  test('a show fetched for the first time reports nothing new', () async {
    await library.subscribe(const Podcast(feedUrl: _a, title: 'A'));
    expect((await (await run()).refreshAll()).newEpisodes, isEmpty);
    expect(await titles(), ['a2', 'a1']);
  });
}

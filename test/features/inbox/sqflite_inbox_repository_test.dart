import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/inbox/data/sqflite_inbox_repository.dart';
import 'package:pod_cast_app/features/inbox/domain/feed_refresh_service.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:pod_cast_app/features/library/data/sqflite_library_repository.dart';
import 'package:pod_cast_app/features/player/data/sqflite_progress_store.dart';
import 'package:pod_cast_app/features/podcast/data/feed_fetcher.dart';
import 'package:pod_cast_app/features/podcast/data/sqflite_podcast_repository.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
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

  Future<Map<String, InboxItem>> byTitle() async => {
    for (final i in await inbox.watch(limit: 100).first) i.episode.title: i,
  };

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

  test('filters apply before the limit', () async {
    await follow(_a);
    await follow(_b);
    final all = await byTitle();
    Future<List<String>> first(InboxFilter filter) async => [
      for (final i in await inbox.watch(limit: 1, filter: filter).first)
        i.episode.title,
    ];
    Future<void> download(String title, DownloadStatus status) =>
        db.insert('downloads', {
          'episode_id': all[title]!.episode.id,
          'status': status.index,
          'updated_at': 0,
        });

    // The newest is neither downloaded nor unplayed.
    await inbox.markPlayed(all['a2']!.episode);
    await download('a2', DownloadStatus.running);
    await download('a1', DownloadStatus.complete);

    expect(await first(InboxFilter.all), ['a2']);
    expect(await first(InboxFilter.unplayed), ['b1']);
    expect(await first(InboxFilter.downloaded), ['a1']);
  });

  test('the Downloaded list follows the downloads table', () async {
    await follow(_a);
    final a1 = (await byTitle())['a1']!.episode;
    final lists = StreamIterator(
      inbox.watch(limit: 10, filter: InboxFilter.downloaded),
    );
    addTearDown(lists.cancel);
    expect(await lists.moveNext(), isTrue);
    expect(lists.current, isEmpty);

    await db.insert('downloads', {
      'episode_id': a1.id,
      'status': DownloadStatus.complete.index,
      'updated_at': 0,
    });
    bus.notify({'downloads'});
    expect(await lists.moveNext(), isTrue);
    expect(lists.current.single.episode.id, a1.id);
  });

  test('mark played stores the state and undo restores it', () async {
    await follow(_a);
    final episode = (await inbox.watch(limit: 1).first).single.episode;

    final previous = await inbox.markPlayed(episode);
    expect(previous.previous, isNull);
    var state = (await inbox.watch(limit: 1).first).single.entry.state!;
    expect(state.played, isTrue);
    expect(state.lastPlayedAt, isNull);

    await inbox.undoMarks({episode.id: previous});
    expect((await inbox.watch(limit: 1).first).single.entry.state, isNull);

    await db.insert('episode_state', {
      'episode_id': episode.id,
      'feed_url': _a,
      'position_ms': 9000,
      'last_played_at': 3,
      'updated_at': 3,
    });
    final half = await inbox.markPlayed(episode);
    await inbox.undoMarks({episode.id: half});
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

  Future<int> newCount() => inbox.watchNewCount().first;

  test('a refresh flags what it finds, until marked seen', () async {
    await follow(_a);
    expect(await newCount(), 0);

    now = now.add(const Duration(hours: 6));
    feeds.items[_a] = [('a1', 5), ('a2', 10), ('a3', 12), ('a4', 13)];
    await (await run()).refreshAll();
    expect(await newCount(), 2);
    expect((await byTitle())['a3']!.isNew, isTrue);
    expect((await byTitle())['a2']!.isNew, isFalse);

    // Played or started episodes are not new.
    final a3 = (await byTitle())['a3']!.episode;
    final previous = await inbox.markPlayed(a3);
    expect(await newCount(), 1);
    await inbox.undoMarks({a3.id: previous});
    expect(await newCount(), 2);

    final seen = await inbox.markAllSeen();
    expect(seen, hasLength(2));
    expect(await newCount(), 0);
    await inbox.markNew(seen);
    expect(await newCount(), 2);

    // The flag survives the next refresh of the same feed.
    await podcasts.refresh(_a);
    expect(await newCount(), 2);
  });

  test('archiving hides an episode from the Inbox only', () async {
    await follow(_a);
    final a2 = (await byTitle())['a2']!.episode;
    await inbox.markNew([a2.id]);

    final previous = await inbox.archive(a2.id);
    expect(await titles(), ['a1']);
    expect(await newCount(), 0);
    expect(await podcasts.watchEpisodes(_a).first, hasLength(2));

    // Neither a refresh nor a late flag brings it back.
    await podcasts.refresh(_a);
    await inbox.markNew([a2.id]);
    expect(await titles(), ['a1']);

    await inbox.unarchive(a2.id, previous);
    expect(await titles(), ['a2', 'a1']);
    expect(await newCount(), 1);
  });

  test('marking unplayed starts over and can be undone', () async {
    await follow(_a);
    final episode = (await inbox.watch(limit: 1).first).single.episode;
    await inbox.markPlayed(episode);

    final previous = await inbox.markUnplayed(episode);
    var state = (await inbox.state(episode.id))!;
    expect(state.played, isFalse);
    expect(state.position, Duration.zero);

    await inbox.undoMarks({episode.id: previous});
    state = (await inbox.state(episode.id))!;
    expect(state.played, isTrue);
  });

  test('marks older episodes of the same show only, with undo', () async {
    feeds.items[_a] = [('a1', 5), ('a2', 8), ('a3', 10), ('a4', 12)];
    await follow(_a);
    await follow(_b);
    final all = await byTitle();
    Episode ep(String title) => all[title]!.episode;
    await db.insert('episode_state', {
      'episode_id': ep('a1').id,
      'feed_url': _a,
      'position_ms': 9000,
      'last_played_at': 3,
      'updated_at': 3,
    });
    Future<bool?> played(String title) async =>
        (await inbox.state(ep(title).id))?.played;

    // A second never-played episode, to see bulk undo delete its row.
    final before = await inbox.state(ep('a1').id);

    final marks = await inbox.markOlderPlayed(ep('a3'));
    expect(marks.keys, unorderedEquals([ep('a1').id, ep('a2').id]));
    expect(await played('a1'), isTrue);
    expect(await played('a2'), isTrue);
    for (final title in ['a3', 'a4', 'b1', 'undated']) {
      expect(await played(title), isNull, reason: title);
    }

    await inbox.undoMarks(marks);
    expect(await inbox.state(ep('a1').id), before);
    expect(await inbox.state(ep('a2').id), isNull);

    final except = await inbox.markOlderPlayed(ep('a3'), exceptId: ep('a2').id);
    expect(except.keys, [ep('a1').id]);
    await inbox.undoMarks(except);

    expect(await inbox.markOlderPlayed(ep('undated')), isEmpty);
  });

  test('a late undo keeps progress written after the mark', () async {
    feeds.items[_a] = [('a1', 5), ('a2', 8), ('a3', 10)];
    await follow(_a);
    final all = await byTitle();
    Episode ep(String title) => all[title]!.episode;
    final progress = SqfliteProgressStore(db, bus);
    Future<EpisodeState> listen(Episode e) async {
      final state = EpisodeState(
        episodeId: e.id,
        feedUrl: _a,
        position: const Duration(minutes: 3),
        lastPlayedAt: now,
        updatedAt: now,
      );
      await progress.save(state);
      return (await inbox.state(e.id))!;
    }

    // Single mark, of a row the mark created and of one it replaced.
    for (final title in ['a1', 'a1']) {
      final mark = await inbox.markPlayed(ep(title));
      final heard = await listen(ep(title));
      await inbox.undoMarks({ep(title).id: mark});
      expect(await inbox.state(ep(title).id), heard);
      now = now.add(const Duration(minutes: 1));
    }

    // Bulk: only the episode listened to since keeps its newer state.
    await db.delete('episode_state');
    final marks = await inbox.markOlderPlayed(ep('a3'));
    final heard = await listen(ep('a2'));
    await inbox.undoMarks(marks);
    expect(await inbox.state(ep('a1').id), isNull);
    expect(await inbox.state(ep('a2').id), heard);
  });
}

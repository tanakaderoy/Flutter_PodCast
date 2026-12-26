import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/inbox/data/sqflite_inbox_repository.dart';
import 'package:pod_cast_app/features/library/data/sqflite_library_repository.dart';
import 'package:pod_cast_app/features/library/domain/library_repository.dart';
import 'package:pod_cast_app/features/player/data/sqflite_progress_store.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/test_database.dart';

void main() {
  late Database db;
  late TableChangeBus bus;
  late SqfliteLibraryRepository repo;
  var now = DateTime.utc(2026, 1, 1);

  setUp(() async {
    db = await openTestDatabase();
    bus = TableChangeBus();
    now = DateTime.utc(2026, 1, 1);
    repo = SqfliteLibraryRepository(db, bus, clock: () => now);
  });
  tearDown(() async {
    await bus.dispose();
    await db.close();
  });

  const a = Podcast(feedUrl: 'https://a', title: 'Alpha');
  const b = Podcast(feedUrl: 'https://b', title: 'Beta');

  test('subscribe inserts a missing podcast and sets LWW clock', () async {
    await repo.subscribe(a);
    final row = (await db.query('podcasts')).single;
    expect(row['title'], 'Alpha');
    expect(row['subscribed'], 1);
    expect(row['subscribed_at'], now.millisecondsSinceEpoch);
    expect(row['subscription_updated_at'], now.millisecondsSinceEpoch);
  });

  test('subscribe keeps existing feed metadata', () async {
    await db.insert('podcasts', {
      'feed_url': 'https://a',
      'title': 'From feed',
      'description': 'kept',
    });
    await repo.subscribe(a);
    final row = (await db.query('podcasts')).single;
    expect(row['title'], 'From feed');
    expect(row['description'], 'kept');
  });

  test('watchSubscriptions orders newest first and reacts', () async {
    final emitted = <List<String>>[];
    final sub = repo.watchSubscriptions().listen(
      (l) => emitted.add([for (final p in l) p.title]),
    );
    await pumpEventQueue();
    await repo.subscribe(a);
    now = now.add(const Duration(minutes: 1));
    await repo.subscribe(b);
    await pumpEventQueue();
    expect(emitted.last, ['Beta', 'Alpha']);

    now = now.add(const Duration(minutes: 1));
    await repo.unsubscribe('https://b');
    await pumpEventQueue();
    expect(emitted.last, ['Alpha']);
    final row = (await db.query(
      'podcasts',
      where: 'feed_url = ?',
      whereArgs: ['https://b'],
    )).single;
    expect(row['subscribed'], 0);
    expect(row['subscription_updated_at'], now.millisecondsSinceEpoch);
    await sub.cancel();
  });

  test('watchIsSubscribed', () async {
    expect(await repo.watchIsSubscribed('https://a').first, isFalse);
    await repo.subscribe(a);
    expect(await repo.watchIsSubscribed('https://a').first, isTrue);
  });

  test('http and https share one subscription row', () async {
    await repo.subscribe(
      const Podcast(feedUrl: 'https://show.test/f', title: 'S'),
    );
    expect(await repo.watchIsSubscribed('http://show.test/f').first, isTrue);
    await repo.unsubscribe('http://show.test/f');
    expect(await db.query('podcasts'), hasLength(1));
    expect(await repo.watchIsSubscribed('https://show.test/f').first, isFalse);
  });

  group('watchUnplayedCounts', () {
    var seq = 0;

    Future<String> episode(String feedUrl, DateTime? published) async {
      final id = 'e${++seq}';
      await db.insert('episodes', {
        'id': id,
        'feed_url': feedUrl,
        'title': id,
        'audio_url': 'https://audio/$id',
        'published_at': published?.millisecondsSinceEpoch,
        'first_seen_at': now.millisecondsSinceEpoch,
      });
      bus.notify(const {'episodes'});
      return id;
    }

    Future<void> progress(String id, String feedUrl, {required bool played}) =>
        SqfliteProgressStore(db, bus).save(
          EpisodeState(
            episodeId: id,
            feedUrl: feedUrl,
            position: const Duration(minutes: 1),
            played: played,
            updatedAt: now,
          ),
        );

    final before = DateTime.utc(2025, 12, 1);
    final latest = DateTime.utc(2025, 12, 20);
    final after = DateTime.utc(2026, 1, 5);

    test('a new follow counts only the newest episode, not the back '
        'catalogue', () async {
      await repo.subscribe(a);
      // Stored after following, as with an OPML import.
      for (var day = 1; day <= 30; day++) {
        await episode(a.feedUrl, DateTime.utc(2025, 10, day));
      }
      await episode(a.feedUrl, latest);
      await episode(a.feedUrl, null);
      expect(await repo.watchUnplayedCounts().first, {a.feedUrl: 1});
    });

    test(
      'counts later episodes per followed show, without the played ones',
      () async {
        await repo.subscribe(a);
        await repo.subscribe(b);
        await episode(a.feedUrl, before);
        final newest = await episode(a.feedUrl, latest);
        final added = await episode(a.feedUrl, after);
        await episode(b.feedUrl, after);
        await db.insert('podcasts', {'feed_url': 'https://c', 'title': 'C'});
        await episode('https://c', after);

        final emitted = <Map<String, int>>[];
        final sub = repo.watchUnplayedCounts().listen(emitted.add);
        await pumpEventQueue();
        expect(emitted.last, {a.feedUrl: 2, b.feedUrl: 1});

        // Partly played still counts, and does not re-emit.
        await progress(added, a.feedUrl, played: false);
        await pumpEventQueue();
        expect(emitted, hasLength(1));

        await progress(added, a.feedUrl, played: true);
        await pumpEventQueue();
        expect(emitted.last, {a.feedUrl: 1, b.feedUrl: 1});

        await progress(newest, a.feedUrl, played: true);
        await pumpEventQueue();
        expect(emitted.last, {b.feedUrl: 1});

        await repo.unsubscribe(b.feedUrl);
        await pumpEventQueue();
        expect(emitted.last, isEmpty);
        await sub.cancel();
      },
    );
  });

  group('watchRecentShows', () {
    Future<void> recordPlay(
      String episodeId,
      String feedUrl, {
      required int lastPlayedAt,
      int positionMs = 1000,
    }) async {
      await db.insert('episode_state', {
        'episode_id': episodeId,
        'feed_url': feedUrl,
        'position_ms': positionMs,
        'played': 0,
        'last_played_at': lastPlayedAt,
        'updated_at': lastPlayedAt,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      bus.notify(const {'episode_state'});
    }

    test('returns only followed shows', () async {
      await db.insert('podcasts', {
        'feed_url': 'https://unfollowed',
        'title': 'Not Followed',
        'subscribed': 0,
      });
      await repo.subscribe(a);
      await recordPlay('ep-u', 'https://unfollowed', lastPlayedAt: 999999999);

      final shows = await repo.watchRecentShows().first;
      expect([for (final s in shows) s.feedUrl], ['https://a']);
    });

    test('orders by max(subscribed_at, last_played_at) desc then title', () async {
      final base = DateTime.utc(2026, 1, 1);
      final t1 = base.millisecondsSinceEpoch;
      final t2 = base.add(const Duration(minutes: 1)).millisecondsSinceEpoch;
      final t3 = base.add(const Duration(minutes: 2)).millisecondsSinceEpoch;
      final t4 = base.add(const Duration(minutes: 3)).millisecondsSinceEpoch;

      // Show C played BEFORE following; follow time t3 should win over t1.
      await db.insert('podcasts', {
        'feed_url': 'https://c',
        'title': 'gamma',
        'subscribed': 1,
        'subscribed_at': t3,
      });
      await recordPlay('c1', 'https://c', lastPlayedAt: t1);

      // Show A followed at t1, played two episodes (t1 and t4) -> max t4 wins,
      // and no duplicate rows are produced.
      await db.insert('podcasts', {
        'feed_url': 'https://a',
        'title': 'Alpha',
        'subscribed': 1,
        'subscribed_at': t1,
      });
      await recordPlay('a1', 'https://a', lastPlayedAt: t1);
      await recordPlay('a2', 'https://a', lastPlayedAt: t4);

      // Shows B and D tie at t2 -> ordered by title case-insensitively.
      await db.insert('podcasts', {
        'feed_url': 'https://d',
        'title': 'delta',
        'subscribed': 1,
        'subscribed_at': t2,
      });
      await db.insert('podcasts', {
        'feed_url': 'https://b',
        'title': 'Beta',
        'subscribed': 1,
        'subscribed_at': t2,
      });

      // Show with null subscribed_at and no plays sorts last.
      await db.insert('podcasts', {
        'feed_url': 'https://n',
        'title': 'Never',
        'subscribed': 1,
      });

      final shows = await repo.watchRecentShows().first;
      expect(
        [for (final s in shows) s.feedUrl],
        [
          'https://a', // t4 (listen > follow)
          'https://c', // t3 (follow > listen)
          'https://b', // t2, 'Beta' < 'delta'
          'https://d', // t2
          'https://n', // 0
        ],
      );
    });

    test('caps results at 12 by default', () async {
      for (var i = 1; i <= 15; i++) {
        now = DateTime.utc(2026, 1, 1, 0, i);
        await repo.subscribe(
          Podcast(feedUrl: 'https://show/$i', title: 'Show $i'),
        );
      }
      final shows = await repo.watchRecentShows().first;
      expect(shows, hasLength(12));
      expect(shows.first.feedUrl, 'https://show/15');
      expect(shows.last.feedUrl, 'https://show/4');
    });

    test('emits on follow, unfollow and reordering progress; skips unchanged emissions', () async {
      final emissions = <List<String>>[];
      final sub = repo.watchRecentShows().listen(
        (l) => emissions.add([for (final p in l) p.feedUrl]),
      );
      await pumpEventQueue();
      expect(emissions, [<String>[]]);

      // Follow A, then B.
      now = DateTime.utc(2026, 1, 1, 0, 1);
      await repo.subscribe(a);
      await pumpEventQueue();
      expect(emissions, [
        <String>[],
        ['https://a'],
      ]);

      now = DateTime.utc(2026, 1, 1, 0, 2);
      await repo.subscribe(b);
      await pumpEventQueue();
      expect(emissions.last, ['https://b', 'https://a']);
      expect(emissions, hasLength(3));

      // Progress save on B (already first) does NOT emit again.
      await recordPlay(
        'b1',
        'https://b',
        lastPlayedAt: DateTime.utc(2026, 1, 1, 0, 3).millisecondsSinceEpoch,
        positionMs: 5000,
      );
      await pumpEventQueue();
      expect(emissions, hasLength(3));

      // Progress save on A moving it ahead of B DOES emit.
      await recordPlay(
        'a1',
        'https://a',
        lastPlayedAt: DateTime.utc(2026, 1, 1, 0, 4).millisecondsSinceEpoch,
      );
      await pumpEventQueue();
      expect(emissions, hasLength(4));
      expect(emissions.last, ['https://a', 'https://b']);

      // Subsequent progress tick on A does NOT emit again.
      await recordPlay(
        'a1',
        'https://a',
        lastPlayedAt: DateTime.utc(2026, 1, 1, 0, 5).millisecondsSinceEpoch,
        positionMs: 15000,
      );
      await pumpEventQueue();
      expect(emissions, hasLength(4));

      // Progress on an unfollowed show does NOT emit.
      await recordPlay(
        'u1',
        'https://unfollowed',
        lastPlayedAt: DateTime.utc(2026, 1, 1, 0, 6).millisecondsSinceEpoch,
      );
      await pumpEventQueue();
      expect(emissions, hasLength(4));

      // Unrelated table notify does NOT emit.
      bus.notify(const {'downloads'});
      await pumpEventQueue();
      expect(emissions, hasLength(4));

      // Unfollow A -> emits [B]; unfollow B -> emits [].
      now = DateTime.utc(2026, 1, 1, 0, 7);
      await repo.unsubscribe('https://a');
      await pumpEventQueue();
      expect(emissions, hasLength(5));
      expect(emissions.last, ['https://b']);

      now = DateTime.utc(2026, 1, 1, 0, 8);
      await repo.unsubscribe('https://b');
      await pumpEventQueue();
      expect(emissions, hasLength(6));
      expect(emissions.last, isEmpty);

      await sub.cancel();
    });
  });

  group('watchLibraryShows sorting and history', () {
    test(
      'sorts followed shows by recentlyUpdated, titleAZ, and recentlyPlayed',
      () async {
        await repo.subscribe(
          const Podcast(feedUrl: 'https://z', title: 'Zulu'),
        );
        now = now.add(const Duration(minutes: 1));
        await repo.subscribe(
          const Podcast(feedUrl: 'https://a', title: 'Alpha'),
        );

        // Give Zulu a newer episode than Alpha.
        await db.insert('episodes', {
          'id': 'z1',
          'feed_url': 'https://z',
          'title': 'Z1',
          'audio_url': 'https://audio/z1',
          'published_at': DateTime.utc(2026, 2, 10).millisecondsSinceEpoch,
          'first_seen_at': now.millisecondsSinceEpoch,
        });
        await db.insert('episodes', {
          'id': 'a1',
          'feed_url': 'https://a',
          'title': 'A1',
          'audio_url': 'https://audio/a1',
          'published_at': DateTime.utc(2026, 2, 1).millisecondsSinceEpoch,
          'first_seen_at': now.millisecondsSinceEpoch,
        });
        // Give Alpha a newer playback timestamp.
        await SqfliteProgressStore(db, bus).save(
          EpisodeState(
            episodeId: 'a1',
            feedUrl: 'https://a',
            position: const Duration(minutes: 2),
            played: true,
            lastPlayedAt: DateTime.utc(2026, 2, 20),
            updatedAt: DateTime.utc(2026, 2, 20),
          ),
        );
        bus.notify(const {'episodes'});

        final updated = await repo
            .watchLibraryShows(LibrarySort.recentlyUpdated)
            .first;
        expect(updated.map((p) => p.title), ['Zulu', 'Alpha']);

        final az = await repo.watchLibraryShows(LibrarySort.titleAZ).first;
        expect(az.map((p) => p.title), ['Alpha', 'Zulu']);

        final played = await repo
            .watchLibraryShows(LibrarySort.recentlyPlayed)
            .first;
        expect(played.map((p) => p.title), ['Alpha', 'Zulu']);
      },
    );

    test('watchHistory returns listened episodes newest first and clearHistory clears them', () async {
      await repo.subscribe(a);
      await db.insert('episodes', {
        'id': 'e1',
        'feed_url': a.feedUrl,
        'title': 'First Ep',
        'audio_url': 'https://audio/e1',
        'first_seen_at': now.millisecondsSinceEpoch,
      });
      await db.insert('episodes', {
        'id': 'e2',
        'feed_url': a.feedUrl,
        'title': 'Second Ep',
        'audio_url': 'https://audio/e2',
        'first_seen_at': now.millisecondsSinceEpoch,
      });
      final store = SqfliteProgressStore(db, bus);
      await store.save(
        EpisodeState(
          episodeId: 'e1',
          feedUrl: a.feedUrl,
          position: Duration.zero,
          played: true,
          lastPlayedAt: DateTime.utc(2026, 1, 2),
          updatedAt: DateTime.utc(2026, 1, 2),
        ),
      );
      await store.save(
        EpisodeState(
          episodeId: 'e2',
          feedUrl: a.feedUrl,
          position: const Duration(minutes: 5),
          played: false,
          lastPlayedAt: DateTime.utc(2026, 1, 3),
          updatedAt: DateTime.utc(2026, 1, 3),
        ),
      );

      final items = await repo.watchHistory().first;
      expect(items.map((h) => h.episode.id), ['e2', 'e1']);

      await repo.clearHistory(exceptEpisodeId: 'e2');
      final after = await repo.watchHistory().first;
      expect(after.map((h) => h.episode.id), ['e2']);

      await repo.clearHistory();
      expect(await repo.watchHistory().first, isEmpty);
    });

    Future<void> addEpisode(String id, {int inboxState = 0}) =>
        db.insert('episodes', {
          'id': id,
          'feed_url': a.feedUrl,
          'title': id,
          'audio_url': 'https://audio/$id',
          'first_seen_at': 0,
          'inbox_state': inboxState,
        });

    Future<Map<String, Object?>> row(
      String table,
      String key,
      String id,
    ) async =>
        (await db.query(table, where: '$key = ?', whereArgs: [id])).single;

    test('watchHistory leaves out episodes only marked as played', () async {
      await repo.subscribe(a);
      await addEpisode('marked');
      await SqfliteInboxRepository(db, bus, clock: () => now).markPlayed(
        Episode(
          id: 'marked',
          feedUrl: a.feedUrl,
          title: 'marked',
          audioUrl: 'https://audio/marked',
        ),
      );

      expect(await repo.watchHistory().first, isEmpty);
    });

    test('clearHistory keeps played state and position', () async {
      await repo.subscribe(a);
      await addEpisode('done', inboxState: 1);
      await addEpisode('half', inboxState: 1);
      await addEpisode('loaded', inboxState: 1);
      await addEpisode('untouched', inboxState: 1);
      final at = DateTime.utc(2026, 1, 2);
      final store = SqfliteProgressStore(db, bus);
      for (final id in ['done', 'half', 'loaded']) {
        await store.save(
          EpisodeState(
            episodeId: id,
            feedUrl: a.feedUrl,
            position: id == 'done' ? Duration.zero : const Duration(minutes: 5),
            played: id == 'done',
            lastPlayedAt: at,
            updatedAt: at,
          ),
        );
      }
      final inbox = SqfliteInboxRepository(db, bus, clock: () => now);
      final newCounts = <int>[];
      final sub = inbox.watchNewCount().listen(newCounts.add);
      await pumpEventQueue();

      await repo.clearHistory(exceptEpisodeId: 'loaded');
      await pumpEventQueue();

      final done = await row('episode_state', 'episode_id', 'done');
      expect(done['played'], 1);
      expect(done['last_played_at'], isNull);
      expect(done['updated_at'], at.millisecondsSinceEpoch + 1);
      final half = await row('episode_state', 'episode_id', 'half');
      expect(half['played'], 0);
      expect(half['position_ms'], 5 * 60000);
      expect(half['last_played_at'], isNull);
      final loaded = await row('episode_state', 'episode_id', 'loaded');
      expect(loaded['last_played_at'], at.millisecondsSinceEpoch);
      expect(loaded['updated_at'], at.millisecondsSinceEpoch);
      // Cleared episodes do not turn new again; the others are left alone.
      for (final (id, state) in [
        ('done', 0),
        ('half', 0),
        ('loaded', 1),
        ('untouched', 1),
      ]) {
        expect((await row('episodes', 'id', id))['inbox_state'], state);
      }
      expect(newCounts.last, 1);
      await sub.cancel();
    });
  });
}

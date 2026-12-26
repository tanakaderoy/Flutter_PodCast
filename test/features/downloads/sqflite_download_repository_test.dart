import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/downloads/data/sqflite_download_repository.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_mappers.dart';
import 'package:pod_cast_app/features/sync/data/sqflite_sync_store.dart';
import 'package:pod_cast_app/features/sync/domain/sync_records.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/fakes.dart';
import '../../helpers/test_database.dart';

void main() {
  const feed = 'https://feeds.test/a.xml';
  late Database db;
  late TableChangeBus bus;
  late SqfliteDownloadRepository repo;
  late Episode ep1;
  late Episode ep2;

  DownloadInfo info(Episode e, DownloadStatus s, {int done = 0}) =>
      DownloadInfo(
        episodeId: e.id,
        taskId: 't-${e.guid}',
        status: s,
        relativePath: 'episodes/${e.guid}.mp3',
        bytesTotal: 1000,
        bytesDone: done,
        updatedAt: DateTime.utc(2026, 1, 1, 0, 0, done == 0 ? 0 : 1),
      );

  setUp(() async {
    db = await openTestDatabase();
    bus = TableChangeBus();
    repo = SqfliteDownloadRepository(db, bus);
    ep1 = testEpisode(feed, 1);
    ep2 = testEpisode(feed, 2);
    await db.insert('podcasts', {'feed_url': feed, 'title': 'Show'});
    for (final e in [ep1, ep2]) {
      await db.insert('episodes', {
        ...PodcastMappers.episodeRow(e),
        'first_seen_at': 1,
      });
    }
  });

  tearDown(() async {
    await db.close();
    await bus.dispose();
  });

  test('upsert, get, byTaskId and delete round-trip', () async {
    final i = info(
      ep1,
      DownloadStatus.failed,
    ).copyWith(error: DownloadErrorKind.network);
    await repo.upsert(i);
    expect(await repo.get(ep1.id), i);
    expect(await repo.byTaskId('t-g1'), i);
    expect(await repo.byTaskId('nope'), isNull);
    await repo.delete(ep1.id);
    expect(await repo.get(ep1.id), isNull);
  });

  test('usage counts only complete downloads', () async {
    await repo.upsert(info(ep1, DownloadStatus.complete, done: 700));
    await repo.upsert(info(ep2, DownloadStatus.running, done: 300));
    expect(
      await repo.watchUsage().first,
      const DownloadUsage(count: 1, bytes: 700),
    );
  });

  test('usage and playedEpisodeIds follow the played state', () async {
    await repo.upsert(info(ep1, DownloadStatus.complete, done: 700));
    await repo.upsert(info(ep2, DownloadStatus.running, done: 300));
    final seen = <DownloadUsage>[];
    final sub = repo.watchUsage().listen(seen.add);
    await pumpEventQueue();
    expect(seen.last.playedCount, 0);

    for (final e in [ep1, ep2]) {
      await db.insert('episode_state', {
        'episode_id': e.id,
        'feed_url': feed,
        'position_ms': 0,
        'played': 1,
        'updated_at': 1,
      });
    }
    bus.notify({'episode_state'});
    await pumpEventQueue();
    expect(seen.last.playedCount, 1);
    expect(await repo.playedEpisodeIds(), [ep1.id]);
    await sub.cancel();
  });

  test('watchers re-emit after writes', () async {
    final seen = <Map<String, DownloadInfo>>[];
    final sub = repo.watchAll().listen(seen.add);
    await pumpEventQueue();
    await repo.upsert(info(ep1, DownloadStatus.queued));
    await pumpEventQueue();
    expect(seen.first, isEmpty);
    expect(seen.last.keys, [ep1.id]);
    await sub.cancel();
  });

  test('entries join episode and podcast, newest first', () async {
    await repo.upsert(info(ep1, DownloadStatus.queued));
    await repo.upsert(info(ep2, DownloadStatus.complete, done: 5));
    final entries = await repo.watchEntries().first;
    expect(entries.map((e) => e.episode.id), [ep2.id, ep1.id]);
    expect(entries.first.podcast?.title, 'Show');
    expect(entries.first.info.status, DownloadStatus.complete);
  });

  test('per-show queries and cascade on episode delete', () async {
    await repo.upsert(info(ep1, DownloadStatus.complete, done: 5));
    await repo.upsert(info(ep2, DownloadStatus.queued));
    expect(
      await repo.episodeIdsForFeed(feed),
      unorderedEquals([ep1.id, ep2.id]),
    );
    expect(
      await repo.episodeIdsForFeed('http://feeds.test/a.xml'),
      unorderedEquals([ep1.id, ep2.id]),
    );
    expect(await repo.completeCountForFeed(feed), 1);
    expect(await repo.completeCountForFeed('http://feeds.test/a.xml'), 1);
    expect(await repo.downloadCountForFeed('http://feeds.test/a.xml'), 2);
    expect(await repo.completeCountForFeed('other'), 0);
    await db.delete('episodes', where: 'id = ?', whereArgs: [ep1.id]);
    expect(await repo.all(), hasLength(1));
  });

  test('storage breakdown by podcast aggregates complete downloads', () async {
    const feedB = 'https://feeds.test/b.xml';
    final epB = testEpisode(feedB, 1);
    await db.insert('podcasts', {'feed_url': feedB, 'title': 'Beta Show'});
    await db.insert('episodes', {
      ...PodcastMappers.episodeRow(epB),
      'first_seen_at': 1,
    });

    await repo.upsert(info(ep1, DownloadStatus.complete, done: 1200));
    await repo.upsert(info(ep2, DownloadStatus.running, done: 9999));
    await repo.upsert(info(epB, DownloadStatus.complete, done: 2500));

    final usage = await repo.watchStorageByPodcast().first;
    expect(usage, const [
      PodcastStorageUsage(
        feedUrl: feedB,
        title: 'Beta Show',
        episodeCount: 1,
        bytes: 2500,
      ),
      PodcastStorageUsage(
        feedUrl: feed,
        title: 'Show',
        episodeCount: 1,
        bytes: 1200,
      ),
    ]);
  });

  test(
    'completeDownloadSnapshots includes played timestamp and subscription flag',
    () async {
      await db.update(
        'podcasts',
        {'subscribed': 1},
        where: 'feed_url = ?',
        whereArgs: [feed],
      );
      await repo.upsert(info(ep1, DownloadStatus.complete, done: 500));
      await repo.upsert(info(ep2, DownloadStatus.queued));
      await db.insert('episode_state', {
        'episode_id': ep1.id,
        'feed_url': feed,
        'position_ms': 0,
        'played': 1,
        'updated_at': DateTime.utc(2026, 2, 1).millisecondsSinceEpoch,
      });

      final snapshots = await repo.completeDownloadSnapshots();
      expect(snapshots, hasLength(1));
      final snap = snapshots.single;
      expect(snap.episodeId, ep1.id);
      expect(snap.feedUrl, feed);
      expect(snap.isPlayed, isTrue);
      expect(snap.playedAt, DateTime.utc(2026, 2, 1));
      expect(snap.isAutomatic, isFalse);
      expect(snap.isSubscribed, isTrue);
    },
  );

  group('automatic deletion', () {
    Future<void> setState({required bool played, required DateTime at}) =>
        db.insert('episode_state', {
          'episode_id': ep1.id,
          'feed_url': feed,
          'position_ms': 0,
          'played': played ? 1 : 0,
          'updated_at': at.millisecondsSinceEpoch,
        }, conflictAlgorithm: ConflictAlgorithm.replace);

    Future<void> download(DateTime at) => repo.upsert(
      info(ep1, DownloadStatus.complete, done: 5).copyWith(updatedAt: at),
    );

    Future<List<CleanupDecision>> cleanup(DateTime now) async =>
        selectDownloadsToDelete(
          downloads: await repo.completeDownloadSnapshots(),
          now: now,
          autoDeletePlayed: true,
          autoDeleteSince: DateTime.utc(2026),
        );

    /// A played state arriving from another device.
    Future<void> sync(DateTime at, {int positionMs = 0}) =>
        SqfliteSyncStore(db, bus).merge('u', SyncKind.progress, [
          ProgressRecord(
            episodeId: ep1.id,
            feedUrl: feed,
            positionMs: positionMs,
            played: true,
            updatedAt: at.millisecondsSinceEpoch,
          ),
        ]);

    final downloaded = DateTime.utc(2026, 2, 1);
    final after = downloaded.add(const Duration(days: 1));
    final muchLater = DateTime.utc(2100);

    test('the automatic flag is stored', () async {
      await repo.upsert(
        info(ep1, DownloadStatus.complete).copyWith(automatic: true),
      );
      expect((await repo.get(ep1.id))!.automatic, isTrue);
      expect(
        (await repo.completeDownloadSnapshots()).single.isAutomatic,
        isTrue,
      );
    });

    test('a play after the download counts', () async {
      await download(downloaded);
      await setState(played: false, at: downloaded);
      await setState(played: true, at: after);

      expect(await cleanup(muchLater), hasLength(1));
    });

    test('a download of an already played episode stays, also when the '
        'played state changes later', () async {
      await setState(
        played: true,
        at: downloaded.subtract(const Duration(days: 1)),
      );
      await download(downloaded);
      // Saved again as played, and a newer copy from another device.
      await setState(played: true, at: after);
      await sync(after.add(const Duration(days: 1)), positionMs: 7);

      expect(await cleanup(muchLater), isEmpty);
    });

    test('a synced play gets its grace period from when it arrived', () async {
      await download(downloaded);
      await sync(after);
      final arrived = DateTime.now().toUtc();

      expect(await cleanup(arrived.add(const Duration(hours: 23))), isEmpty);
      expect(
        await cleanup(arrived.add(const Duration(hours: 25))),
        hasLength(1),
      );
    });

    test('playing it again starts over', () async {
      await setState(
        played: true,
        at: downloaded.subtract(const Duration(days: 1)),
      );
      await download(downloaded);
      await setState(played: false, at: after);
      expect(await cleanup(muchLater), isEmpty);
      await db.update(
        'episode_state',
        {
          'played': 1,
          'updated_at': after
              .add(const Duration(hours: 1))
              .millisecondsSinceEpoch,
        },
        where: 'episode_id = ?',
        whereArgs: [ep1.id],
      );

      expect(await cleanup(muchLater), hasLength(1));
    });
  });
}

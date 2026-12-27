import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/database/app_database.dart';
import 'package:pod_cast_app/core/database/migrations.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/test_database.dart';

void main() {
  late Database db;
  setUp(() async => db = await openTestDatabase());
  tearDown(() => db.close());

  test('schema creates all tables and indexes', () async {
    final rows = await db.rawQuery(
      "SELECT type, name FROM sqlite_master WHERE type IN ('table','index','trigger')",
    );
    final names = rows.map((r) => r['name']).toSet();
    expect(
      names,
      containsAll([
        'podcasts',
        'episodes',
        'episode_state',
        'queue_entries',
        'downloads',
        'podcast_settings',
        'podcast_speeds',
        'episodes_feed_pub',
        'episodes_pub',
        'downloads_task',
        'downloads_status',
        'episode_chapters',
        'sync_base',
        'sync_cursors',
        'played_marks',
        'episode_state_played_insert',
        'episode_state_played_update',
      ]),
    );
    expect(await db.getVersion(), kSchemaVersion);
  });

  for (final from in [3, 4, 5, 6]) {
    test('upgrading a v$from database adds what is missing and keeps '
        'data', () async {
      sqfliteFfiInit();
      final dir = await Directory.systemTemp.createTemp('podcast_db');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/podcasts.db';
      final factory = databaseFactoryFfiNoIsolate;
      final old = await AppDatabase.open(
        factory: factory,
        path: path,
        version: from,
      );
      await old.insert('podcasts', {
        'feed_url': 'https://a.test/f',
        'title': 'Show',
        'subscribed': 1,
      });
      await old.insert('episodes', {
        'id': 'e',
        'feed_url': 'https://a.test/f',
        'title': 'Episode',
        'audio_url': 'https://a.test/e.mp3',
        'first_seen_at': 0,
      });
      await old.insert('episode_state', {
        'episode_id': 'e',
        'feed_url': 'https://a.test/f',
        'position_ms': 60000,
        'updated_at': 1,
      });
      final chapters = {
        'episode_id': 'e',
        'url': 'https://a.test/c.json',
        'chapters': '[]',
        'fetched_at': 1,
      };
      if (from >= 4) await old.insert('episode_chapters', chapters);
      await old.insert('downloads', {
        'episode_id': 'e',
        'status': 3,
        'updated_at': 1,
      });
      await old.close();

      final db = await AppDatabase.open(factory: factory, path: path);
      addTearDown(db.close);
      expect(await db.getVersion(), kSchemaVersion);
      expect((await db.query('podcasts')).single['subscribed'], 1);
      expect((await db.query('episode_state')).single['position_ms'], 60000);
      expect(
        await db.query('episode_chapters'),
        from >= 4 ? [chapters] : isEmpty,
      );
      expect(await db.query('sync_base'), isEmpty);
      expect(await db.query('sync_cursors'), isEmpty);
      expect(await db.query('podcast_settings'), isEmpty);
      expect(await db.query('podcast_speeds'), isEmpty);
      // What was downloaded before counts as the user's own.
      expect((await db.query('downloads')).single['automatic'], 0);
      // Plays from before are never up for automatic deletion.
      expect(await db.query('played_marks'), isEmpty);
    });
  }

  test('a database that went from 7 back to 6 opens at 7 again', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('podcast_db');
    addTearDown(() => dir.delete(recursive: true));
    Future<Database> open(int version) => AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${dir.path}/podcasts.db',
      version: version,
    );

    final v7 = await open(7);
    await v7.insert('podcasts', {
      'feed_url': 'https://a.test/f',
      'title': 'Show',
    });
    await v7.insert('podcast_speeds', {
      'feed_url': 'https://a.test/f',
      'speed': 1.5,
    });
    await v7.close();

    await (await open(6)).close();

    final again = await open(7);
    addTearDown(again.close);
    expect(await again.getVersion(), 7);
    expect((await again.query('podcast_speeds')).single['speed'], 1.5);
  });

  test('a database that went from 6 back to 5 opens at 6 again', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('podcast_db');
    addTearDown(() => dir.delete(recursive: true));
    Future<Database> open(int version) => AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${dir.path}/podcasts.db',
      version: version,
    );

    final v6 = await open(6);
    await v6.insert('podcasts', {
      'feed_url': 'https://a.test/f',
      'title': 'Show',
    });
    await v6.insert('podcast_settings', {
      'feed_url': 'https://a.test/f',
      'keep_latest': 3,
    });
    await v6.insert('episodes', {
      'id': 'e',
      'feed_url': 'https://a.test/f',
      'title': 'Episode',
      'audio_url': 'https://a.test/e.mp3',
      'first_seen_at': 0,
    });
    await v6.insert('downloads', {
      'episode_id': 'e',
      'status': 3,
      'updated_at': 1,
      'automatic': 1,
    });
    await v6.insert('episode_state', {
      'episode_id': 'e',
      'feed_url': 'https://a.test/f',
      'played': 1,
      'updated_at': 7,
    });
    await v6.close();

    await (await open(5)).close();

    final again = await open(6);
    addTearDown(again.close);
    expect(await again.getVersion(), 6);
    expect((await again.query('podcast_settings')).single['keep_latest'], 3);
    expect((await again.query('downloads')).single['automatic'], 1);
    expect((await again.query('played_marks')).single['played_at'], 7);
  });

  test('a database that went from 5 back to 4 opens at 5 again', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('podcast_db');
    addTearDown(() => dir.delete(recursive: true));
    Future<Database> open(int version) => AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${dir.path}/podcasts.db',
      version: version,
    );
    final base = {'uid': 'u', 'kind': 0, 'record_id': 'r', 'updated_at': 1};
    final cursor = {
      'uid': 'u',
      'kind': 0,
      'pulled_at': 1,
      'reached_at': 2,
      'verify_from': null,
    };

    final v5 = await open(5);
    await v5.insert('sync_base', base);
    await v5.insert('sync_cursors', cursor);
    await v5.close();

    final v4 = await open(4);
    expect(await v4.getVersion(), 4);
    await v4.insert('podcasts', {
      'feed_url': 'https://a.test/f',
      'title': 'Followed on v4',
    });
    await v4.close();

    final again = await open(5);
    addTearDown(again.close);
    expect(await again.getVersion(), 5);
    expect(await again.query('podcasts'), hasLength(1));
    expect(await again.query('sync_base'), [base]);
    expect(await again.query('sync_cursors'), [cursor]);
  });

  test(
    'upgrading a v1 database keeps downloads and adds the indexes',
    () async {
      sqfliteFfiInit();
      final old = await databaseFactoryFfiNoIsolate.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 1,
          singleInstance: false,
          onConfigure: (d) => d.execute('PRAGMA foreign_keys = ON'),
          onCreate: (d, v) => AppDatabase.migrate(d, 0, 1),
        ),
      );
      await old.insert('podcasts', {'feed_url': 'f', 'title': 't'});
      await old.insert('episodes', {
        'id': 'f|1',
        'feed_url': 'f',
        'title': 'e',
        'audio_url': 'https://a',
        'first_seen_at': 1,
      });
      await old.insert('downloads', {
        'episode_id': 'f|1',
        'status': 3,
        'updated_at': 1,
      });
      await AppDatabase.migrate(old, 1, 2);
      expect(await old.query('downloads'), hasLength(1));
      final names = (await old.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'index'",
      )).map((r) => r['name']);
      expect(names, containsAll(['downloads_task', 'downloads_status']));
      await old.close();
    },
  );

  group('v2 -> v3 canonical feed URL migration', () {
    Future<Database> openV2() async {
      sqfliteFfiInit();
      return databaseFactoryFfiNoIsolate.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 2,
          singleInstance: false,
          onConfigure: (d) => d.execute('PRAGMA foreign_keys = ON'),
          onCreate: (d, v) => AppDatabase.migrate(d, 0, 2),
        ),
      );
    }

    test(
      'upgrades http-only show with episodes, state, queue and downloads',
      () async {
        final old = await openV2();
        const httpFeed = 'http://only.example.com/feed.xml';
        const httpsFeed = 'https://only.example.com/feed.xml';
        const untouched = 'https://already.example.com/feed.xml';

        await old.insert('podcasts', {
          'feed_url': httpFeed,
          'title': 'Only HTTP',
          'subscribed': 1,
          'subscribed_at': 100,
          'subscription_updated_at': 150,
        });
        await old.insert('episodes', {
          'id': '$httpFeed|g1',
          'feed_url': httpFeed,
          'guid': 'g1',
          'title': 'Ep 1',
          'audio_url': 'https://cdn.example.com/1.mp3',
          'first_seen_at': 10,
        });
        await old.insert('episode_state', {
          'episode_id': '$httpFeed|g1',
          'feed_url': httpFeed,
          'position_ms': 42000,
          'duration_ms': 120000,
          'played': 0,
          'last_played_at': 200,
          'updated_at': 250,
        });
        await old.insert('queue_entries', {
          'episode_id': '$httpFeed|g1',
          'sort_key': 2.5,
          'added_at': 300,
        });
        await old.insert('downloads', {
          'episode_id': '$httpFeed|g1',
          'task_id': 'task-1',
          'status': 3,
          'file_path': 'episodes/1.mp3',
          'bytes_total': 1000,
          'bytes_done': 1000,
          'updated_at': 400,
        });
        // Non-prefixed episode id stays intact and reparents cleanly.
        await old.insert('episodes', {
          'id': 'legacy-custom-id',
          'feed_url': httpFeed,
          'title': 'Legacy',
          'audio_url': 'https://cdn.example.com/legacy.mp3',
          'first_seen_at': 11,
        });
        // Orphan episode_state (no podcast/episode row, e.g. from sync).
        await old.insert('episode_state', {
          'episode_id': 'http://orphan.example.com/rss|o1',
          'feed_url': 'http://orphan.example.com/rss',
          'position_ms': 5000,
          'updated_at': 500,
        });
        // Already-canonical row stays untouched.
        await old.insert('podcasts', {
          'feed_url': untouched,
          'title': 'Already HTTPS',
          'subscribed': 1,
          'subscribed_at': 50,
        });

        await AppDatabase.migrate(old, 2, 3);
        expect(await old.rawQuery('PRAGMA foreign_key_check'), isEmpty);

        final podcasts = await old.query('podcasts', orderBy: 'feed_url');
        expect(podcasts.map((r) => r['feed_url']), [untouched, httpsFeed]);
        expect(podcasts.last['subscribed'], 1);
        expect(podcasts.last['subscribed_at'], 100);

        final episodes = await old.query('episodes', orderBy: 'id');
        expect(episodes.map((r) => r['id']), [
          '$httpsFeed|g1',
          'legacy-custom-id',
        ]);
        expect(episodes.every((r) => r['feed_url'] == httpsFeed), isTrue);

        final states = await old.query('episode_state', orderBy: 'episode_id');
        expect(states, hasLength(2));
        expect(states[0]['episode_id'], '$httpsFeed|g1');
        expect(states[0]['feed_url'], httpsFeed);
        expect(states[0]['position_ms'], 42000);
        expect(states[1]['episode_id'], 'https://orphan.example.com/rss|o1');
        expect(states[1]['feed_url'], 'https://orphan.example.com/rss');
        expect(states[1]['position_ms'], 5000);

        final queue = await old.query('queue_entries');
        expect(queue.single['episode_id'], '$httpsFeed|g1');
        expect(queue.single['sort_key'], 2.5);

        final downloads = await old.query('downloads');
        expect(downloads.single['episode_id'], '$httpsFeed|g1');
        expect(downloads.single['status'], 3);
        expect(downloads.single['file_path'], 'episodes/1.mp3');

        await old.close();
      },
    );

    test(
      'merges duplicate http, uppercase http:80 and https rows losslessly',
      () async {
        final old = await openV2();
        const httpFeed = 'http://dup.example.com/feed.xml';
        const upperFeed = '  HTTP://DUP.EXAMPLE.COM:80/feed.xml  ';
        const httpsFeed = 'https://dup.example.com/feed.xml';

        // Unrefreshed OPML stub on https (subscribed=1).
        await old.insert('podcasts', {
          'feed_url': httpsFeed,
          'title': httpsFeed,
          'subscribed': 1,
          'subscribed_at': 500,
          'subscription_updated_at': 500,
        });
        // Refreshed http row with full metadata (unfollowed earlier).
        await old.insert('podcasts', {
          'feed_url': httpFeed,
          'itunes_id': 42,
          'title': 'Full Show Title',
          'author': 'Host',
          'description': 'Rich description',
          'artwork_url': 'https://img.example.com/art.jpg',
          'categories': '["News"]',
          'subscribed': 0,
          'subscription_updated_at': 600,
          'last_refreshed_at': 900,
          'http_etag': 'etag-900',
          'http_last_modified': 'Wed, 01 Jan 2025 00:00:00 GMT',
          'sort_order': 3,
        });
        // Third duplicate with earlier subscription timestamp.
        await old.insert('podcasts', {
          'feed_url': upperFeed,
          'title': 'Upper Stub',
          'subscribed': 1,
          'subscribed_at': 200,
          'subscription_updated_at': 200,
        });

        // Overlapping episode: g1 exists on both https and http.
        await old.insert('episodes', {
          'id': '$httpsFeed|g1',
          'feed_url': httpsFeed,
          'guid': 'g1',
          'title': 'Stub Ep 1',
          'audio_url': 'https://cdn.example.com/1.mp3',
          'first_seen_at': 50,
          'inbox_state': 1,
        });
        await old.insert('episodes', {
          'id': '$httpFeed|g1',
          'feed_url': httpFeed,
          'guid': 'g1',
          'title': 'Refreshed Ep 1',
          'description': 'With notes',
          'audio_url': 'https://cdn.example.com/1.mp3',
          'first_seen_at': 10,
          'inbox_state': 2,
        });
        // Disjoint episode only on http.
        await old.insert('episodes', {
          'id': '$httpFeed|g2',
          'feed_url': httpFeed,
          'guid': 'g2',
          'title': 'HTTP Only Ep 2',
          'audio_url': 'https://cdn.example.com/2.mp3',
          'first_seen_at': 20,
        });
        // Episode on both for played state merge.
        await old.insert('episodes', {
          'id': '$httpsFeed|g3',
          'feed_url': httpsFeed,
          'guid': 'g3',
          'title': 'Ep 3',
          'audio_url': 'https://cdn.example.com/3.mp3',
          'first_seen_at': 30,
        });
        await old.insert('episodes', {
          'id': '$httpFeed|g3',
          'feed_url': httpFeed,
          'guid': 'g3',
          'title': 'Ep 3',
          'audio_url': 'https://cdn.example.com/3.mp3',
          'first_seen_at': 30,
        });

        // g1 state: https has untouched pos=0 with newer updated_at; http has pos=90s.
        await old.insert('episode_state', {
          'episode_id': '$httpsFeed|g1',
          'feed_url': httpsFeed,
          'position_ms': 0,
          'duration_ms': 300000,
          'played': 0,
          'updated_at': 1000,
        });
        await old.insert('episode_state', {
          'episode_id': '$httpFeed|g1',
          'feed_url': httpFeed,
          'position_ms': 90000,
          'played': 0,
          'last_played_at': 800,
          'updated_at': 800,
        });
        // g3 state: http is completed (played=1, pos=0); https was mid-play.
        await old.insert('episode_state', {
          'episode_id': '$httpsFeed|g3',
          'feed_url': httpsFeed,
          'position_ms': 50000,
          'played': 0,
          'last_played_at': 400,
          'updated_at': 400,
        });
        await old.insert('episode_state', {
          'episode_id': '$httpFeed|g3',
          'feed_url': httpFeed,
          'position_ms': 0,
          'played': 1,
          'last_played_at': 950,
          'updated_at': 950,
        });

        // Queue conflict on g1: keep smaller sort_key and earlier added_at.
        await old.insert('queue_entries', {
          'episode_id': '$httpsFeed|g1',
          'sort_key': 5.0,
          'added_at': 500,
        });
        await old.insert('queue_entries', {
          'episode_id': '$httpFeed|g1',
          'sort_key': 1.5,
          'added_at': 100,
        });

        // Download conflict on g1: http is complete (3), https is failed (4).
        await old.insert('downloads', {
          'episode_id': '$httpsFeed|g1',
          'task_id': 'failed-task',
          'status': 4,
          'bytes_done': 100,
          'updated_at': 999,
        });
        await old.insert('downloads', {
          'episode_id': '$httpFeed|g1',
          'task_id': 'done-task',
          'status': 3,
          'file_path': 'episodes/g1.mp3',
          'bytes_total': 2000,
          'bytes_done': 2000,
          'updated_at': 500,
        });
        // Download conflict on g3: both active, keep higher bytes_done.
        await old.insert('downloads', {
          'episode_id': '$httpsFeed|g3',
          'task_id': 'active-low',
          'status': 1,
          'bytes_done': 200,
          'updated_at': 900,
        });
        await old.insert('downloads', {
          'episode_id': '$httpFeed|g3',
          'task_id': 'active-high',
          'status': 2,
          'bytes_done': 800,
          'updated_at': 500,
        });

        await AppDatabase.migrate(old, 2, 3);
        expect(await old.rawQuery('PRAGMA foreign_key_check'), isEmpty);

        final pod = (await old.query('podcasts')).single;
        expect(pod['feed_url'], httpsFeed);
        expect(pod['itunes_id'], 42);
        expect(pod['title'], 'Full Show Title');
        expect(pod['author'], 'Host');
        expect(pod['description'], 'Rich description');
        expect(pod['artwork_url'], 'https://img.example.com/art.jpg');
        expect(pod['categories'], '["News"]');
        expect(pod['subscribed'], 1);
        expect(pod['subscribed_at'], 200);
        expect(pod['subscription_updated_at'], 600);
        expect(pod['last_refreshed_at'], 900);
        expect(pod['http_etag'], 'etag-900');
        expect(pod['sort_order'], 3);

        final eps = await old.query('episodes', orderBy: 'id');
        expect(eps.map((r) => r['id']), [
          '$httpsFeed|g1',
          '$httpsFeed|g2',
          '$httpsFeed|g3',
        ]);
        expect(eps[0]['title'], 'Refreshed Ep 1');
        expect(eps[0]['description'], 'With notes');
        expect(eps[0]['first_seen_at'], 10);
        expect(eps[0]['inbox_state'], 2);

        final states = await old.query('episode_state', orderBy: 'episode_id');
        expect(states, hasLength(2));
        expect(states[0]['episode_id'], '$httpsFeed|g1');
        expect(states[0]['position_ms'], 90000);
        expect(states[0]['duration_ms'], 300000);
        expect(states[0]['played'], 0);
        expect(states[0]['last_played_at'], 800);
        expect(states[0]['updated_at'], 1000);
        expect(states[1]['episode_id'], '$httpsFeed|g3');
        expect(states[1]['played'], 1);
        expect(states[1]['position_ms'], 0);
        expect(states[1]['last_played_at'], 950);

        final queue = await old.query('queue_entries');
        expect(queue, hasLength(1));
        expect(queue.single['episode_id'], '$httpsFeed|g1');
        expect(queue.single['sort_key'], 1.5);
        expect(queue.single['added_at'], 100);

        final downloads = await old.query('downloads', orderBy: 'episode_id');
        expect(downloads, hasLength(2));
        expect(downloads[0]['episode_id'], '$httpsFeed|g1');
        expect(downloads[0]['task_id'], 'done-task');
        expect(downloads[0]['status'], 3);
        expect(downloads[1]['episode_id'], '$httpsFeed|g3');
        expect(downloads[1]['task_id'], 'active-high');
        expect(downloads[1]['bytes_done'], 800);

        await old.close();
      },
    );

    test(
      'the latest played or part-way row decides played and position',
      () async {
        final old = await openV2();
        const httpFeed = 'http://replay.example.com/feed.xml';
        const httpsFeed = 'https://replay.example.com/feed.xml';
        for (final feed in [httpFeed, httpsFeed]) {
          await old.insert('podcasts', {
            'feed_url': feed,
            'title': 'Show',
            'subscribed': 1,
          });
        }
        Future<void> state(
          String feed,
          String guid, {
          required int played,
          required int position,
          required int updatedAt,
        }) => old.insert('episode_state', {
          'episode_id': '$feed|$guid',
          'feed_url': feed,
          'played': played,
          'position_ms': position,
          'last_played_at': updatedAt,
          'updated_at': updatedAt,
        });
        // Finished, then replayed half-way.
        await state(httpFeed, 'a', played: 1, position: 0, updatedAt: 100);
        await state(
          httpsFeed,
          'a',
          played: 0,
          position: 1800000,
          updatedAt: 999,
        );
        // Part-way, then finished.
        await state(
          httpFeed,
          'b',
          played: 0,
          position: 1800000,
          updatedAt: 100,
        );
        await state(httpsFeed, 'b', played: 1, position: 0, updatedAt: 999);

        await AppDatabase.migrate(old, 2, 3);

        final states = await old.query('episode_state', orderBy: 'episode_id');
        expect(
          [
            for (final s in states)
              (s['episode_id'], s['played'], s['position_ms']),
          ],
          [('$httpsFeed|a', 0, 1800000), ('$httpsFeed|b', 1, 0)],
        );
        // The "Your shows" row orders by this, joined on the canonical URL.
        final recent = await old.rawQuery(
          'SELECT feed_url, MAX(last_played_at) AS at FROM episode_state '
          'GROUP BY feed_url',
        );
        expect(recent.single, {'feed_url': httpsFeed, 'at': 999});
        await old.close();
      },
    );
  });

  test(
    'v3 -> v6 migration adds podcast_settings and keeps existing data',
    () async {
      sqfliteFfiInit();
      final old = await databaseFactoryFfiNoIsolate.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 3,
          singleInstance: false,
          onConfigure: (d) => d.execute('PRAGMA foreign_keys = ON'),
          onCreate: (d, v) => AppDatabase.migrate(d, 0, 3),
        ),
      );
      const feed = 'https://feeds.example.com/show.xml';
      await old.insert('podcasts', {
        'feed_url': feed,
        'title': 'Show',
        'subscribed': 1,
      });
      await old.insert('episodes', {
        'id': '$feed|1',
        'feed_url': feed,
        'title': 'Ep 1',
        'audio_url': 'https://cdn.example.com/1.mp3',
        'first_seen_at': 1,
      });
      await old.insert('downloads', {
        'episode_id': '$feed|1',
        'status': 3,
        'updated_at': 1,
      });

      await AppDatabase.migrate(old, 3, kSchemaVersion);
      expect(await old.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(await old.query('podcasts'), hasLength(1));
      expect(await old.query('downloads'), hasLength(1));

      await old.insert('podcast_settings', {
        'feed_url': feed,
        'auto_download': 1,
        'keep_latest': 3,
      });
      expect(await old.query('podcast_settings'), hasLength(1));

      await old.delete('podcasts', where: 'feed_url = ?', whereArgs: [feed]);
      expect(await old.query('podcast_settings'), isEmpty);
      await old.close();
    },
  );

  test('foreign keys cascade from podcasts to episodes', () async {
    await db.insert('podcasts', {'feed_url': 'f', 'title': 't'});
    await db.insert('episodes', {
      'id': 'f|1',
      'feed_url': 'f',
      'title': 'e',
      'audio_url': 'https://a',
      'first_seen_at': 1,
    });
    await db.insert('queue_entries', {
      'episode_id': 'f|1',
      'sort_key': 1.0,
      'added_at': 1,
    });
    await db.delete('podcasts');
    expect(await db.query('episodes'), isEmpty);
    expect(await db.query('queue_entries'), isEmpty);
  });

  test('episodes require an existing podcast', () async {
    expect(
      () => db.insert('episodes', {
        'id': 'x|1',
        'feed_url': 'x',
        'title': 'e',
        'audio_url': 'https://a',
        'first_seen_at': 1,
      }),
      throwsA(isA<DatabaseException>()),
    );
  });

  group('TableChangeBus', () {
    test('emits immediately and re-runs on matching notify only', () async {
      final bus = TableChangeBus();
      var calls = 0;
      final values = <int>[];
      final sub = bus
          .watch({'episodes'}, () async => ++calls)
          .listen(values.add);
      await pumpEventQueue();
      expect(values, [1]);

      bus.notify({'podcasts'});
      await pumpEventQueue();
      expect(values, [1]);

      bus.notify({'episodes', 'queue_entries'});
      bus.notify({'episodes'});
      await pumpEventQueue();
      expect(values, [1, 2], reason: 'bursts coalesce');

      bus.notifyAll();
      await pumpEventQueue();
      expect(values, [1, 2, 3]);
      await sub.cancel();
      await bus.dispose();
    });
  });
}

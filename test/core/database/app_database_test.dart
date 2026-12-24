import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/database/app_database.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/test_database.dart';

void main() {
  late Database db;
  setUp(() async => db = await openTestDatabase());
  tearDown(() => db.close());

  test('schema creates all tables and indexes', () async {
    final rows = await db.rawQuery(
      "SELECT type, name FROM sqlite_master WHERE type IN ('table','index')",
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
        'episodes_feed_pub',
        'episodes_pub',
        'downloads_task',
        'downloads_status',
      ]),
    );
    expect(await db.getVersion(), 2);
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

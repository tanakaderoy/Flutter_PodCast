import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/database/app_database.dart';
import 'package:pod_cast_app/core/database/migrations.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_mappers.dart';
import 'package:pod_cast_app/features/queue/data/sqflite_queue_repository.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/fakes.dart';
import '../../helpers/test_database.dart';

const _feed = 'https://feeds.test/a.xml';

final _episodes = [for (var i = 1; i <= 4; i++) testEpisode(_feed, i)];
final _ids = [for (final e in _episodes) e.id];

Future<void> _addEpisodes(Database db) async {
  await db.insert('podcasts', {'feed_url': _feed, 'title': 'Show'});
  for (final Episode e in _episodes) {
    await db.insert('episodes', {
      ...PodcastMappers.episodeRow(e),
      'first_seen_at': 1,
    });
  }
}

void main() {
  late Database db;
  late TableChangeBus bus;
  late SqfliteQueueRepository repo;

  setUp(() async {
    db = await openTestDatabase();
    bus = TableChangeBus();
    repo = SqfliteQueueRepository(db, bus);
    await _addEpisodes(db);
  });
  tearDown(() async {
    await bus.dispose();
    await db.close();
  });

  Future<List<String>> ids() async => [
    for (final i in await repo.items()) i.episode.id,
  ];

  test('append and play next order the queue, moving duplicates', () async {
    await repo.addLast(_ids[0]);
    await repo.addLast(_ids[1]);
    await repo.playNext(_ids[2]);
    expect(await ids(), [_ids[2], _ids[0], _ids[1]]);

    await repo.playNext(_ids[1]);
    expect(await ids(), [_ids[1], _ids[2], _ids[0]]);

    await repo.addLast(_ids[1]);
    expect(await ids(), [_ids[2], _ids[0], _ids[1]]);
  });

  test('items carry the show and saved position', () async {
    await db.insert('episode_state', {
      'episode_id': _ids[0],
      'feed_url': _feed,
      'position_ms': const Duration(minutes: 10).inMilliseconds,
      'updated_at': 1,
    });
    await repo.addLast(_ids[0]);

    final item = (await repo.items()).single;
    expect(item.podcast?.title, 'Show');
    expect(item.startAt, const Duration(minutes: 9, seconds: 58));
    expect(item.remaining, const Duration(minutes: 20));
  });

  test('time left uses the measured length, not the feed one', () async {
    await db.insert('episode_state', {
      'episode_id': _ids[0],
      'feed_url': _feed,
      'position_ms': const Duration(minutes: 10).inMilliseconds,
      'duration_ms': const Duration(minutes: 40).inMilliseconds,
      'updated_at': 1,
    });
    await repo.addLast(_ids[0]);

    final item = (await repo.items()).single;
    expect(item.remaining, const Duration(minutes: 30));
  });

  test('remove returns a slot that restore puts back in place', () async {
    for (final id in _ids) {
      await repo.addLast(id);
    }
    final slot = await repo.remove(_ids[1]);
    expect(await ids(), [_ids[0], _ids[2], _ids[3]]);
    expect(await repo.remove(_ids[1]), isNull);

    await repo.restore([slot!]);
    expect(await ids(), _ids);
  });

  test('undo after reordering keeps the order made since', () async {
    for (final id in _ids) {
      await repo.addLast(id);
    }
    final slot = await repo.remove(_ids[1]);
    await repo.reorder([_ids[3], _ids[2], _ids[0]]);
    await repo.restore([slot!]);
    // Back behind the episode it followed.
    expect(await ids(), [_ids[3], _ids[2], _ids[0], _ids[1]]);
  });

  test('undo after play next puts it back after its neighbour', () async {
    for (final id in _ids.take(3)) {
      await repo.addLast(id);
    }
    final slot = await repo.remove(_ids[1]);
    await repo.playNext(_ids[2]);
    await repo.restore([slot!]);
    expect(await ids(), [_ids[2], _ids[0], _ids[1]]);
  });

  test('undo of Clear goes ahead of what was added since', () async {
    for (final id in _ids.take(3)) {
      await repo.addLast(id);
    }
    final slots = await repo.clear();
    await repo.addLast(_ids[3]);
    await repo.restore(slots);
    expect(await ids(), _ids);
  });

  test('reorder moves only the listed episodes', () async {
    for (final id in _ids) {
      await repo.addLast(id);
    }
    await repo.reorder([_ids[3], _ids[0], _ids[2]]);
    expect(await ids(), [_ids[3], _ids[1], _ids[0], _ids[2]]);
  });

  test('clear empties the queue and can be undone', () async {
    for (final id in _ids) {
      await repo.addLast(id);
    }
    final slots = await repo.clear();
    expect(await ids(), isEmpty);
    await repo.restore(slots);
    expect(await ids(), _ids);
  });

  test('watch emits the queue again after every change', () async {
    final seen = <int>[];
    final sub = repo.watch().listen((items) => seen.add(items.length));
    await pumpEventQueue();
    await repo.addLast(_ids[0]);
    await pumpEventQueue();
    await repo.remove(_ids[0]);
    await pumpEventQueue();
    await sub.cancel();
    expect(seen, [0, 1, 0]);
  });

  test('the queue survives reopening the database', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('queue_test');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/queue.db';
    Future<Database> open() =>
        AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: path);

    final before = await open();
    await _addEpisodes(before);
    final writer = SqfliteQueueRepository(before, bus);
    await writer.addLast(_ids[0]);
    await writer.playNext(_ids[1]);
    await before.close();

    final after = await open();
    addTearDown(after.close);
    final items = await SqfliteQueueRepository(after, bus).items();
    expect([for (final i in items) i.episode.id], [_ids[1], _ids[0]]);
  });

  test('a database upgraded from the first schema takes a queue', () async {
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
    addTearDown(old.close);
    await AppDatabase.migrate(old, 1, kSchemaVersion);
    await _addEpisodes(old);
    final upgraded = SqfliteQueueRepository(old, bus);
    await upgraded.addLast(_ids[0]);
    expect((await upgraded.items()).single.episode.id, _ids[0]);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/player/data/sqflite_progress_store.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/test_database.dart';

void main() {
  late Database db;
  late TableChangeBus bus;
  late SqfliteProgressStore store;

  setUp(() async {
    db = await openTestDatabase();
    bus = TableChangeBus();
    store = SqfliteProgressStore(db, bus);
    await db.insert('podcasts', {'feed_url': 'f', 'title': 'Show'});
    for (final n in [1, 2]) {
      await db.insert('episodes', {
        'id': 'f|$n',
        'feed_url': 'f',
        'title': 'E$n',
        'audio_url': 'https://a/$n.mp3',
        'first_seen_at': 0,
      });
    }
  });
  tearDown(() async {
    await bus.dispose();
    await db.close();
  });

  EpisodeState state(String id, int pos, int at) => EpisodeState(
    episodeId: id,
    feedUrl: 'f',
    position: Duration(seconds: pos),
    duration: const Duration(minutes: 10),
    lastPlayedAt: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
  );

  test('save upserts and load reads back', () async {
    await store.save(state('f|1', 10, 1000));
    await store.save(state('f|1', 20, 2000));
    expect(await store.load('f|1'), state('f|1', 20, 2000));
    expect(await store.load('f|2'), isNull);
  });

  test('save notifies episode_state watchers', () async {
    final events = <Set<String>>[];
    var runs = 0;
    final sub = bus
        .watch({'episode_state'}, () async => ++runs)
        .listen((_) => events.add({}));
    await pumpEventQueue();
    await store.save(state('f|1', 10, 1000));
    await pumpEventQueue();
    expect(runs, 2);
    await sub.cancel();
  });

  test('lastPlayed returns the most recent episode with podcast', () async {
    expect(await store.lastPlayed(), isNull);
    await store.save(state('f|1', 10, 1000));
    await store.save(state('f|2', 30, 5000));
    final last = await store.lastPlayed();
    expect(last!.$1.id, 'f|2');
    expect(last.$2!.title, 'Show');
    expect(last.$3.position, const Duration(seconds: 30));
  });
}

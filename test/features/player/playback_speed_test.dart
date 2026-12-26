import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/downloads/data/sqflite_podcast_settings_repository.dart';
import 'package:pod_cast_app/features/player/data/sqflite_show_speed_store.dart';
import 'package:pod_cast_app/features/player/domain/playback_speed.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/fakes.dart';
import '../../helpers/test_database.dart';

class _BrokenStore extends FakeShowSpeedStore {
  @override
  Future<double?> load(String feedUrl) async => throw Exception('disk');
}

void main() {
  const feed = 'https://feeds.test/a.xml';

  group('resolvePlaybackSpeed', () {
    test('a show without its own speed uses the default', () {
      expect(resolvePlaybackSpeed(defaultSpeed: 1.2), 1.2);
    });

    test('the speed of the show wins, also when it is 1.0', () {
      expect(resolvePlaybackSpeed(defaultSpeed: 1.2, showSpeed: 2), 2);
      expect(resolvePlaybackSpeed(defaultSpeed: 1.2, showSpeed: 1), 1);
    });

    test('stays within what the player supports', () {
      expect(resolvePlaybackSpeed(defaultSpeed: 1, showSpeed: 9), 3);
      expect(resolvePlaybackSpeed(defaultSpeed: 0), 0.5);
    });
  });

  group('PlaybackSpeeds', () {
    test('follows changes of the default and of the show', () async {
      var defaultSpeed = 1.0;
      final store = FakeShowSpeedStore();
      final speeds = PlaybackSpeeds(
        defaultSpeed: () => defaultSpeed,
        shows: store,
      );
      expect(await speeds.forShow(feed), 1);
      defaultSpeed = 1.5;
      expect(await speeds.forShow(feed), 1.5);
      expect(await speeds.forShow(null), 1.5);
      await store.save(feed, 2);
      expect(await speeds.forShow(feed), 2);
      expect(await speeds.forShow(null), 1.5);
    });

    test('uses the default when the speed cannot be read', () async {
      final speeds = PlaybackSpeeds(
        defaultSpeed: () => 1.5,
        shows: _BrokenStore(),
      );
      expect(await speeds.forShow(feed), 1.5);
    });
  });

  group('SqfliteShowSpeedStore', () {
    late Database db;
    late TableChangeBus bus;
    late SqfliteShowSpeedStore store;

    setUp(() async {
      db = await openTestDatabase();
      bus = TableChangeBus();
      store = SqfliteShowSpeedStore(db, bus);
      await db.insert('podcasts', {'feed_url': feed, 'title': 'Show'});
    });
    tearDown(() async {
      await bus.dispose();
      await db.close();
    });

    test('saves, replaces and clears, and tells watchers', () async {
      final seen = <double?>[];
      final sub = store.watch(feed).listen(seen.add);
      addTearDown(sub.cancel);
      await pumpEventQueue();
      for (final speed in [1.5, 2.0, null]) {
        await store.save(feed, speed);
        expect(await store.load(feed), speed);
        await pumpEventQueue();
      }
      expect(seen, [null, 1.5, 2.0, null]);
    });

    test('finds a show by its http address too', () async {
      await store.save('http://feeds.test/a.xml', 1.5);
      expect(await store.load(feed), 1.5);
    });

    test('changing download settings keeps the speed', () async {
      final settings = SqflitePodcastSettingsRepository(db, bus);
      await store.save(feed, 1.5);
      await settings.setAutoDownload(feed, true);
      await settings.setAutoDownload(feed, null);
      expect(await store.load(feed), 1.5);
    });
  });
}

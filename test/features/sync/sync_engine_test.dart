import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/inbox/data/sqflite_inbox_repository.dart';
import 'package:pod_cast_app/features/library/data/sqflite_library_repository.dart';
import 'package:pod_cast_app/features/player/data/sqflite_progress_store.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_mappers.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:pod_cast_app/features/sync/data/sqflite_sync_store.dart';
import 'package:pod_cast_app/features/sync/data/sync_engine.dart';
import 'package:pod_cast_app/features/sync/domain/sync_records.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/fake_remote_sync_store.dart';
import '../../helpers/fakes.dart';
import '../../helpers/test_database.dart';

const _feed = 'https://feeds.test/a.xml';
const _uid = 'u1';
final _episode = testEpisode(_feed, 1);

/// One phone: its own database and clock.
class _Device {
  _Device._(this.db, this.cloud);

  static Future<_Device> open(FakeRemoteSyncStore cloud) async {
    final device = _Device._(await openSeparateTestDatabase(), cloud);
    addTearDown(device.db.close);
    return device;
  }

  final Database db;
  final FakeRemoteSyncStore cloud;
  final bus = TableChangeBus();
  final merged = <SyncRecord>[];
  int now = 0;

  DateTime clock() => DateTime.fromMillisecondsSinceEpoch(now, isUtc: true);

  late final library = SqfliteLibraryRepository(db, bus, clock: clock);
  late final inbox = SqfliteInboxRepository(db, bus, clock: clock);
  late final store = SqfliteSyncStore(db, bus, clock: clock);
  late final engine = SyncEngine(
    store,
    cloud,
    onMerged: (_, records) => merged.addAll(records),
  );

  Future<void> sync({int? at, String uid = _uid}) {
    if (at != null) now = at;
    return engine.sync(uid);
  }

  Future<void> follow({required int at, String feed = _feed}) {
    now = at;
    return library.subscribe(Podcast(feedUrl: feed, title: 'Show'));
  }

  Future<void> unfollow({required int at}) {
    now = at;
    return library.unsubscribe(_feed);
  }

  Future<void> addEpisode() => db.insert('episodes', {
    ...PodcastMappers.episodeRow(_episode),
    'first_seen_at': 0,
  });

  Future<void> listen(Duration position, {required int at}) =>
      SqfliteProgressStore(db, bus).save(
        EpisodeState(
          episodeId: _episode.id,
          feedUrl: _feed,
          position: position,
          lastPlayedAt: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
          updatedAt: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
        ),
      );

  Future<EpisodeState?> state() => inbox.state(_episode.id);
  Future<List<String>> follows() async => [
    for (final p in await library.subscriptions()) p.feedUrl,
  ];
}

const _min = Duration(minutes: 1);

void main() {
  late FakeRemoteSyncStore cloud;
  late _Device a;
  late _Device b;

  setUp(() async {
    cloud = FakeRemoteSyncStore();
    a = await _Device.open(cloud);
    b = await _Device.open(cloud);
  });

  group('first sign-in', () {
    test('merges both sides without losing anything', () async {
      await a.follow(at: 100);
      await a.listen(_min * 10, at: 110);
      await a.sync(at: 200);

      await b.follow(at: 150, feed: 'https://feeds.test/b.xml');
      await b.sync(at: 300);
      await a.sync(at: 400);

      const both = {_feed, 'https://feeds.test/b.xml'};
      expect((await a.follows()).toSet(), both);
      expect((await b.follows()).toSet(), both);
      expect((await b.state())!.position, _min * 10);
    });

    test('newer cloud data is not overwritten by older local data', () async {
      await a.listen(_min * 40, at: 500);
      await a.sync(at: 500);
      await b.listen(_min * 5, at: 100);
      await b.sync(at: 600);
      expect((await b.state())!.position, _min * 40);
      expect(cloud.progress(_uid, _episode.id)!.positionMs, 40 * 60000);
    });

    test('an episode opened for a moment does not reset progress', () async {
      await a.listen(_min * 40, at: 100);
      await a.sync(at: 100);
      await b.listen(const Duration(seconds: 2), at: 900);
      await b.sync(at: 1000);
      await a.sync(at: 1100);
      expect((await a.state())!.position, _min * 40);
      expect((await b.state())!.position, _min * 40);
    });

    test('progress here beats a blank newer record in the cloud', () async {
      await a.listen(const Duration(seconds: 2), at: 900);
      await a.sync(at: 900);
      await b.listen(_min * 40, at: 100);
      await b.sync(at: 1000);
      await a.sync(at: 1100);
      expect((await a.state())!.position, _min * 40);
    });

    test('a fresh install gets everything back', () async {
      await a.follow(at: 100);
      await a.listen(_min * 10, at: 110);
      await a.sync(at: 200);
      await b.sync(at: 300);
      expect(await b.follows(), [_feed]);
      final state = (await b.state())!;
      expect(state.position, _min * 10);
      expect(state.lastPlayedAt!.millisecondsSinceEpoch, 110);
      expect(b.merged, hasLength(2));
    });
  });

  group('clearing history', () {
    test('uploads the cleared records and they stay cleared', () async {
      await a.listen(_min * 10, at: 100);
      await a.sync(at: 200);
      await b.sync(at: 300);

      a.now = 900;
      await a.library.clearHistory();
      final pending = await a.store.pending(_uid, SyncKind.progress);
      final record = pending.single as ProgressRecord;
      expect(record.lastPlayedAt, isNull);
      expect(record.positionMs, 10 * 60000);
      expect(record.updatedAt, 101);

      // The old version arriving again does not bring the history back.
      await a.store.merge(_uid, SyncKind.progress, [
        cloud.progress(_uid, _episode.id)!,
      ]);
      expect((await a.state())!.lastPlayedAt, isNull);

      await a.sync(at: 1000);
      await b.sync(at: 1100);
      expect(cloud.progress(_uid, _episode.id)!.lastPlayedAt, isNull);
      final other = (await b.state())!;
      expect(other.lastPlayedAt, isNull);
      expect(other.position, _min * 10);
    });

    test('stays cleared when the account is merged anew', () async {
      await a.listen(_min * 10, at: 100);
      await a.sync(at: 200);
      await a.library.clearHistory();
      await a.store.forget(_uid, SyncKind.progress);
      await a.sync(at: 300);
      expect((await a.state())!.lastPlayedAt, isNull);
      expect(cloud.progress(_uid, _episode.id)!.lastPlayedAt, isNull);
    });

    test('newer listening on another device still wins', () async {
      await a.listen(_min * 10, at: 100);
      await a.sync(at: 200);
      await b.sync(at: 300);
      await b.listen(_min * 20, at: 400);
      await b.sync(at: 500);

      await a.library.clearHistory();
      await a.sync(at: 600);
      final state = (await a.state())!;
      expect(state.position, _min * 20);
      expect(state.lastPlayedAt!.millisecondsSinceEpoch, 400);
    });
  });

  group('unfollowing', () {
    test('reaches other devices and is not undone by them', () async {
      await a.follow(at: 100);
      await a.sync(at: 100);
      await b.sync(at: 200);
      await a.unfollow(at: 300);
      await a.sync(at: 300);
      await b.sync(at: 400);
      expect(await b.follows(), isEmpty);
      await b.sync(at: 500);
      await a.sync(at: 600);
      expect(await a.follows(), isEmpty);
      expect(cloud.subscription(_uid, _feed)!.subscribed, isFalse);
    });

    test('an older follow signing in later stays unfollowed', () async {
      await b.follow(at: 50);
      await a.follow(at: 100);
      await a.sync(at: 200);
      await a.unfollow(at: 300);
      await a.sync(at: 300);
      await b.sync(at: 400);
      expect(await b.follows(), isEmpty);
    });

    test(
      'while signed out does not remove the show from the account',
      () async {
        await a.follow(at: 100);
        await a.sync(at: 100);
        await b.follow(at: 50);
        await b.unfollow(at: 900);
        await b.sync(at: 1000);
        await a.sync(at: 1100);
        expect(await a.follows(), [_feed]);
        expect(await b.follows(), [_feed]);
        expect(cloud.subscription(_uid, _feed)!.subscribed, isTrue);
      },
    );

    test('before the first sign-in is not uploaded', () async {
      await b.follow(at: 50);
      await b.unfollow(at: 900);
      await b.sync(at: 1000);
      expect(cloud.subscription(_uid, _feed), isNull);
      await a.follow(at: 100);
      await a.sync(at: 1100);
      expect(await a.follows(), [_feed]);
    });

    test('while signed out, after a sync, still counts', () async {
      await a.follow(at: 100);
      await a.sync(at: 100);
      await a.unfollow(at: 500);
      await a.sync(at: 600);
      expect(cloud.subscription(_uid, _feed)!.subscribed, isFalse);
    });

    test('following again later wins', () async {
      await a.follow(at: 100);
      await a.sync(at: 100);
      await b.sync(at: 200);
      await a.unfollow(at: 300);
      await a.sync(at: 300);
      await b.unfollow(at: 350);
      await b.follow(at: 400);
      await b.sync(at: 400);
      await a.sync(at: 500);
      expect(await a.follows(), [_feed]);
    });

    test('of a show unknown here adds nothing', () async {
      await a.follow(at: 100);
      await a.sync(at: 100);
      await a.unfollow(at: 200);
      await a.sync(at: 200);
      await b.sync(at: 300);
      expect(await b.db.query('podcasts'), isEmpty);
    });
  });

  test('only changed records are uploaded, and pulled ones not back', () async {
    await a.follow(at: 100);
    await a.listen(_min, at: 100);
    await a.sync(at: 100);
    expect(cloud.pushes, hasLength(2));
    await a.sync(at: 200);
    await b.sync(at: 300);
    await b.sync(at: 400);
    expect(cloud.pushes, hasLength(2));
    await a.listen(_min * 2, at: 500);
    await a.sync(at: 500);
    expect(cloud.pushes.last, [_episode.id]);
    expect(cloud.pushes, hasLength(3));
  });

  test('a change uploaded late by an offline device is not missed', () async {
    await a.listen(_min, at: 100);
    await b.follow(at: 200);
    await b.sync(at: 900);
    // Written before b last synced, uploaded after.
    await a.sync(at: 1000);
    await b.sync(at: 1100);
    expect((await b.state())!.position, _min);
  });

  test('a version written between pull and push is kept', () async {
    await a.listen(_min, at: 100);
    cloud.beforePush = () async {
      cloud
        ..beforePush = null
        ..put(
          _uid,
          ProgressRecord(
            episodeId: _episode.id,
            feedUrl: _feed,
            positionMs: 600000,
            played: false,
            updatedAt: 500,
          ),
        );
    };
    await a.sync(at: 600);
    expect(cloud.progress(_uid, _episode.id)!.positionMs, 600000);
    expect((await a.state())!.position, _min * 10);
  });

  test('a change made while uploading goes up next time', () async {
    await a.listen(_min, at: 100);
    cloud.beforePush = () async {
      cloud.beforePush = null;
      await a.listen(_min * 2, at: 150);
    };
    await a.sync(at: 200);
    expect((await a.state())!.position, _min * 2);
    await a.sync(at: 300);
    expect(cloud.progress(_uid, _episode.id)!.positionMs, 120000);
  });

  group('undoing a mark that was already uploaded', () {
    test('restores the earlier progress everywhere', () async {
      await a.follow(at: 10);
      await a.addEpisode();
      await a.listen(_min * 5, at: 100);
      await a.sync(at: 100);
      a.now = 200;
      final mark = await a.inbox.markPlayed(_episode);
      await a.sync(at: 200);
      await b.sync(at: 250);
      expect((await b.state())!.played, isTrue);
      await a.inbox.undoMarks({_episode.id: mark});
      await a.sync(at: 300);
      await b.sync(at: 400);
      for (final device in [a, b]) {
        expect((await device.state())!.played, isFalse);
        expect((await device.state())!.position, _min * 5);
      }
    });

    test('works for an episode that had no progress', () async {
      await a.follow(at: 10);
      await a.addEpisode();
      a.now = 200;
      final mark = await a.inbox.markPlayed(_episode);
      await a.sync(at: 200);
      await a.inbox.undoMarks({_episode.id: mark});
      await a.sync(at: 300);
      await b.sync(at: 400);
      expect((await a.state())!.played, isFalse);
      expect((await b.state())!.played, isFalse);
    });
  });

  test('a change after a sync wins over a device with a fast clock', () async {
    await a.listen(_min, at: 1000000);
    await a.sync(at: 1000000);
    await b.sync(at: 200);
    await b.listen(_min * 3, at: 300);
    await b.sync(at: 300);
    await a.sync(at: 1000100);
    expect((await a.state())!.position, _min * 3);
  });

  test('offline changes stay pending until the connection is back', () async {
    await a.follow(at: 100);
    cloud.offline = true;
    await expectLater(a.sync(), throwsA(isA<NetworkFailure>()));
    expect(await a.follows(), [_feed]);
    cloud.offline = false;
    await a.sync();
    expect(cloud.subscription(_uid, _feed)!.subscribed, isTrue);
  });

  test('a large library goes up in small transactions', () async {
    for (var i = 0; i < 60; i++) {
      await a.follow(at: 100 + i, feed: 'https://feeds.test/$i.xml');
    }
    await a.sync();
    expect(cloud.pushes.map((p) => p.length), everyElement(lessThan(26)));
    await b.sync();
    expect(await b.follows(), hasLength(60));
  });

  group('reads', () {
    const minute = 60000;

    test(
      'a large upload is read back at most twice, not on every start',
      () async {
        for (var i = 0; i < 100; i++) {
          await a.follow(at: 100 + i, feed: 'https://feeds.test/$i.xml');
        }
        await a.sync(at: 1000);
        // What the listener or the next start delivers.
        await a.sync(at: 2000);
        expect(cloud.reads, 100);

        // Coming back several times within the first minutes.
        for (var i = 1; i <= 10; i++) {
          await a.sync(at: 2000 + i * 1000);
        }
        expect(cloud.reads, lessThan(100 + 11));

        for (var i = 0; i < 50; i++) {
          await a.sync(at: 5 * minute + i * 60 * minute);
        }
        // One more full read, then the newest document each time.
        expect(cloud.reads, lessThan(200 + 65));
      },
    );

    test('a write that became visible late is still found', () async {
      cloud.put(
        _uid,
        const SubscriptionRecord(
          feedUrl: 'https://feeds.test/x.xml',
          title: 'X',
          subscribed: true,
          updatedAt: 50,
        ),
        at: 500000,
      );
      await a.sync(at: 1000);
      cloud.put(
        _uid,
        const SubscriptionRecord(
          feedUrl: _feed,
          title: 'Show',
          subscribed: true,
          updatedAt: 60,
        ),
        at: 499000,
      );
      await a.sync(at: 2000);
      expect(await a.follows(), hasLength(1));
      await a.sync(at: 1000 + 2 * minute);
      expect(await a.follows(), hasLength(2));
    });

    test('a clock set back only delays the second read', () async {
      await a.follow(at: 100);
      await a.sync(at: 100 * minute);
      await a.sync(at: 101 * minute);
      await a.sync(at: 5 * minute);
      await a.sync(at: 8 * minute);
      expect(
        (await a.store.cursor(_uid, SyncKind.subscription))!.verifyFrom,
        isNull,
      );
    });
  });

  test('after the backup was deleted, a device backs up again', () async {
    await a.follow(at: 100);
    await a.sync(at: 100);
    await b.sync(at: 200);
    await a.engine.deleteCloud(_uid);
    expect(cloud.subscription(_uid, _feed), isNull);
    expect(await a.follows(), [_feed]);
    await b.sync(at: 300);
    expect(await b.follows(), [_feed]);
    expect(cloud.subscription(_uid, _feed)!.subscribed, isTrue);
  });

  test('accounts are kept apart', () async {
    await a.follow(at: 100);
    await a.sync(at: 100);
    await a.sync(at: 200, uid: 'u2');
    expect(cloud.subscription('u2', _feed), isNotNull);
    await b.sync(at: 300, uid: 'u3');
    expect(await b.follows(), isEmpty);
  });

  test('stops before touching anything once inactive', () async {
    await a.follow(at: 100);
    await a.engine.sync(_uid, active: () => false);
    expect(cloud.pushes, isEmpty);
  });
}

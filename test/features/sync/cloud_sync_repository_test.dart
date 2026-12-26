import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/library/data/sqflite_library_repository.dart';
import 'package:pod_cast_app/features/player/data/sqflite_progress_store.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:pod_cast_app/features/sync/data/cloud_sync_repository.dart';
import 'package:pod_cast_app/features/sync/data/sqflite_sync_store.dart';
import 'package:pod_cast_app/features/sync/data/sync_engine.dart';
import 'package:pod_cast_app/features/sync/domain/sync_records.dart';
import 'package:pod_cast_app/features/sync/domain/sync_repository.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/fake_remote_sync_store.dart';
import '../../helpers/test_database.dart';

const _feed = 'https://feeds.test/a.xml';
const _show = Podcast(feedUrl: _feed, title: 'Show');

/// Tests run in fake time ([WidgetTester.pump]).
class _App {
  _App(this.tester, this.db);

  static Future<_App> start(
    WidgetTester tester, {
    String? uid = 'u1',
    bool offline = false,
  }) async {
    final app = _App(tester, await openSeparateTestDatabase());
    app.cloud.offline = offline;
    app.sync;
    app.statuses = [];
    app._statusSub = app.sync.status.listen(app.statuses.add);
    app.users.add(uid);
    await app.wait(Duration.zero);
    return app;
  }

  final WidgetTester tester;
  final Database db;
  final cloud = FakeRemoteSyncStore();
  final bus = TableChangeBus();
  final users = StreamController<String?>();
  final prefs = AppPreferences(InMemoryKeyValueStore());
  late List<SyncStatus> statuses;
  late StreamSubscription<void> _statusSub;

  DateTime clock() => tester.binding.clock.now();
  late final library = SqfliteLibraryRepository(db, bus, clock: clock);
  late final sync = CloudSyncRepository(
    engine: SyncEngine(SqfliteSyncStore(db, bus, clock: clock), cloud),
    prefs: prefs,
    bus: bus,
    uids: users.stream,
    clock: clock,
  );

  /// Passes [time], then lets database work finish.
  Future<void> wait(Duration time) async {
    await tester.pump(time);
    for (var i = 0; i < 20; i++) {
      await tester.pump();
    }
  }

  Future<void> listen(int seconds) => SqfliteProgressStore(db, bus).save(
    EpisodeState(
      episodeId: 'e',
      feedUrl: _feed,
      position: Duration(seconds: seconds),
      updatedAt: clock(),
    ),
  );

  int get progressPushes =>
      cloud.pushes.where((ids) => ids.contains('e')).length;

  Future<void> close() async {
    unawaited(_statusSub.cancel());
    unawaited(sync.dispose());
    unawaited(users.close());
    await wait(Duration.zero);
    await db.close();
  }
}

void main() {
  const settle = Duration(seconds: 3);

  testWidgets('uploads soon after a change, wherever it was made', (t) async {
    final app = await _App.start(t);
    await app.library.subscribe(_show);
    await app.wait(settle);
    expect(app.cloud.subscription('u1', _feed)!.subscribed, isTrue);
    expect(app.statuses.last.phase, SyncPhase.idle);
    expect(app.prefs.lastSyncedAt('u1'), isNotNull);
    await app.close();
  });

  testWidgets('positions go up every 30 s while playing, at once on pause', (
    t,
  ) async {
    final app = await _App.start(t);
    app.sync.setPlaying(true);
    for (var s = 5; s <= 120; s += 5) {
      await app.listen(s);
      await app.wait(const Duration(seconds: 5));
    }
    expect(app.progressPushes, inInclusiveRange(3, 5));

    await app.listen(121);
    app.sync.setPlaying(false);
    await app.wait(settle);
    expect(app.cloud.progress('u1', 'e')!.positionMs, 121000);
    await app.close();
  });

  testWidgets('shows changes from another device while on screen', (t) async {
    final app = await _App.start(t);
    app.cloud.put(
      'u1',
      const SubscriptionRecord(
        feedUrl: _feed,
        title: 'Show',
        subscribed: true,
        updatedAt: 5,
      ),
    );
    await app.wait(Duration.zero);
    expect(await app.library.subscriptions(), hasLength(1));
    expect(app.cloud.pushes, isEmpty);

    app.sync.setForeground(false);
    await app.wait(settle);
    expect(app.cloud.watchers, 0);
    app.sync.setForeground(true);
    await app.wait(settle);
    expect(app.cloud.watchers, 2);
    await app.close();
  });

  testWidgets('offline changes go up when the connection is back', (t) async {
    final app = await _App.start(t, offline: true);
    await app.library.subscribe(_show);
    await app.wait(settle);
    expect(app.statuses.last.offline, isTrue);
    expect(app.cloud.pushes, isEmpty);

    app.cloud.offline = false;
    await app.wait(const Duration(minutes: 1));
    expect(app.cloud.subscription('u1', _feed)!.subscribed, isTrue);
    expect(app.statuses.last.phase, SyncPhase.idle);
    await app.close();
  });

  testWidgets('playing offline does not try with every saved position', (
    t,
  ) async {
    final app = await _App.start(t, offline: true);
    app.sync.setPlaying(true);
    for (var s = 5; s <= 300; s += 5) {
      await app.listen(s);
      await app.wait(const Duration(seconds: 5));
    }
    expect(app.cloud.calls, lessThan(20));
    await app.close();
  });

  testWidgets('a refused sync is reported and tried again', (t) async {
    final app = await _App.start(t);
    app.cloud.failure = const UnexpectedFailure('permission-denied');
    await app.library.subscribe(_show);
    await app.wait(settle);
    expect(app.statuses.last.phase, SyncPhase.error);
    expect(app.statuses.last.offline, isFalse);
    app.cloud.failure = null;
    await app.wait(const Duration(minutes: 1));
    expect(app.statuses.last.phase, SyncPhase.idle);
    await app.close();
  });

  testWidgets('signed out, nothing leaves the device', (t) async {
    final app = await _App.start(t, uid: null);
    await app.library.subscribe(_show);
    await app.wait(const Duration(minutes: 5));
    expect(app.cloud.fetches, 0);
    expect(app.cloud.pushes, isEmpty);
    expect(app.statuses.last, SyncStatus.disabled);
    await app.close();
  });

  testWidgets('signing out stops syncing and keeps local data', (t) async {
    final app = await _App.start(t);
    await app.library.subscribe(_show);
    await app.wait(settle);
    app.users.add(null);
    await app.wait(settle);
    expect(app.cloud.watchers, 0);
    await app.library.unsubscribe(_feed);
    await app.library.subscribe(_show);
    await app.wait(const Duration(minutes: 1));
    expect(app.cloud.pushes, hasLength(1));
    expect(await app.library.subscriptions(), hasLength(1));

    app.users.add('u1');
    await app.wait(settle);
    expect(app.cloud.pushes, hasLength(2));
    await app.close();
  });

  testWidgets('deleting cloud data uploads nothing until the next sign-in', (
    t,
  ) async {
    final app = await _App.start(t);
    await app.library.subscribe(_show);
    await app.wait(settle);
    final deletion = app.sync.deleteCloudData();
    await app.wait(Duration.zero);
    expect((await deletion).isOk, isTrue);
    await app.listen(50);
    await app.wait(const Duration(minutes: 1));
    expect(app.cloud.subscription('u1', _feed), isNull);
    expect(app.cloud.progress('u1', 'e'), isNull);
    expect(await app.library.subscriptions(), hasLength(1));

    app.users
      ..add(null)
      ..add('u1');
    await app.wait(settle);
    expect(app.cloud.subscription('u1', _feed), isNotNull);
    await app.close();
  });
}

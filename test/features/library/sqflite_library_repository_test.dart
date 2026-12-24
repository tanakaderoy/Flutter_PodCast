import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/library/data/sqflite_library_repository.dart';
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
}

import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/discover/data/sqflite_continue_listening_repository.dart';
import 'package:pod_cast_app/features/discover/domain/continue_listening_repository.dart';
import 'package:pod_cast_app/features/player/data/sqflite_progress_store.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_mappers.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite/sqflite.dart';

import '../../helpers/fakes.dart';
import '../../helpers/test_database.dart';

const _feed = 'https://shows.test/feed.xml';

void main() {
  late Database db;
  late TableChangeBus bus;
  late SqfliteProgressStore progress;
  late SqfliteContinueListeningRepository repo;

  setUp(() async {
    db = await openTestDatabase();
    bus = TableChangeBus();
    progress = SqfliteProgressStore(db, bus);
    repo = SqfliteContinueListeningRepository(db, bus);
    await db.insert(
      'podcasts',
      PodcastMappers.podcastRow(
        const Podcast(
          feedUrl: _feed,
          title: 'The Show',
          author: 'Host',
          artworkUrl: 'https://art.test/show.jpg',
        ),
      ),
    );
    for (var i = 1; i <= 15; i++) {
      await db.insert('episodes', {
        ...PodcastMappers.episodeRow(testEpisode(_feed, i)),
        'first_seen_at': 0,
      });
    }
  });

  tearDown(() async {
    await bus.dispose();
    await db.close();
  });

  Future<void> save(
    int n, {
    int positionSeconds = 60,
    int listened = 0,
    bool played = false,
    Duration? duration,
  }) {
    final t = DateTime.utc(2026, 3).add(Duration(minutes: listened));
    return progress.save(
      EpisodeState(
        episodeId: testEpisode(_feed, n).id,
        feedUrl: _feed,
        position: Duration(seconds: positionSeconds),
        duration: duration,
        played: played,
        lastPlayedAt: t,
        updatedAt: t,
      ),
    );
  }

  Future<List<InProgressEpisode>> current() => repo.watchInProgress().first;

  Future<List<String>> titles() async => [
    for (final i in await current()) i.title,
  ];

  test('empty with no saved positions', () async {
    expect(await current(), isEmpty);
  });

  test('includes only unplayed episodes with a position to resume', () async {
    await save(1);
    await save(2, played: true);
    await save(3, played: true, positionSeconds: 0);
    await save(4, positionSeconds: 0);
    await save(5, positionSeconds: 4);
    await save(6, positionSeconds: 5);
    // State for an episode that is no longer stored.
    await progress.save(
      EpisodeState(
        episodeId: 'gone',
        feedUrl: _feed,
        position: const Duration(minutes: 1),
        updatedAt: DateTime.utc(2026),
      ),
    );

    expect(await titles(), unorderedEquals(['Episode 1', 'Episode 6']));
  });

  test('keeps the loaded episode at any position until played', () async {
    await save(1, positionSeconds: 0);
    await save(2, positionSeconds: 0);
    final id = testEpisode(_feed, 1).id;
    Future<List<String>> withLoaded() async => [
      for (final i in await repo.watchInProgress(loadedEpisodeId: id).first)
        i.title,
    ];

    expect(await withLoaded(), ['Episode 1']);

    await save(1, positionSeconds: 0, played: true);
    expect(await withLoaded(), isEmpty);
  });

  test('most recently listened first, at most 10', () async {
    // Listened in an order unrelated to publish date or insertion.
    int listened(int n) => (n * 7) % 15;
    for (var i = 1; i <= 15; i++) {
      await save(i, listened: listened(i));
    }

    final expected = List.generate(15, (i) => i + 1)
      ..sort((a, b) => listened(b).compareTo(listened(a)));
    expect(await titles(), [for (final n in expected.take(10)) 'Episode $n']);
  });

  test('maps show name, artwork and the measured duration', () async {
    await save(1, listened: 2);
    await save(2, listened: 1, duration: const Duration(minutes: 40));

    final [first, second] = await current();
    expect(first.showTitle, 'The Show');
    expect(first.artworkUrl, 'https://art.test/show.jpg');
    expect(first.position, const Duration(minutes: 1));
    expect(first.duration, const Duration(minutes: 30));
    expect(second.duration, const Duration(minutes: 40));
  });

  test('drops an episode as soon as it is marked played', () async {
    await save(1, listened: 1);
    await save(2, listened: 2);
    final seen = <List<String>>[];
    final sub = repo.watchInProgress().listen(
      (items) => seen.add([for (final i in items) i.title]),
    );
    await pumpEventQueue();

    await save(2, listened: 3, played: true, positionSeconds: 0);
    await pumpEventQueue();
    await sub.cancel();

    expect(seen, [
      ['Episode 2', 'Episode 1'],
      ['Episode 1'],
    ]);
  });
}

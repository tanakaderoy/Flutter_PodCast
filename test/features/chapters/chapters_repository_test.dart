import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/database/app_database.dart';
import 'package:pod_cast_app/features/chapters/data/sqflite_chapters_repository.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/test_database.dart';

const _url = 'https://feeds.test/1.json';

class _Api implements ChaptersApi {
  Result<ChapterList> result = Ok(
    ChapterList(
      chapters: const [
        Chapter(start: Duration.zero, title: 'Intro'),
        Chapter(
          start: Duration(minutes: 1),
          end: Duration(minutes: 2),
          title: 'Ad',
          imageUrl: 'https://img.test/a.jpg',
          toc: false,
        ),
      ],
    ),
  );
  int calls = 0;

  /// Holds the answer back until completed.
  Completer<void>? gate;

  @override
  Future<Result<ChapterList>> fetch(String url) async {
    calls++;
    await gate?.future;
    return result;
  }
}

Future<void> _addEpisode(Database db) async {
  await db.insert('podcasts', {'feed_url': 'f', 'title': 'Show'});
  await db.insert('episodes', {
    'id': 'e',
    'feed_url': 'f',
    'title': 'Episode',
    'audio_url': 'https://cdn.test/1.mp3',
    'first_seen_at': 0,
  });
}

void main() {
  late Database db;
  late _Api api;
  late DateTime now;
  late SqfliteChaptersRepository repo;

  setUp(() async {
    db = await openTestDatabase();
    await _addEpisode(db);
    api = _Api();
    now = DateTime.utc(2026);
    repo = SqfliteChaptersRepository(db, api, clock: () => now);
  });
  tearDown(() => db.close());

  Future<ChapterList> load([String url = _url]) async =>
      (await repo.chapters('e', url).last).getOrThrow();

  test('a fetched file is saved and read back without a request', () async {
    final first = await load();
    final second = await load();

    expect(second, first);
    expect(api.calls, 1);
  });

  test('a day-old copy is fetched again', () async {
    await load();
    now = now.add(const Duration(days: 1));
    api.result = Ok(ChapterList(chapters: const []));

    expect((await load()).chapters, isEmpty);
    expect(api.calls, 2);
  });

  test('an old copy is used when the file cannot be fetched', () async {
    final first = await load();
    now = now.add(const Duration(days: 30));
    api.result = const Err(ParseFailure('offline'));

    expect(await load(), first);
  });

  test('an old copy shows before the slow fetch of a new one ends', () async {
    final first = await load();
    now = now.add(const Duration(days: 2));
    api
      ..result = Ok(ChapterList(chapters: const []))
      ..gate = Completer<void>();

    final seen = <ChapterList>[];
    final done = repo
        .chapters('e', _url)
        .forEach((r) => seen.add(r.getOrThrow()));
    while (api.calls < 2) {
      await Future<void>.delayed(Duration.zero);
    }

    expect(seen, [first]);
    api.gate!.complete();
    await done;
    expect(seen.last.chapters, isEmpty);
  });

  test('a copy from another address is not used', () async {
    await load();
    api.result = const Err(ParseFailure('offline'));

    final result = await repo.chapters('e', 'https://feeds.test/2.json').last;

    expect(result, isA<Err<ChapterList>>());
    expect(api.calls, 2);
  });

  test('a failure is not saved', () async {
    api.result = const Err(ParseFailure('offline'));
    await repo.chapters('e', _url).drain<void>();

    expect(await db.query('episode_chapters'), isEmpty);
  });

  test('removing the episode removes its chapters', () async {
    await load();
    await db.delete('episodes');

    expect(await db.query('episode_chapters'), isEmpty);
  });

  test('the chapter table migration can run again', () async {
    await load();

    await AppDatabase.migrate(db, 3, 4);

    expect(await db.query('episode_chapters'), hasLength(1));
  });

  test('upgrading from version 3 adds the chapter table', () async {
    final old = await databaseFactoryFfiNoIsolate.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    addTearDown(old.close);
    await AppDatabase.migrate(old, 0, 3);
    await _addEpisode(old);

    await AppDatabase.migrate(old, 3, 4);

    expect(await old.query('episodes'), hasLength(1));
    expect(await old.query('episode_chapters'), isEmpty);
  });
}

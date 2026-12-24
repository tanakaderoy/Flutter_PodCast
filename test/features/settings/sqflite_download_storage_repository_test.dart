import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/settings/data/sqflite_download_storage_repository.dart';
import 'package:sqflite/sqflite.dart';

import '../../helpers/test_database.dart';

Future<void> _seedDownload(
  Database db, {
  required String feedUrl,
  required String episodeId,
  required int status,
  required String? filePath,
  int bytesDone = 0,
  int? bytesTotal,
  bool played = false,
}) async {
  await db.insert('podcasts', {
    'feed_url': feedUrl,
    'title': 'Show',
  }, conflictAlgorithm: ConflictAlgorithm.ignore);
  await db.insert('episodes', {
    'id': episodeId,
    'feed_url': feedUrl,
    'title': 'Episode $episodeId',
    'audio_url': 'https://cdn.test/$episodeId.mp3',
    'first_seen_at': 1,
  });
  await db.insert('downloads', {
    'episode_id': episodeId,
    'status': status,
    'file_path': filePath,
    'bytes_done': bytesDone,
    'bytes_total': bytesTotal,
    'updated_at': 1,
  });
  if (played) {
    await db.insert('episode_state', {
      'episode_id': episodeId,
      'feed_url': feedUrl,
      'position_ms': 0,
      'played': 1,
      'updated_at': 1,
    });
  }
}

void main() {
  late Database db;
  late TableChangeBus bus;
  late Directory tempDir;
  late SqfliteDownloadStorageRepository repo;

  setUp(() async {
    db = await openTestDatabase();
    bus = TableChangeBus();
    tempDir = await Directory.systemTemp.createTemp('podcast_storage_test_');
    repo = SqfliteDownloadStorageRepository(
      db,
      bus,
      baseDirectory: () async => tempDir,
    );
  });

  tearDown(() async {
    await bus.dispose();
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('watchSummary computes completed bytes and counts reactively', () async {
    final emitted = repo.watchSummary().asBroadcastStream();
    final first = await emitted.first;
    expect(first.totalBytes, 0);
    expect(first.downloadedCount, 0);
    expect(first.playedDownloadedCount, 0);

    await _seedDownload(
      db,
      feedUrl: 'https://feeds.test/1.xml',
      episodeId: 'ep-played',
      status: SqfliteDownloadStorageRepository.completedStatus,
      filePath: 'downloads/ep-played.mp3',
      bytesDone: 2048,
      bytesTotal: 4096,
      played: true,
    );
    await _seedDownload(
      db,
      feedUrl: 'https://feeds.test/1.xml',
      episodeId: 'ep-fallback-total',
      status: SqfliteDownloadStorageRepository.completedStatus,
      filePath: 'downloads/ep-fallback-total.mp3',
      bytesDone: 0,
      bytesTotal: 1024,
    );
    // In-progress download must not count toward completed summary.
    await _seedDownload(
      db,
      feedUrl: 'https://feeds.test/1.xml',
      episodeId: 'ep-incomplete',
      status: 1,
      filePath: 'downloads/ep-incomplete.part',
      bytesDone: 500,
      bytesTotal: 5000,
    );

    final nextFuture = emitted.first;
    bus.notify({'downloads'});
    final summary = await nextFuture;
    expect(summary.totalBytes, 3072);
    expect(summary.downloadedCount, 2);
    expect(summary.playedDownloadedCount, 1);

    // Marking the second episode played updates playedDownloadedCount.
    final afterPlayedFuture = emitted.first;
    await db.insert('episode_state', {
      'episode_id': 'ep-fallback-total',
      'feed_url': 'https://feeds.test/1.xml',
      'position_ms': 0,
      'played': 1,
      'updated_at': 2,
    });
    bus.notify({'episode_state'});
    final afterPlayed = await afterPlayedFuture;
    expect(afterPlayed.playedDownloadedCount, 2);
  });

  test('deletePlayedDownloads removes only played files and rows', () async {
    final playedFile = File(p.join(tempDir.path, 'downloads', 'played.mp3'))
      ..createSync(recursive: true)
      ..writeAsBytesSync([1, 2, 3]);
    final unplayedFile = File(p.join(tempDir.path, 'downloads', 'unplayed.mp3'))
      ..createSync(recursive: true)
      ..writeAsBytesSync([4, 5, 6]);
    final outsideDir = await Directory.systemTemp.createTemp(
      'podcast_storage_outside_',
    );
    addTearDown(() async {
      if (await outsideDir.exists()) await outsideDir.delete(recursive: true);
    });
    final outsideFile = File(p.join(outsideDir.path, 'secret.mp3'))
      ..writeAsBytesSync([9, 9]);
    final traversalRelative = p.relative(outsideFile.path, from: tempDir.path);

    await _seedDownload(
      db,
      feedUrl: 'https://feeds.test/1.xml',
      episodeId: 'ep-played',
      status: SqfliteDownloadStorageRepository.completedStatus,
      filePath: 'downloads/played.mp3',
      bytesDone: 1000,
      played: true,
    );
    await _seedDownload(
      db,
      feedUrl: 'https://feeds.test/1.xml',
      episodeId: 'ep-unplayed',
      status: SqfliteDownloadStorageRepository.completedStatus,
      filePath: 'downloads/unplayed.mp3',
      bytesDone: 2000,
      played: false,
    );
    await _seedDownload(
      db,
      feedUrl: 'https://feeds.test/1.xml',
      episodeId: 'ep-traversal',
      status: SqfliteDownloadStorageRepository.completedStatus,
      filePath: traversalRelative,
      bytesDone: 50,
      played: true,
    );

    final deleted = await repo.deletePlayedDownloads();
    expect(deleted, 2);
    expect(playedFile.existsSync(), isFalse);
    expect(unplayedFile.existsSync(), isTrue);
    // Path traversal outside baseDirectory must never be deleted.
    expect(outsideFile.existsSync(), isTrue);

    final remaining = await db.query('downloads');
    expect(remaining, hasLength(1));
    expect(remaining.first['episode_id'], 'ep-unplayed');
  });

  test(
    'deleteAllDownloads deletes relative, absolute, and handles missing files',
    () async {
      final relFile = File(p.join(tempDir.path, 'downloads', 'rel.mp3'))
        ..createSync(recursive: true)
        ..writeAsBytesSync([1, 2]);
      final absFile = File(p.join(tempDir.path, 'abs.mp3'))
        ..writeAsBytesSync([3, 4]);

      await _seedDownload(
        db,
        feedUrl: 'https://feeds.test/1.xml',
        episodeId: 'ep-rel',
        status: SqfliteDownloadStorageRepository.completedStatus,
        filePath: 'downloads/rel.mp3',
        bytesDone: 200,
      );
      await _seedDownload(
        db,
        feedUrl: 'https://feeds.test/1.xml',
        episodeId: 'ep-abs',
        status: SqfliteDownloadStorageRepository.completedStatus,
        filePath: absFile.path,
        bytesDone: 300,
      );
      await _seedDownload(
        db,
        feedUrl: 'https://feeds.test/1.xml',
        episodeId: 'ep-missing',
        status: SqfliteDownloadStorageRepository.completedStatus,
        filePath: 'downloads/does-not-exist.mp3',
        bytesDone: 400,
      );

      final deleted = await repo.deleteAllDownloads();
      expect(deleted, 3);
      expect(relFile.existsSync(), isFalse);
      expect(absFile.existsSync(), isFalse);
      expect(await db.query('downloads'), isEmpty);

      final summary = await repo.watchSummary().first;
      expect(summary.totalBytes, 0);
      expect(summary.downloadedCount, 0);
      expect(summary.playedDownloadedCount, 0);
    },
  );
}

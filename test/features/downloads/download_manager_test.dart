import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/features/downloads/domain/download_engine.dart';
import 'package:pod_cast_app/features/downloads/domain/download_manager.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';

void main() {
  const feed = 'https://feeds.test/a.xml';
  late FakeDownloadRepository repo;
  late FakeDownloadEngine engine;
  late FakeDownloadFiles files;
  late DownloadManager manager;
  late Episode ep;
  var wifiOnly = true;

  String pathOf(Episode e) => '/files/${DownloadManager.relativePathFor(e)}';

  setUp(() async {
    repo = FakeDownloadRepository();
    engine = FakeDownloadEngine();
    files = FakeDownloadFiles();
    wifiOnly = true;
    ep = testEpisode(feed, 1);
    repo.feeds[ep.id] = feed;
    manager = DownloadManager(
      repo: repo,
      engine: engine,
      files: files,
      clock: () => DateTime.utc(2026, 1, 1),
      wifiOnly: () => wifiOnly,
    );
    await manager.start();
  });

  tearDown(() => manager.dispose());

  Future<void> emit(EngineEvent e) async {
    engine.emit(e);
    await manager.idle;
  }

  String taskId() => engine.requests.last.taskId;

  test('download queues a task with the Wi-Fi preference', () async {
    await manager.download(ep);
    final info = repo.rows[ep.id]!;
    expect(info.status, DownloadStatus.queued);
    expect(engine.requests, hasLength(1));
    expect(engine.requests.single.wifiOnly, isTrue);
    expect(engine.requests.single.url.toString(), ep.audioUrl);
    expect(engine.requests.single.relativePath, startsWith('episodes/'));
    expect(engine.requests.single.relativePath, endsWith('.mp3'));
    expect(info.taskId, taskId());

    wifiOnly = false;
    await manager.remove(ep.id);
    await manager.download(ep);
    expect(engine.requests.last.wifiOnly, isFalse);
  });

  test('duplicate downloads are ignored while active or complete', () async {
    await manager.download(ep);
    await manager.download(ep);
    expect(engine.requests, hasLength(1));

    await emit(EngineStatus(taskId(), EngineState.running));
    await manager.download(ep);
    expect(engine.requests, hasLength(1));

    files.sizes[pathOf(ep)] = 5000;
    await emit(EngineStatus(taskId(), EngineState.complete));
    await manager.download(ep);
    expect(engine.requests, hasLength(1));
  });

  test(
    'queued -> running -> complete records size and the local file',
    () async {
      await manager.download(ep);
      await emit(EngineStatus(taskId(), EngineState.running));
      expect(repo.rows[ep.id]!.status, DownloadStatus.running);

      await emit(EngineProgress(taskId(), 0.5, expectedBytes: 10000));
      expect(repo.rows[ep.id]!.bytesDone, 5000);
      expect(repo.rows[ep.id]!.fraction, 0.5);

      expect(await manager.localFile(ep.id), isNull, reason: 'not finished');

      files.sizes[pathOf(ep)] = 10000;
      await emit(EngineStatus(taskId(), EngineState.complete));
      final info = repo.rows[ep.id]!;
      expect(info.status, DownloadStatus.complete);
      expect(info.bytesDone, 10000);
      expect(info.error, isNull);
      expect(await manager.localFile(ep.id), pathOf(ep));
    },
  );

  test('tiny progress steps are not written', () async {
    await manager.download(ep);
    await emit(EngineProgress(taskId(), 0.10, expectedBytes: 1000));
    final first = repo.rows[ep.id]!;
    await emit(EngineProgress(taskId(), 0.101, expectedBytes: 1000));
    expect(repo.rows[ep.id], first);
    await emit(EngineProgress(taskId(), 0.2, expectedBytes: 1000));
    expect(repo.rows[ep.id]!.bytesDone, 200);
  });

  test('paused is recorded and download resumes the same task', () async {
    await manager.download(ep);
    final id = taskId();
    await emit(EngineStatus(id, EngineState.running));
    await emit(EngineStatus(id, EngineState.paused));
    expect(repo.rows[ep.id]!.status, DownloadStatus.paused);

    await manager.download(ep);
    expect(engine.resumed, [id]);
    expect(engine.requests, hasLength(1));
    expect(repo.rows[ep.id]!.status, DownloadStatus.queued);
  });

  test('a paused download that cannot resume restarts from scratch', () async {
    await manager.download(ep);
    final first = taskId();
    await emit(EngineStatus(first, EngineState.paused));
    engine.resumeResult = false;
    await manager.download(ep);
    expect(engine.requests, hasLength(2));
    expect(taskId(), isNot(first));
  });

  test('failure keeps the reason and removes the partial file', () async {
    await manager.download(ep);
    files.sizes[pathOf(ep)] = 123;
    await emit(
      EngineStatus(
        taskId(),
        EngineState.failed,
        error: DownloadErrorKind.storage,
      ),
    );
    final info = repo.rows[ep.id]!;
    expect(info.status, DownloadStatus.failed);
    expect(info.error, DownloadErrorKind.storage);
    expect(files.sizes, isEmpty);
    expect(await manager.localFile(ep.id), isNull);
  });

  test('retry after failure starts a new task', () async {
    await manager.download(ep);
    final first = taskId();
    await emit(
      EngineStatus(first, EngineState.failed, error: DownloadErrorKind.network),
    );
    await manager.download(ep);
    expect(engine.requests, hasLength(2));
    expect(repo.rows[ep.id]!.status, DownloadStatus.queued);
    expect(repo.rows[ep.id]!.error, isNull);

    // A late event of the first task must not touch the new one.
    await emit(EngineStatus(first, EngineState.running));
    expect(repo.rows[ep.id]!.status, DownloadStatus.queued);
  });

  test('cancel stops the task and deletes row and partial file', () async {
    await manager.download(ep);
    final id = taskId();
    await emit(EngineStatus(id, EngineState.running));
    files.sizes[pathOf(ep)] = 50;
    await manager.cancel(ep.id);
    expect(engine.canceled, [id]);
    expect(repo.rows, isEmpty);
    expect(files.sizes, isEmpty);
    await emit(EngineStatus(id, EngineState.canceled));
    expect(repo.rows, isEmpty);
  });

  test('canceled outside the app forgets the download', () async {
    await manager.download(ep);
    await emit(EngineStatus(taskId(), EngineState.canceled));
    expect(repo.rows, isEmpty);
  });

  test('a finished task without a file counts as a storage failure', () async {
    await manager.download(ep);
    await emit(EngineStatus(taskId(), EngineState.complete));
    expect(repo.rows[ep.id]!.status, DownloadStatus.failed);
    expect(repo.rows[ep.id]!.error, DownloadErrorKind.storage);
  });

  test('remove deletes a completed download and its file', () async {
    await manager.download(ep);
    files.sizes[pathOf(ep)] = 99;
    await emit(EngineStatus(taskId(), EngineState.complete));
    await manager.remove(ep.id);
    expect(repo.rows, isEmpty);
    expect(files.sizes, isEmpty);
    expect(engine.canceled, isEmpty, reason: 'nothing active to cancel');
  });

  test('removeForPodcast removes only that show', () async {
    final other = testEpisode('https://feeds.test/b.xml', 1);
    repo.feeds[other.id] = 'https://feeds.test/b.xml';
    await manager.download(ep);
    await manager.download(other);
    await manager.removeForPodcast(feed);
    expect(repo.rows.keys, [other.id]);
  });

  test('enqueue failure and unsupported URLs end in failed', () async {
    engine.enqueueResult = false;
    await manager.download(ep);
    expect(repo.rows[ep.id]!.status, DownloadStatus.failed);

    final bad = Episode(
      id: Episode.idOf(feed, 'bad'),
      feedUrl: feed,
      title: 'Bad',
      audioUrl: 'file:///data/secret.mp3',
    );
    await manager.download(bad);
    expect(repo.rows[bad.id]!.status, DownloadStatus.failed);
    expect(engine.requests, hasLength(1));
  });

  test('start repairs rows: lost tasks fail, missing files vanish', () async {
    final lost = testEpisode(feed, 2);
    final gone = testEpisode(feed, 3);
    final t = DateTime.utc(2026, 1, 1);
    repo.rows[lost.id] = DownloadInfo(
      episodeId: lost.id,
      taskId: 'old',
      status: DownloadStatus.running,
      relativePath: 'episodes/x.mp3',
      updatedAt: t,
    );
    repo.rows[gone.id] = DownloadInfo(
      episodeId: gone.id,
      status: DownloadStatus.complete,
      relativePath: 'episodes/missing.mp3',
      updatedAt: t,
    );
    final m = DownloadManager(
      repo: repo,
      engine: engine,
      files: files,
      clock: () => t,
      wifiOnly: () => true,
    );
    await m.start();
    expect(repo.rows[lost.id]!.status, DownloadStatus.failed);
    expect(repo.rows.containsKey(gone.id), isFalse);
    await m.dispose();
  });

  test('a download finished while the app was dead survives startup', () async {
    final done = testEpisode(feed, 2);
    final t = DateTime.utc(2026, 1, 1);
    final path = '/files/episodes/done.mp3';
    repo.rows[done.id] = DownloadInfo(
      episodeId: done.id,
      taskId: 'finished-while-dead',
      status: DownloadStatus.running,
      relativePath: 'episodes/done.mp3',
      updatedAt: t,
    );
    files.sizes[path] = 4096;
    engine.replay.add(
      EngineStatus('finished-while-dead', EngineState.complete),
    );
    final m = DownloadManager(
      repo: repo,
      engine: engine,
      files: files,
      clock: () => t,
      wifiOnly: () => true,
    );
    await m.start();
    await m.idle;
    expect(repo.rows[done.id]!.status, DownloadStatus.complete);
    expect(files.sizes[path], 4096, reason: 'file must not be deleted');
    expect(await m.localFile(done.id), path);
    await m.dispose();
  });

  test('a lost task with a partial file of the wrong size fails', () async {
    final t = DateTime.utc(2026, 1, 1);
    repo.rows['x'] = DownloadInfo(
      episodeId: 'x',
      taskId: 'gone',
      status: DownloadStatus.running,
      relativePath: 'episodes/x.mp3',
      bytesTotal: 5000,
      updatedAt: t,
    );
    files.sizes['/files/episodes/x.mp3'] = 100;
    final m = DownloadManager(
      repo: repo,
      engine: engine,
      files: files,
      clock: () => t,
      wifiOnly: () => true,
    );
    await m.start();
    expect(repo.rows['x']!.status, DownloadStatus.failed);
    expect(files.sizes, isEmpty);
    await m.dispose();
  });

  test('double tapping download starts one task', () async {
    await Future.wait([manager.download(ep), manager.download(ep)]);
    expect(engine.requests, hasLength(1));
  });

  test('deleting while the complete event is pending leaves nothing', () async {
    await manager.download(ep);
    final id = taskId();
    files.sizes[pathOf(ep)] = 500;
    engine.emit(EngineStatus(id, EngineState.complete));
    await manager.remove(ep.id);
    await manager.idle;
    expect(repo.rows, isEmpty);
    expect(files.sizes, isEmpty);

    // And the other order: a late complete event for a removed download.
    await manager.download(ep);
    final second = taskId();
    final removed = manager.remove(ep.id);
    files.sizes[pathOf(ep)] = 500;
    engine.emit(EngineStatus(second, EngineState.complete));
    await removed;
    await manager.idle;
    expect(repo.rows, isEmpty);
  });

  test('removing a completed download lets playback leave the file', () async {
    final left = <String>[];
    manager.onBeforeFileRemoval = (id) async {
      left.add(id);
      expect(files.sizes, isNotEmpty, reason: 'file still there');
    };
    await manager.download(ep);
    files.sizes[pathOf(ep)] = 500;
    await emit(EngineStatus(taskId(), EngineState.complete));
    await manager.remove(ep.id);
    expect(left, [ep.id]);
    expect(files.sizes, isEmpty);
  });

  test('applies the Wi-Fi setting and asks for notifications', () async {
    expect(engine.wifiSettings, [true], reason: 'applied at start');
    wifiOnly = false;
    await manager.wifiOnlyChanged();
    expect(engine.wifiSettings, [true, false]);
    await manager.download(ep);
    expect(engine.notificationRequests, 1);
  });

  test('relative paths are stable, unique and filesystem safe', () {
    final a = DownloadManager.relativePathFor(ep);
    expect(a, DownloadManager.relativePathFor(ep));
    expect(a, matches(RegExp(r'^episodes/[0-9a-f]{16}\.mp3$')));
    expect(DownloadManager.relativePathFor(testEpisode(feed, 2)), isNot(a));
    final m4a = Episode(
      id: 'x|1',
      feedUrl: feed,
      title: 't',
      audioUrl: 'https://cdn.test/a.m4a?token=1',
    );
    expect(DownloadManager.relativePathFor(m4a), endsWith('.m4a'));
  });

  group('bulk removal', () {
    Future<void> complete(Episode e) async {
      repo.feeds[e.id] = feed;
      await manager.download(e);
      files.sizes[pathOf(e)] = 100;
      await emit(EngineStatus(taskId(), EngineState.complete));
    }

    test('removeAll cancels active tasks and deletes every file', () async {
      final running = testEpisode(feed, 2);
      await complete(ep);
      await manager.download(running);
      final activeTask = taskId();

      expect(await manager.removeAll(), (removed: 1, failed: 0));
      expect(repo.rows, isEmpty);
      expect(files.sizes, isEmpty);
      expect(engine.canceled, [activeTask]);
    });

    test('removePlayed keeps unplayed downloads', () async {
      final unplayed = testEpisode(feed, 2);
      await complete(ep);
      await complete(unplayed);
      repo.played.add(ep.id);
      final left = <String>[];
      manager.onBeforeFileRemoval = (id) async => left.add(id);

      expect(await manager.removePlayed(), (removed: 1, failed: 0));
      expect(repo.rows.keys, [unplayed.id]);
      expect(files.sizes.keys, [pathOf(unplayed)]);
      expect(left, [ep.id]);
    });

    test(
      'a file that cannot be deleted is reported and stays listed',
      () async {
        final other = testEpisode(feed, 2);
        await complete(ep);
        await complete(other);
        files.undeletable.add(pathOf(ep));

        expect(await manager.removeAll(), (removed: 1, failed: 1));
        expect(repo.rows.keys, [ep.id]);
        expect(repo.rows[ep.id]!.isComplete, isTrue);
      },
    );
  });

  group('startup cleanup', () {
    final now = DateTime.utc(2026, 1, 1);

    DownloadInfo row(
      String episodeId,
      DownloadStatus status,
      String path, {
      String? taskId,
    }) => DownloadInfo(
      episodeId: episodeId,
      status: status,
      relativePath: path,
      taskId: taskId,
      updatedAt: now,
    );

    test('cancels tasks and deletes files that have no row', () async {
      repo.rows['done'] = row(
        'done',
        DownloadStatus.complete,
        'episodes/done.mp3',
      );
      repo.rows['busy'] = row(
        'busy',
        DownloadStatus.running,
        'episodes/./busy.mp3',
        taskId: 'kept',
      );
      files.sizes.addAll({
        '/files/episodes/done.mp3': 10,
        '/files/episodes/busy.mp3': 5,
        '/files/episodes/orphan.mp3': 10,
        '/files/other.db': 10,
      });
      engine.active = {'kept', 'orphan-task'};

      await manager.start();

      expect(engine.canceled, ['orphan-task']);
      expect(files.sizes.keys, {
        '/files/episodes/done.mp3',
        '/files/episodes/busy.mp3',
        '/files/other.db',
      });
    });

    test('removes nothing when the rows cannot be listed', () async {
      files.sizes['/files/episodes/a.mp3'] = 10;
      engine.active = {'task'};
      repo.failAll = true;

      await expectLater(manager.start(), throwsStateError);

      expect(engine.canceled, isEmpty);
      expect(files.sizes, hasLength(1));
    });

    test('does not remove a download that is being started', () async {
      final downloading = manager.download(ep);
      final starting = manager.start();
      await Future.wait([downloading, starting]);

      expect(engine.canceled, isEmpty);
      expect(repo.rows[ep.id]!.status, DownloadStatus.queued);
    });

    test('adopts the http copy\'s file when the kept file is gone', () async {
      const httpId = 'http://feeds.test/a.xml|g';
      const httpsId = 'https://feeds.test/a.xml|g';
      final leftover = DownloadManager.relativePathFor(
        const Episode(
          id: httpId,
          feedUrl: feed,
          title: 'E',
          audioUrl: 'https://cdn.test/e.mp3',
        ),
      );
      repo.rows[httpsId] = row(
        httpsId,
        DownloadStatus.complete,
        'episodes/missing.mp3',
      );
      files.sizes['/files/$leftover'] = 700;

      await manager.start();

      expect(repo.rows[httpsId]!.relativePath, leftover);
      expect(repo.rows[httpsId]!.bytesDone, 700);
      expect(await manager.localFile(httpsId), '/files/$leftover');
    });
  });
}

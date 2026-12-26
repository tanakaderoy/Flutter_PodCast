import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/downloads/domain/download_automation_service.dart';
import 'package:pod_cast_app/features/downloads/domain/download_manager.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/inbox/data/feed_refresh_controller.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  const feedA = 'https://feeds.test/a.xml';
  const feedB = 'https://feeds.test/b.xml';
  const showA = Podcast(feedUrl: feedA, title: 'Show A');
  const showB = Podcast(feedUrl: feedB, title: 'Show B');

  late InMemoryKeyValueStore store;
  late AppPreferences prefs;
  late FakeDownloadRepository downloadRepo;
  late FakeDownloadEngine downloadEngine;
  late FakeDownloadFiles downloadFiles;
  late DownloadManager manager;
  late FakePodcastRepository podcastRepo;
  late FakePodcastSettingsRepository settingsRepo;
  late FakeLibraryRepository libraryRepo;
  late FakeInboxRepository inboxRepo;
  late FakeQueueRepository queueRepo;
  late DateTime now;
  String? currentPlayingId;
  late DownloadAutomationService service;

  setUp(() async {
    now = DateTime.utc(2026, 2, 10, 12, 0);
    currentPlayingId = null;
    store = InMemoryKeyValueStore(onboardingDone: true);
    prefs = AppPreferences(store);
    await prefs.ensureAutoDeleteSince(DateTime.utc(2026));
    downloadRepo = FakeDownloadRepository();
    downloadEngine = FakeDownloadEngine();
    downloadFiles = FakeDownloadFiles();
    manager = DownloadManager(
      repo: downloadRepo,
      engine: downloadEngine,
      files: downloadFiles,
      clock: () => now,
      wifiOnly: () => prefs.downloadWifiOnly,
    );
    await manager.start();
    podcastRepo = FakePodcastRepository();
    settingsRepo = FakePodcastSettingsRepository();
    libraryRepo = FakeLibraryRepository();
    inboxRepo = FakeInboxRepository();
    queueRepo = FakeQueueRepository();
    service = DownloadAutomationService(
      downloads: manager,
      downloadRepo: downloadRepo,
      podcastRepo: podcastRepo,
      settingsRepo: settingsRepo,
      libraryRepo: libraryRepo,
      inboxRepo: inboxRepo,
      queueRepo: queueRepo,
      prefs: prefs,
      currentlyPlayingEpisodeId: () => currentPlayingId,
      clock: () => now,
    );
  });

  tearDown(() => manager.dispose());

  test(
    'auto-download is off by default and respects podcast + global rules',
    () async {
      final a1 = testEpisode(feedA, 1);
      final b1 = testEpisode(feedB, 1);
      await libraryRepo.subscribe(showA);
      await libraryRepo.subscribe(showB);
      podcastRepo.put(showA, [a1]);
      podcastRepo.put(showB, [b1]);

      final fresh = [
        NewEpisode(id: a1.id, title: a1.title, podcastTitle: showA.title),
        NewEpisode(id: b1.id, title: b1.title, podcastTitle: showB.title),
      ];

      expect(await service.autoDownloadNewEpisodes(fresh), 0);
      expect(downloadEngine.requests, isEmpty);

      await settingsRepo.setAutoDownload(feedA, true);
      expect(await service.autoDownloadNewEpisodes(fresh), 1);
      expect(downloadEngine.requests.map((r) => r.url.toString()), [
        a1.audioUrl,
      ]);
      expect(downloadEngine.requests.single.wifiOnly, isTrue);

      await prefs.setDownloadWifiOnly(false);
      await prefs.setAutoDownloadDefault(true);
      await settingsRepo.setAutoDownload(feedA, false);
      expect(await service.autoDownloadNewEpisodes(fresh), 1);
      expect(downloadEngine.requests.last.url.toString(), b1.audioUrl);
      expect(downloadEngine.requests.last.wifiOnly, isFalse);
    },
  );

  test(
    'auto-download skips played, existing downloads, and respects keep-latest',
    () async {
      final e1 = testEpisode(feedA, 1);
      final e2 = testEpisode(feedA, 2);
      final e3 = testEpisode(feedA, 3);
      final e4 = testEpisode(feedA, 4);
      await libraryRepo.subscribe(showA);
      podcastRepo.put(showA, [e1, e2, e3, e4]);
      await settingsRepo.setAutoDownload(feedA, true);
      await settingsRepo.setKeepLatest(feedA, const KeepLatestSetting.count(1));
      await inboxRepo.markPlayed(e4);

      final fresh = [
        for (final e in [e1, e2, e3, e4])
          NewEpisode(id: e.id, title: e.title, podcastTitle: showA.title),
      ];
      expect(await service.autoDownloadNewEpisodes(fresh), 1);
      expect(downloadEngine.requests.single.url.toString(), e3.audioUrl);
    },
  );

  test('cleanup deletes played after 24h and keeps latest N, protecting queue and player', () async {
    final e1 = testEpisode(feedA, 1);
    final e2 = testEpisode(feedA, 2);
    final e3 = testEpisode(feedA, 3);
    final e4 = testEpisode(feedA, 4);
    final e5 = testEpisode(feedA, 5);
    await libraryRepo.subscribe(showA);
    await settingsRepo.setKeepLatest(feedA, const KeepLatestSetting.count(2));

    for (final e in [e1, e2, e3, e4, e5]) {
      final rel = DownloadManager.relativePathFor(e);
      downloadRepo.feeds[e.id] = feedA;
      downloadRepo.entryEpisodes[e.id] = e;
      downloadRepo.rows[e.id] = DownloadInfo(
        episodeId: e.id,
        status: DownloadStatus.complete,
        relativePath: rel,
        bytesDone: 1000,
        updatedAt: now.subtract(const Duration(days: 3)),
      );
      downloadFiles.sizes['/files/$rel'] = 1000;
    }

    // e5: played 25h ago -> deleted by played+grace
    downloadRepo.played.add(e5.id);
    downloadRepo.playedAt[e5.id] = now.subtract(const Duration(hours: 25));

    // e4: played 10h ago -> kept (within 24h grace)
    downloadRepo.played.add(e4.id);
    downloadRepo.playedAt[e4.id] = now.subtract(const Duration(hours: 10));

    // e3: unplayed -> kept (2nd of keep-latest 2)
    // e2: played 48h ago, but in Up Next -> protected
    downloadRepo.played.add(e2.id);
    downloadRepo.playedAt[e2.id] = now.subtract(const Duration(hours: 48));
    queueRepo.seed([e2], podcast: showA);

    // e1: played 48h ago, currently playing -> protected
    downloadRepo.played.add(e1.id);
    downloadRepo.playedAt[e1.id] = now.subtract(const Duration(hours: 48));
    currentPlayingId = e1.id;

    final removal = await service.runCleanup();
    expect(removal, (removed: 1, failed: 0));
    expect(
      downloadRepo.rows.keys,
      unorderedEquals([e1.id, e2.id, e3.id, e4.id]),
    );
  });

  test('the first cleanup spares what was played before it', () async {
    final fresh = AppPreferences(InMemoryKeyValueStore());
    final e = testEpisode(feedA, 1);
    downloadRepo.feeds[e.id] = feedA;
    downloadRepo.rows[e.id] = DownloadInfo(
      episodeId: e.id,
      status: DownloadStatus.complete,
      updatedAt: now.subtract(const Duration(days: 5)),
    );
    downloadRepo.played.add(e.id);
    downloadRepo.playedAt[e.id] = now.subtract(const Duration(days: 3));
    final first = DownloadAutomationService(
      downloads: manager,
      downloadRepo: downloadRepo,
      podcastRepo: podcastRepo,
      settingsRepo: settingsRepo,
      libraryRepo: libraryRepo,
      inboxRepo: inboxRepo,
      queueRepo: queueRepo,
      prefs: fresh,
      currentlyPlayingEpisodeId: () => null,
      clock: () => now,
    );

    expect(await first.runCleanup(), (removed: 0, failed: 0));
    expect(fresh.autoDeleteSince, now);
    now = now.add(const Duration(days: 30));
    expect(await first.runCleanup(), (removed: 0, failed: 0));
    expect(fresh.autoDeleteSince, now.subtract(const Duration(days: 30)));
  });

  test(
    'a download the user asks for is manual, automatic ones are not',
    () async {
      final e1 = testEpisode(feedA, 1);
      final e2 = testEpisode(feedA, 2);
      await libraryRepo.subscribe(showA);
      podcastRepo.put(showA, [e1, e2]);
      await settingsRepo.setAutoDownload(feedA, true);
      await manager.download(e2);

      await service.autoDownloadNewEpisodes([
        for (final e in [e1, e2])
          NewEpisode(id: e.id, title: e.title, podcastTitle: showA.title),
      ]);
      expect(downloadRepo.rows[e1.id]!.automatic, isTrue);
      expect(downloadRepo.rows[e2.id]!.automatic, isFalse);

      await manager.download(e1);
      expect(downloadRepo.rows[e1.id]!.automatic, isFalse);
    },
  );

  test('one failing auto-download does not stop the others', () async {
    final e1 = testEpisode(feedA, 1);
    final e2 = testEpisode(feedA, 2);
    await libraryRepo.subscribe(showA);
    podcastRepo.put(showA, [e1, e2]);
    await settingsRepo.setAutoDownload(feedA, true);
    // Newest first, so e2 is tried first.
    downloadRepo.failUpsertOf = e2.id;

    final queued = await service.autoDownloadNewEpisodes([
      for (final e in [e1, e2])
        NewEpisode(id: e.id, title: e.title, podcastTitle: showA.title),
    ]);
    expect(queued, 1);
    expect(downloadEngine.requests.single.url.toString(), e1.audioUrl);
  });

  testWidgets('FeedRefreshController queues auto-downloads and runs cleanup', (
    tester,
  ) async {
    final e1 = testEpisode(feedA, 1);
    final e2 = testEpisode(feedA, 2);
    final library = FakeLibraryRepository();
    await library.subscribe(showA);
    final podcasts = FakePodcastRepository()..put(showA, [e1, e2]);
    final settings = FakePodcastSettingsRepository();
    await settings.setAutoDownload(feedA, true);
    final downloads = FakeDownloadRepository();
    final dlEngine = FakeDownloadEngine();
    final dlFiles = FakeDownloadFiles();
    final oldRel = DownloadManager.relativePathFor(e1);
    downloads.feeds[e1.id] = feedA;
    downloads.entryEpisodes[e1.id] = e1;
    downloads.rows[e1.id] = DownloadInfo(
      episodeId: e1.id,
      status: DownloadStatus.complete,
      relativePath: oldRel,
      bytesDone: 500,
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    downloads.played.add(e1.id);
    downloads.playedAt[e1.id] = DateTime.utc(2026, 1, 1);
    dlFiles.sizes['/files/$oldRel'] = 500;

    final inbox = FakeInboxRepository()
      ..added[feedA] = [
        NewEpisode(id: e2.id, title: e2.title, podcastTitle: showA.title),
      ];

    final c = await pumpApp(
      tester,
      library: library,
      podcasts: podcasts,
      podcastSettings: settings,
      downloads: downloads,
      downloadEngine: dlEngine,
      downloadFiles: dlFiles,
      inbox: inbox,
      store: InMemoryKeyValueStore(
        onboardingDone: true,
        values: {
          'last_feed_refresh_at': DateTime.now().millisecondsSinceEpoch,
          'download_wifi_only': true,
          'auto_delete_since': DateTime.utc(2026).millisecondsSinceEpoch,
        },
      ),
    );
    await settle(tester);

    await c.read(feedRefreshProvider.notifier).refresh();
    await settle(tester);

    expect(dlEngine.requests, hasLength(1));
    expect(dlEngine.requests.single.url.toString(), e2.audioUrl);
    expect(dlEngine.requests.single.wifiOnly, isTrue);
    expect(downloads.rows.containsKey(e1.id), isFalse);
  });
}

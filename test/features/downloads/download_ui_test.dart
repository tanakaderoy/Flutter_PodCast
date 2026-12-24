import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/downloads/domain/download_engine.dart';
import 'package:pod_cast_app/features/downloads/domain/download_manager.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/downloads/presentation/download_button.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const feed = 'https://feeds.test/show.xml';
const show = Podcast(feedUrl: feed, title: 'My Show');

void main() {
  late FakeDownloadRepository downloads;
  late FakeDownloadEngine engine;
  late FakeDownloadFiles files;
  late Episode ep;

  setUp(() {
    downloads = FakeDownloadRepository();
    engine = FakeDownloadEngine();
    files = FakeDownloadFiles();
    ep = testEpisode(feed, 1);
    downloads.feeds[ep.id] = feed;
  });

  Future<void> openShow(
    WidgetTester tester, {
    FakeLibraryRepository? lib,
  }) async {
    final podcasts = FakePodcastRepository()
      ..stale = false
      ..put(show, [ep]);
    final c = await pumpApp(
      tester,
      podcasts: podcasts,
      downloads: downloads,
      downloadEngine: engine,
      downloadFiles: files,
      library: lib,
    );
    await c.read(downloadManagerProvider).start();
    unawaited(routerOf(c).push(Routes.podcast(feed)));
    await settle(tester);
  }

  Future<void> emit(WidgetTester tester, EngineEvent e) async {
    engine.emit(e);
    await settle(tester);
  }

  testWidgets('row download: queued, progress, cancel', (tester) async {
    await openShow(tester);
    expect(find.byTooltip('Download episode'), findsOneWidget);
    await tester.tap(find.byTooltip('Download episode'));
    await settle(tester);
    expect(engine.requests, hasLength(1));
    expect(find.byTooltip('Cancel download'), findsOneWidget);

    final id = engine.requests.single.taskId;
    await emit(tester, EngineStatus(id, EngineState.running));
    await emit(tester, EngineProgress(id, 0.4, expectedBytes: 1000));
    expect(downloads.rows[ep.id]!.fraction, 0.4);
    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.byType(DownloadButton)).value,
      'Downloading, 40 percent',
    );
    semantics.dispose();

    await tester.tap(find.byTooltip('Cancel download'));
    await settle(tester);
    expect(engine.canceled, [id]);
    expect(find.byTooltip('Download episode'), findsOneWidget);
    expect(downloads.rows, isEmpty);
  });

  testWidgets('downloaded episodes can be deleted after confirming', (
    tester,
  ) async {
    await openShow(tester);
    await tester.tap(find.byTooltip('Download episode'));
    await settle(tester);
    final id = engine.requests.single.taskId;
    files.sizes['/files/${DownloadManager.relativePathFor(ep)}'] = 2000;
    await emit(tester, EngineStatus(id, EngineState.complete));
    expect(find.byTooltip('Downloaded, tap to delete'), findsOneWidget);

    await tester.tap(find.byTooltip('Downloaded, tap to delete'));
    await settle(tester);
    expect(find.text('Delete this download?'), findsOneWidget);
    await tester.tap(find.text('Keep'));
    await settle(tester);
    expect(downloads.rows, hasLength(1));

    await tester.tap(find.byTooltip('Downloaded, tap to delete'));
    await settle(tester);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(downloads.rows, isEmpty);
    expect(files.sizes, isEmpty);
    expect(find.byTooltip('Download episode'), findsOneWidget);
  });

  testWidgets('episode screen shows the failure and retries', (tester) async {
    await openShow(tester);
    await tester.tap(find.byTooltip('Download episode'));
    await settle(tester);
    final id = engine.requests.single.taskId;
    await emit(
      tester,
      EngineStatus(id, EngineState.failed, error: DownloadErrorKind.network),
    );

    await tester.tap(find.text('Episode 1'));
    await settle(tester);
    expect(
      find.text(
        'Download failed: no connection. Try again when you are online.',
      ),
      findsOneWidget,
    );
    expect(find.text('Retry download'), findsOneWidget);
    await tester.tap(find.text('Retry download'));
    await settle(tester);
    expect(engine.requests, hasLength(2));
    expect(find.text('Waiting for Wi-Fi'), findsOneWidget);
  });

  testWidgets('icon buttons keep a 48dp touch target', (tester) async {
    await openShow(tester);
    final size = tester.getSize(find.byTooltip('Download episode'));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
  });

  Future<FakeLibraryRepository> openUnfollowDialog(WidgetTester tester) async {
    final lib = FakeLibraryRepository()..subscribed[feed] = show;
    final t = DateTime.utc(2026, 1, 1);
    files.sizes['/files/episodes/a.mp3'] = 10;
    downloads.rows[ep.id] = DownloadInfo(
      episodeId: ep.id,
      status: DownloadStatus.complete,
      relativePath: 'episodes/a.mp3',
      bytesDone: 10,
      updatedAt: t,
    );
    await openShow(tester, lib: lib);
    await tester.tap(find.text('Following'));
    await settle(tester);
    expect(find.text('Delete downloads too?'), findsOneWidget);
    return lib;
  }

  testWidgets('unfollowing offers to delete the show downloads', (
    tester,
  ) async {
    final lib = await openUnfollowDialog(tester);
    expect(
      find.text('You have 1 downloaded episode of this show.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Delete downloads'));
    await settle(tester);
    expect(lib.subscribed, isEmpty);
    expect(downloads.rows, isEmpty);
  });

  testWidgets('the unfollow dialog fits a small screen at 3x text', (
    tester,
  ) async {
    final lib = await openUnfollowDialog(tester);
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await settle(tester);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Delete downloads'));
    await settle(tester);
    expect(lib.subscribed, isEmpty);
    expect(downloads.rows, isEmpty);
  });

  testWidgets('keeping downloads still unfollows', (tester) async {
    final lib = await openUnfollowDialog(tester);
    await tester.tap(find.text('Keep downloads'));
    await settle(tester);
    expect(lib.subscribed, isEmpty);
    expect(downloads.rows, hasLength(1));
  });

  final dismissals = <String, Future<void> Function(WidgetTester)>{
    'Cancel': (t) => t.tap(find.text('Cancel')),
    'tapping outside': (t) => t.tapAt(const Offset(5, 5)),
    'system back': (t) async => t.binding.handlePopRoute(),
  };
  for (final MapEntry(key: name, value: dismiss) in dismissals.entries) {
    testWidgets('$name cancels the unfollow', (tester) async {
      final lib = await openUnfollowDialog(tester);
      await dismiss(tester);
      await settle(tester);
      expect(find.text('Delete downloads too?'), findsNothing);
      expect(lib.subscribed, contains(feed));
      expect(downloads.rows, hasLength(1));

      // The button still works afterwards.
      await tester.tap(find.text('Following'));
      await settle(tester);
      expect(find.text('Delete downloads too?'), findsOneWidget);
    });
  }

  testWidgets('unfollowing without downloads does not ask', (tester) async {
    final lib = FakeLibraryRepository()..subscribed[feed] = show;
    await openShow(tester, lib: lib);
    await tester.tap(find.text('Following'));
    await settle(tester);
    expect(find.text('Delete downloads too?'), findsNothing);
    expect(lib.subscribed, isEmpty);
  });

  group('Downloads screen', () {
    testWidgets('empty state and Wi-Fi switch', (tester) async {
      final c = await pumpApp(
        tester,
        downloads: downloads,
        downloadEngine: engine,
        downloadFiles: files,
        initialLocation: Routes.library,
      );
      await settle(tester);
      await tester.tap(find.byTooltip('Downloads'));
      await settle(tester);
      expect(find.text('No downloads yet'), findsOneWidget);
      expect(find.text('Download on Wi-Fi only'), findsOneWidget);
      expect(c.read(downloadWifiOnlyProvider), isTrue);
      await tester.tap(find.byType(Switch));
      await settle(tester);
      expect(c.read(downloadWifiOnlyProvider), isFalse);
    });

    testWidgets('lists downloads with size and total usage', (tester) async {
      final t = DateTime.utc(2026, 1, 1);
      downloads.entryEpisodes[ep.id] = ep;
      downloads.rows[ep.id] = DownloadInfo(
        episodeId: ep.id,
        status: DownloadStatus.complete,
        relativePath: 'episodes/a.mp3',
        bytesDone: 2500000,
        updatedAt: t,
      );
      final ep2 = testEpisode(feed, 2);
      downloads.entryEpisodes[ep2.id] = ep2;
      downloads.rows[ep2.id] = DownloadInfo(
        episodeId: ep2.id,
        status: DownloadStatus.failed,
        error: DownloadErrorKind.storage,
        updatedAt: t,
      );
      final c = await pumpApp(
        tester,
        downloads: downloads,
        downloadEngine: engine,
        downloadFiles: files,
      );
      unawaited(routerOf(c).push(Routes.downloads));
      await settle(tester);
      expect(find.text('Episode 1'), findsOneWidget);
      expect(find.text('2.5 MB'), findsWidgets);
      expect(find.text('1 episode · 2.5 MB used'), findsOneWidget);
      expect(
        find.text(
          'Download failed: not enough free space, or the file could not be saved.',
        ),
        findsOneWidget,
      );
    });
  });
}

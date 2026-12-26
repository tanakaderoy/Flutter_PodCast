import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/downloads/domain/download_manager.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/settings/data/settings_providers.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  const feedA = 'https://feeds.test/a.xml';
  const feedB = 'https://feeds.test/b.xml';
  const showA = Podcast(feedUrl: feedA, title: 'Alpha Show');
  const showB = Podcast(feedUrl: feedB, title: 'Beta Show');

  FakeDownloadRepository seedDownloads(FakeDownloadFiles files) {
    final repo = FakeDownloadRepository();
    repo.podcasts[feedA] = showA;
    repo.podcasts[feedB] = showB;
    final t = DateTime.utc(2026, 2, 1);

    void add(Episode e, int bytes) {
      final rel = DownloadManager.relativePathFor(e);
      repo.feeds[e.id] = e.feedUrl;
      repo.entryEpisodes[e.id] = e;
      repo.rows[e.id] = DownloadInfo(
        episodeId: e.id,
        status: DownloadStatus.complete,
        relativePath: rel,
        bytesDone: bytes,
        updatedAt: t,
      );
      files.sizes['/files/$rel'] = bytes;
    }

    add(testEpisode(feedA, 1), 2000 * 1000);
    add(testEpisode(feedA, 2), 1000 * 1000);
    add(testEpisode(feedB, 1), 500 * 1000);
    repo.played.add(testEpisode(feedA, 1).id);
    return repo;
  }

  testWidgets(
    'StorageBreakdownScreen shows empty state when no downloads exist',
    (tester) async {
      await pumpApp(tester, initialLocation: Routes.storageSettings);
      await settle(tester);
      expect(find.text('No downloads yet'), findsOneWidget);
      expect(
        find.text('Downloaded episodes will appear here grouped by show.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'StorageBreakdownScreen displays per-podcast breakdown and deletes one show',
    (tester) async {
      final files = FakeDownloadFiles();
      final downloads = seedDownloads(files);

      await pumpApp(
        tester,
        initialLocation: Routes.settings,
        downloads: downloads,
        downloadFiles: files,
        overrides: [
          wallpaperColorsSupportedProvider.overrideWith((_) async => false),
        ],
      );
      await settle(tester);

      await tester.scrollUntilVisible(
        find.text('Storage used'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Storage used'));
      await settle(tester);
      await tester.tap(find.text('Storage used'));
      await settle(tester);

      expect(find.text('3.5 MB'), findsOneWidget);
      expect(find.text('3 downloaded episodes'), findsOneWidget);
      expect(find.text('1 marked played'), findsOneWidget);
      expect(find.text('Alpha Show'), findsOneWidget);
      expect(find.text('3.0 MB · 2 episodes'), findsOneWidget);
      expect(find.text('Beta Show'), findsOneWidget);
      expect(find.text('500 KB · 1 episode'), findsOneWidget);

      await tester.tap(find.byTooltip('Delete downloads for Alpha Show'));
      await settle(tester);
      expect(find.text('Delete downloads for Alpha Show?'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await settle(tester);

      expect(find.text('Alpha Show'), findsNothing);
      expect(find.text('Beta Show'), findsOneWidget);
      expect(find.text('500 KB'), findsOneWidget);
      expect(find.text('Deleted 2 downloads'), findsOneWidget);
    },
  );

  testWidgets(
    'StorageBreakdownScreen and AutoDownloadSettingsScreen meet accessibility guidelines',
    (tester) async {
      final files = FakeDownloadFiles();
      final downloads = seedDownloads(files);
      final library = FakeLibraryRepository();
      await library.subscribe(showA);

      for (final route in [
        Routes.storageSettings,
        Routes.autoDownloadSettings,
      ]) {
        for (final mode in ['light', 'dark']) {
          final handle = tester.ensureSemantics();
          try {
            await pumpApp(
              tester,
              initialLocation: route,
              downloads: downloads,
              downloadFiles: files,
              library: library,
              store: InMemoryKeyValueStore(
                onboardingDone: true,
                values: {'theme_mode': mode},
              ),
              size: const Size(412, 915),
            );
            await settle(tester);
            await tester.pump(const Duration(milliseconds: 400));

            await expectLater(
              tester,
              meetsGuideline(androidTapTargetGuideline),
            );
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            await expectLater(
              tester,
              meetsGuideline(textContrastGuideline),
              reason: '$route mode=$mode',
            );
          } finally {
            handle.dispose();
          }
        }

        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpApp(
          tester,
          initialLocation: route,
          downloads: downloads,
          downloadFiles: files,
          library: library,
          size: const Size(360, 640),
        );
        await settle(tester);
        expect(tester.takeException(), isNull, reason: '$route @ 360x640 2x');
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      }
    },
  );
}

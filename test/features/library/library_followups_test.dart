import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/features/library/domain/library_repository.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:pod_cast_app/ui/components/podcast_card.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  testWidgets(
    'Library shows Shows / Downloads / History tabs, sorting, and pull to refresh',
    (tester) async {
      const feedA = 'https://feeds.test/alpha.xml';
      const feedZ = 'https://feeds.test/zulu.xml';
      final podcasts = FakePodcastRepository();
      final library = FakeLibraryRepository();
      await library.subscribe(const Podcast(feedUrl: feedA, title: 'Alpha'));
      await library.subscribe(const Podcast(feedUrl: feedZ, title: 'Zulu'));
      library.latestEpisodeAt[feedA] = 100;
      library.latestEpisodeAt[feedZ] = 200;
      library.recordPlayed(feedA, 300);

      final ep = testEpisode(feedA, 1);
      final downloads = FakeDownloadRepository()
        ..entryEpisodes[ep.id] = ep
        ..rows[ep.id] = DownloadInfo(
          episodeId: ep.id,
          status: DownloadStatus.complete,
          relativePath: 'episodes/1.mp3',
          bytesDone: 1500000,
          updatedAt: DateTime.utc(2026, 2, 1),
        );

      final now = DateTime.utc(2026, 2, 2, 12);
      library.setHistory([
        HistoryEntry(
          entry: EpisodeWithState(
            ep,
            EpisodeState(
              episodeId: ep.id,
              feedUrl: feedA,
              position: const Duration(minutes: 5),
              played: true,
              lastPlayedAt: now,
              updatedAt: now,
            ),
          ),
          podcastTitle: 'Alpha',
          playedAt: now,
        ),
      ]);

      final c = await pumpApp(
        tester,
        library: library,
        podcasts: podcasts,
        downloads: downloads,
        initialLocation: Routes.library,
        overrides: [clockProvider.overrideWithValue(() => now)],
      );
      await settle(tester);

      // TabBar has Shows / Downloads / History.
      expect(find.widgetWithText(Tab, 'Shows'), findsOneWidget);
      expect(find.widgetWithText(Tab, 'Downloads'), findsOneWidget);
      expect(find.widgetWithText(Tab, 'History'), findsOneWidget);

      // Default sort: Recently updated -> Zulu (200) before Alpha (100).
      final zuluX = tester.getTopLeft(find.text('Zulu')).dx;
      final alphaX = tester.getTopLeft(find.text('Alpha')).dx;
      expect(zuluX, lessThan(alphaX));

      // Sort by A-Z -> Alpha before Zulu.
      await tester.tap(find.byTooltip('Sort shows'));
      await settle(tester);
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<LibrarySort>, 'A–Z'),
        warnIfMissed: false,
      );
      await settle(tester);
      expect(c.read(librarySortProvider), LibrarySort.titleAZ);
      expect(
        tester.getTopLeft(find.text('Alpha')).dx,
        lessThan(tester.getTopLeft(find.text('Zulu')).dx),
      );

      // Pull to refresh refreshes followed shows.
      expect(podcasts.refreshes, 0);
      await tester.fling(
        find.byType(PodcastCard).first,
        const Offset(0, 500),
        1000,
      );
      await settle(tester);
      await settle(tester);
      expect(podcasts.refreshes, 2);

      // Switch to Downloads tab.
      await tester.tap(find.widgetWithText(Tab, 'Downloads'));
      await settle(tester);
      expect(find.text('1 episode · 1.5 MB used'), findsOneWidget);
      expect(find.byType(EpisodeRow), findsOneWidget);
      expect(find.text('Episode 1'), findsOneWidget);

      // Switch to History tab.
      await tester.tap(find.widgetWithText(Tab, 'History'));
      await settle(tester);
      expect(find.text('TODAY'), findsOneWidget);
      expect(find.text('Episode 1'), findsOneWidget);

      // Clear history confirms and empties History.
      await tester.tap(find.byTooltip('Clear history'));
      await settle(tester);
      expect(find.text('Clear listening history?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Clear history'));
      await settle(tester);
      expect(find.text('No listening history'), findsOneWidget);
      expect(find.text('Listening history cleared'), findsOneWidget);
    },
  );
}

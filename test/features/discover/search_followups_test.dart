import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/discover/presentation/discover_providers.dart'
    hide SearchController;
import 'package:pod_cast_app/features/downloads/presentation/download_button.dart';
import 'package:pod_cast_app/features/podcast/presentation/episode_screen.dart';
import 'package:pod_cast_app/features/podcast/presentation/podcast_screen.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:pod_cast_app/ui/components/podcast_card.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  testWidgets(
    'SearchAnchor opens recent searches and category chips, and category filters Home charts',
    (tester) async {
      final api = FakeItunesApi(
        charts: Ok([for (var i = 1; i <= 10; i++) chartEntry(i)]),
      )..genreCharts[ChartGenre.comedy.id] = Ok([chartEntry(99)]);
      final store = InMemoryKeyValueStore(onboardingDone: true);
      final c = await pumpApp(
        tester,
        itunes: api,
        store: store,
        initialLocation: Routes.search,
      );
      await settle(tester);

      // Category chips are shown on the empty Search page.
      expect(find.text('Browse categories'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'Comedy'), findsOneWidget);

      // Tapping SearchAnchor opens the search view.
      await tester.tap(find.byType(SearchBar));
      await settle(tester);
      expect(find.text('Browse categories'), findsWidgets);

      // Tap Comedy inside the open view -> selects Comedy & goes Home.
      await tester.tap(find.widgetWithText(ActionChip, 'Comedy').last);
      await settle(tester);
      expect(c.read(chartGenreProvider), ChartGenre.comedy);
      expect(
        routerOf(c).routerDelegate.currentConfiguration.uri.path,
        Routes.home,
      );
      expect(find.text('Chart 99'), findsWidgets);
    },
  );

  testWidgets(
    'submitting saves recent searches; fill arrow copies and swipe removes',
    (tester) async {
      final api = FakeItunesApi(
        searchResults: {
          'flutter': Ok([searchResult(1, title: 'Flutter Show')]),
        },
      );
      final c = await pumpApp(
        tester,
        itunes: api,
        initialLocation: Routes.search,
      );
      await settle(tester);

      // Open SearchAnchor, submit "flutter".
      await tester.tap(find.byType(SearchBar));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'flutter');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await settle(tester);

      expect(find.byType(PodcastCard), findsOneWidget);
      expect(find.text('Flutter Show'), findsOneWidget);
      expect(c.read(recentSearchesProvider), ['flutter']);

      // Clear results -> recent search is shown.
      await tester.tap(find.byTooltip('Clear').first);
      await settle(tester);
      expect(find.text('Recent'), findsOneWidget);
      expect(find.text('flutter'), findsOneWidget);

      // Tap north_west fill icon -> opens SearchAnchor with query filled.
      await tester.tap(find.byTooltip('Fill search query'));
      await settle(tester);
      final tf = tester.widget<TextField>(find.byType(TextField).last);
      expect(tf.controller?.text, 'flutter');

      // Close view and swipe to remove recent entry.
      await tester.binding.handlePopRoute();
      await settle(tester);
      await tester.fling(
        find.byKey(const ValueKey('empty-recent-flutter')),
        const Offset(-500, 0),
        1000,
      );
      await settle(tester);
      expect(c.read(recentSearchesProvider), isEmpty);
      expect(find.text('Find a podcast'), findsOneWidget);
    },
  );

  testWidgets('typing in SearchAnchor shows debounced podcast suggestions', (
    tester,
  ) async {
    final api = FakeItunesApi(
      searchResults: {
        'dart': Ok([
          searchResult(10, title: 'Dart Talks'),
          searchResult(11, title: 'Dart Weekly'),
        ]),
      },
    );
    await pumpApp(tester, itunes: api, initialLocation: Routes.search);
    await settle(tester);

    await tester.tap(find.byType(SearchBar));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'dart');
    await tester.pump(const Duration(milliseconds: 350));
    await settle(tester);

    expect(find.text('Dart Talks'), findsOneWidget);
    expect(find.text('Dart Weekly'), findsOneWidget);

    await tester.tap(find.text('Dart Talks'));
    await settle(tester);
    expect(find.byType(PodcastScreen), findsOneWidget);
  });

  testWidgets(
    'Podcasts / Episodes segmented toggle searches and opens episodes',
    (tester) async {
      final epResult = EpisodeSearchResult(
        itunesId: 500,
        title: 'Matched Episode',
        feedUrl: 'https://feeds.test/ep-pod.xml',
        audioUrl: 'https://cdn.test/ep500.mp3',
        podcastTitle: 'Parent Show',
        duration: const Duration(minutes: 42),
        publishedAt: DateTime.utc(2026, 2, 10),
      );
      final api = FakeItunesApi(
        searchResults: {
          'riverpod': Ok([searchResult(1, title: 'Riverpod Cast')]),
        },
        episodeSearchResults: {
          'riverpod': Ok([epResult]),
        },
      );
      final downloads = FakeDownloadRepository();
      final c = await pumpApp(
        tester,
        itunes: api,
        downloads: downloads,
        downloadEngine: FakeDownloadEngine(),
        downloadFiles: FakeDownloadFiles(),
      );
      routerOf(c).go('/search?q=riverpod');
      await settle(tester);

      expect(find.byType(PodcastCard), findsOneWidget);
      expect(find.text('Riverpod Cast'), findsOneWidget);

      // Switch to Episodes segment.
      await tester.tap(find.text('Episodes'));
      await settle(tester);
      expect(api.episodeSearches, ['riverpod']);
      expect(find.byType(EpisodeRow), findsOneWidget);
      expect(find.text('Matched Episode'), findsOneWidget);

      // A download the user asks for is theirs: keep-latest never removes it.
      await tester.tap(find.byType(DownloadButton));
      await settle(tester);
      expect(downloads.rows.values.single.automatic, isFalse);

      // Tapping episode ensures it in repository and opens EpisodeScreen.
      await tester.tap(find.text('Matched Episode'));
      await settle(tester);
      expect(find.byType(EpisodeScreen), findsOneWidget);
      expect(find.text('Matched Episode'), findsOneWidget);
    },
  );
}

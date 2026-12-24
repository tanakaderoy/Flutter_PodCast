import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/network/http_providers.dart';
import 'package:pod_cast_app/features/discover/presentation/discover_providers.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  group('Home', () {
    testWidgets('shows featured and ranked chart entries', (tester) async {
      await pumpApp(
        tester,
        itunes: FakeItunesApi(
          charts: Ok([for (var i = 1; i <= 12; i++) chartEntry(i)]),
        ),
      );
      await settle(tester);
      expect(find.text('Featured'), findsOneWidget);
      expect(find.text('Chart 1'), findsWidgets);
    });

    testWidgets('error state offers Retry', (tester) async {
      final api = FakeItunesApi(charts: const Err(NetworkFailure('down')));
      await pumpApp(tester, itunes: api);
      await settle(tester);
      expect(find.text("You're offline"), findsOneWidget);
      api.charts = Ok([chartEntry(1)]);
      await tester.tap(find.text('Retry'));
      await settle(tester);
      expect(find.text("You're offline"), findsNothing);
      expect(find.text('Chart 1'), findsWidgets);
    });

    testWidgets('tapping a chart entry resolves the feed and opens it', (
      tester,
    ) async {
      final container = await pumpApp(
        tester,
        itunes: FakeItunesApi(
          charts: Ok([chartEntry(1)]),
          lookups: {1: searchResult(1)},
        ),
      );
      await settle(tester);
      await tester.tap(find.text('Chart 1').first);
      await settle(tester);
      final uri = routerOf(container).routerDelegate.currentConfiguration.uri;
      expect(uri.path, '/podcast');
      expect(uri.queryParameters['feedUrl'], 'https://feeds.test/1.xml');
    });
  });

  group('SearchController', () {
    late FakeItunesApi api;
    late ProviderContainer container;

    setUp(() {
      api = FakeItunesApi(
        searchResults: {
          'news': Ok([searchResult(1)]),
          'newsy': Ok([searchResult(2), searchResult(3)]),
        },
      );
      container = ProviderContainer.test(
        overrides: [itunesApiProvider.overrideWithValue(api)],
      );
    });

    test('debounces typing into one search', () async {
      final c = container.read(searchControllerProvider.notifier);
      c.onQueryChanged('n');
      c.onQueryChanged('ne');
      c.onQueryChanged('news');
      expect(container.read(searchControllerProvider).results.isLoading, true);
      await Future<void>.delayed(
        SearchController.debounce + const Duration(milliseconds: 100),
      );
      expect(api.searches, ['news']);
      expect(
        container.read(searchControllerProvider).results.value,
        hasLength(1),
      );
    });

    test('drops results of a stale term', () async {
      final c = container.read(searchControllerProvider.notifier);
      api.gate = Completer<void>();
      final first = c.submit('news');
      final second = c.submit('newsy');
      api.gate!.complete();
      await Future.wait([first, second]);
      final state = container.read(searchControllerProvider);
      expect(state.term, 'newsy');
      expect(state.results.value, hasLength(2));
    });

    test('empty query clears', () async {
      final c = container.read(searchControllerProvider.notifier);
      await c.submit('news');
      c.onQueryChanged('  ');
      expect(container.read(searchControllerProvider).term, '');
      expect(api.searches, ['news']);
    });
  });

  testWidgets('Search screen shows results for a query', (tester) async {
    final container = await pumpApp(
      tester,
      itunes: FakeItunesApi(
        searchResults: {
          'news': Ok([searchResult(7, title: 'Daily News')]),
        },
      ),
    );
    routerOf(container).go('/search?q=news');
    await settle(tester);
    expect(find.text('Daily News'), findsOneWidget);
    await tester.tap(find.text('Daily News'));
    await settle(tester);
    expect(
      routerOf(container).routerDelegate.currentConfiguration.uri.path,
      '/podcast',
    );
  });
}

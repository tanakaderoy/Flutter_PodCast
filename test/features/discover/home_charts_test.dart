import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/network/http_providers.dart';
import 'package:pod_cast_app/ui/components/skeleton.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/announced.dart';
import '../../helpers/fake_chart_cache.dart';
import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const _stale = "Couldn't update. These charts may be out of date.";
const _offline = Err<List<ChartEntry>>(NetworkFailure('down'));

void main() {
  Ok<List<ChartEntry>> overall() =>
      Ok([for (var i = 1; i <= 10; i++) chartEntry(i)]);

  Future<void> pick(WidgetTester tester, String category) async {
    final chip = find.widgetWithText(FilterChip, category);
    await tester.ensureVisible(chip);
    await tester.pump();
    await tester.tap(chip);
    await settle(tester);
  }

  testWidgets('loading charts shows a grid of card placeholders', (
    tester,
  ) async {
    final api = FakeItunesApi(charts: overall())..chartGate = Completer<void>();
    await pumpApp(tester, itunes: api, size: const Size(412, 1400));
    await settle(tester);
    final grid = find.descendant(
      of: find.byType(LoadingSkeleton),
      matching: find.byType(GridView),
    );
    expect(grid, findsOneWidget);
    expect(tester.takeException(), isNull);

    api.chartGate!.complete();
    await settle(tester);
    expect(find.byType(LoadingSkeleton), findsNothing);
  });

  testWidgets('a category replaces the list with its own chart', (
    tester,
  ) async {
    final api = FakeItunesApi(charts: overall())
      ..genreCharts[ChartGenre.comedy.id] = Ok([chartEntry(50)]);
    await pumpApp(tester, itunes: api, size: const Size(412, 1400));
    await settle(tester);
    expect(find.text('Chart 9'), findsOneWidget);
    expect(find.text(_stale), findsNothing);

    await pick(tester, 'Comedy');
    expect(find.text('Chart 50'), findsOneWidget);
    expect(find.text('Chart 9'), findsNothing);
    expect(find.text('Featured'), findsOneWidget);

    await pick(tester, 'All');
    expect(find.text('Chart 9'), findsOneWidget);
    expect(find.text('Chart 50'), findsNothing);
  });

  for (final (name, result) in [
    ('arrives', Ok([for (var i = 50; i < 100; i++) chartEntry(i)])),
    // Not a network failure: the offline banner would move the whole page.
    ('fails', const Err<List<ChartEntry>>(ParseFailure('bad chart'))),
    ('is empty', const Ok<List<ChartEntry>>([])),
  ]) {
    testWidgets('the page stays put when a category $name', (tester) async {
      final api = FakeItunesApi(
        charts: Ok([for (var i = 1; i <= 50; i++) chartEntry(i)]),
      )..genreCharts[ChartGenre.comedy.id] = result;
      // Wide, so six placeholder cards make only two rows.
      await pumpApp(tester, itunes: api, size: const Size(1280, 800));
      await settle(tester);
      final chip = find.widgetWithText(FilterChip, 'Comedy');
      final scroll = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView).first)
          .controller!;
      scroll.jumpTo(390);
      await tester.pump();
      final at = tester.getTopLeft(chip);

      api.chartGate = Completer<void>();
      await tester.tap(chip);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(LoadingSkeleton), findsOneWidget);
      expect(scroll.offset, 390);
      expect(tester.getTopLeft(chip), at);

      api.chartGate!.complete();
      await settle(tester);
      expect(find.byType(LoadingSkeleton), findsNothing);
      expect(scroll.offset, 390);
      expect(tester.getTopLeft(chip), at);
    });
  }

  testWidgets('picking a category does not move the other chips', (
    tester,
  ) async {
    await pumpApp(
      tester,
      itunes: FakeItunesApi(charts: overall()),
      size: const Size(1280, 1400),
    );
    await settle(tester);
    List<Rect> chips() => [
      for (final chip in find.byType(FilterChip).evaluate())
        tester.getRect(find.byWidget(chip.widget)),
    ];
    final before = chips();

    // A tap alone: scrolling the chip into view would move them all.
    await tester.tap(find.widgetWithText(FilterChip, 'Comedy'));
    await settle(tester);
    expect(chips(), before);
  });

  testWidgets('a category that fails can be retried', (tester) async {
    final api = FakeItunesApi(charts: overall())
      ..genreCharts[ChartGenre.news.id] = _offline;
    await pumpApp(tester, itunes: api, size: const Size(412, 1400));
    await settle(tester);

    await pick(tester, 'News');
    expect(find.text("You're offline"), findsOneWidget);
    expect(find.text('Featured'), findsOneWidget);

    api.genreCharts[ChartGenre.news.id] = Ok([chartEntry(60)]);
    await tester.ensureVisible(find.text('Retry'));
    await tester.pump();
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(find.text('Chart 60'), findsOneWidget);
  });

  testWidgets('offline shows the saved chart, marked until it refreshes', (
    tester,
  ) async {
    final cache = FakeChartCache()..saved[('US', null)] = [chartEntry(1)];
    final api = FakeItunesApi(charts: _offline);
    await pumpApp(tester, itunes: api, chartCache: cache);
    await settle(tester);
    expect(find.text('Chart 1'), findsWidgets);
    expect(find.text(_stale), findsOneWidget);

    api.charts = Ok([chartEntry(2)]);
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(find.text('Chart 2'), findsWidgets);
    expect(find.text(_stale), findsNothing);
    expect(cache.saved[('US', null)], [chartEntry(2)]);
  });

  testWidgets('a saved category chart is marked too', (tester) async {
    final cache = FakeChartCache()
      ..saved[('US', ChartGenre.comedy.id)] = [chartEntry(70)];
    final api = FakeItunesApi(charts: overall())
      ..genreCharts[ChartGenre.comedy.id] = _offline;
    await pumpApp(
      tester,
      itunes: api,
      chartCache: cache,
      size: const Size(412, 1400),
    );
    await settle(tester);
    await pick(tester, 'Comedy');
    expect(find.text('Chart 70'), findsOneWidget);
    expect(find.text(_stale), findsOneWidget);
  });

  testWidgets('an empty category says so, and picking it again retries', (
    tester,
  ) async {
    final api = FakeItunesApi(charts: overall())
      ..genreCharts[ChartGenre.comedy.id] = const Ok([]);
    await pumpApp(tester, itunes: api, size: const Size(412, 1400));
    await settle(tester);
    await pick(tester, 'Comedy');
    expect(find.text('No charts here yet'), findsOneWidget);

    api.genreCharts[ChartGenre.comedy.id] = Ok([chartEntry(50)]);
    await pick(tester, 'Comedy');
    expect(find.text('Chart 50'), findsOneWidget);
    expect(find.text('No charts here yet'), findsNothing);
  });

  testWidgets('an empty chart is announced', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, size: const Size(412, 1400));
    await settle(tester);
    expectAnnounced(tester, 'No charts here yet\nCheck back later.');
    semantics.dispose();
  });

  testWidgets('retrying the saved chart spins, and asks only once', (
    tester,
  ) async {
    final cache = FakeChartCache()..saved[('US', null)] = [chartEntry(1)];
    final api = FakeItunesApi(charts: _offline);
    await pumpApp(tester, itunes: api, chartCache: cache);
    await settle(tester);

    api.chartGate = Completer<void>();
    api.chartRequests.clear();
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Chart 1'), findsWidgets);
    await tester.tap(find.byType(CircularProgressIndicator));
    await settle(tester);
    expect(api.chartRequests, [null]);

    api.chartGate!.complete();
    await settle(tester);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('retrying a failed category shows loading, and asks only once', (
    tester,
  ) async {
    final api = FakeItunesApi(charts: overall())
      ..genreCharts[ChartGenre.news.id] = _offline;
    await pumpApp(tester, itunes: api, size: const Size(412, 1400));
    await settle(tester);
    await pick(tester, 'News');

    api.chartGate = Completer<void>();
    api.chartRequests.clear();
    await tester.ensureVisible(find.text('Retry'));
    await tester.pump();
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(find.text('Retry'), findsNothing);
    expect(find.byType(LoadingSkeleton), findsOneWidget);
    // Revealing Retry scrolled the chips off, so go back up to them.
    tester
        .widget<CustomScrollView>(find.byType(CustomScrollView).first)
        .controller!
        .jumpTo(0);
    await tester.pump();
    await pick(tester, 'News');
    expect(api.chartRequests, [ChartGenre.news.id]);

    api.chartGate!.complete();
    await settle(tester);
    expect(find.text("You're offline"), findsOneWidget);
  });

  testWidgets("a region change never keeps the old region's chart", (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final api = FakeItunesApi(charts: overall())
      ..genreCharts[ChartGenre.comedy.id] = Ok([chartEntry(50)]);
    await pumpApp(tester, itunes: api, size: const Size(412, 1400));
    await settle(tester);
    await pick(tester, 'Comedy');
    await pick(tester, 'All');

    api
      ..charts = _offline
      ..genreCharts[ChartGenre.comedy.id] = _offline;
    tester.platformDispatcher.localesTestValue = const [Locale('en', 'GB')];
    await settle(tester);
    expect(find.text('Chart 1'), findsNothing);
    expect(find.text("You're offline"), findsOneWidget);
  });

  testWidgets('a kept chart that fails to refresh is marked', (tester) async {
    final api = FakeItunesApi(charts: overall());
    final cache = FakeChartCache();
    await pumpApp(tester, itunes: api, chartCache: cache);
    await settle(tester);
    cache.saved.clear();
    api.charts = _offline;
    await tester.fling(
      find.byType(CustomScrollView).first,
      const Offset(0, 400),
      1000,
    );
    await settle(tester);
    await settle(tester);
    expect(find.text('Chart 1'), findsWidgets);
    expect(find.text(_stale), findsOneWidget);
  });

  testWidgets('notice and chips fit a narrow screen at 2x text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final cache = FakeChartCache()
      ..saved[('US', null)] = [for (var i = 1; i <= 10; i++) chartEntry(i)];
    await pumpApp(
      tester,
      itunes: FakeItunesApi(charts: _offline),
      chartCache: cache,
      size: const Size(320, 2000),
    );
    await settle(tester);
    expect(find.text(_stale), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'All'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the storefront follows the device region', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('en', 'GB')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final container = await pumpApp(tester);
    final subscription = container.listen(storefrontProvider, (_, _) {});
    addTearDown(subscription.close);
    expect(subscription.read(), 'GB');

    tester.platformDispatcher.localesTestValue = const [Locale('en', 'ZA')];
    await tester.pump();
    expect(subscription.read(), 'ZA');
    await settle(tester);
  });
}

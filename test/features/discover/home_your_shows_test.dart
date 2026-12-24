import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/features/library/presentation/library_screen.dart';
import 'package:pod_cast_app/features/podcast/presentation/podcast_screen.dart';
import 'package:pod_cast_app/ui/components/podcast_card.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

Podcast _show(int n) => Podcast(
  feedUrl: 'https://shows.test/$n.xml',
  itunesId: 100 + n,
  title: 'Followed Show $n',
  author: 'Host $n',
);

/// Fake [ItunesApi] whose [topCharts] waits on a completer until completed.
class _GatedItunesApi extends FakeItunesApi {
  _GatedItunesApi(this.chartsGate);

  final Completer<Result<List<ChartEntry>>> chartsGate;

  @override
  Future<Result<List<ChartEntry>>> topCharts({int limit = 50, int? genreId}) =>
      chartsGate.future;
}

void main() {
  testWidgets('hidden when no shows are followed', (tester) async {
    await pumpApp(
      tester,
      itunes: FakeItunesApi(
        charts: Ok([for (var i = 1; i <= 10; i++) chartEntry(i)]),
      ),
    );
    await settle(tester);

    expect(find.text('Your shows'), findsNothing);
    expect(find.text('See all'), findsNothing);
    expect(find.text('Featured'), findsOneWidget);
  });

  testWidgets('shown above Featured when at least one show is followed', (
    tester,
  ) async {
    final library = FakeLibraryRepository();
    await library.subscribe(_show(1));
    await library.subscribe(_show(2));

    await pumpApp(
      tester,
      library: library,
      itunes: FakeItunesApi(
        charts: Ok([for (var i = 1; i <= 10; i++) chartEntry(i)]),
      ),
    );
    await settle(tester);

    expect(find.text('Your shows'), findsOneWidget);
    expect(find.text('See all'), findsOneWidget);
    expect(find.text('Featured'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Your shows')).dy,
      lessThan(tester.getTopLeft(find.text('Featured')).dy),
    );
    // Most recently followed appears first.
    expect(
      tester.getTopLeft(find.text('Followed Show 2')).dx,
      lessThan(tester.getTopLeft(find.text('Followed Show 1')).dx),
    );
  });

  testWidgets('updates live on follow and unfollow; removes when last gone', (
    tester,
  ) async {
    final library = FakeLibraryRepository();
    await pumpApp(
      tester,
      library: library,
      itunes: FakeItunesApi(charts: Ok([chartEntry(1)])),
    );
    await settle(tester);
    expect(find.text('Your shows'), findsNothing);

    await library.subscribe(_show(1));
    await settle(tester);
    expect(find.text('Your shows'), findsOneWidget);
    expect(find.text('Followed Show 1'), findsOneWidget);

    await library.subscribe(_show(2));
    await settle(tester);
    expect(find.text('Followed Show 2'), findsOneWidget);

    await library.unsubscribe(_show(1).feedUrl);
    await settle(tester);
    expect(find.text('Followed Show 1'), findsNothing);
    expect(find.text('Followed Show 2'), findsOneWidget);

    await library.unsubscribe(_show(2).feedUrl);
    await settle(tester);
    expect(find.text('Your shows'), findsNothing);
  });

  testWidgets('shows while charts are loading', (tester) async {
    final library = FakeLibraryRepository();
    await library.subscribe(_show(1));
    final gate = Completer<Result<List<ChartEntry>>>();

    await pumpApp(tester, library: library, itunes: _GatedItunesApi(gate));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Your shows'), findsOneWidget);
    expect(find.text('Followed Show 1'), findsOneWidget);
    expect(find.text('Featured'), findsNothing);

    gate.complete(Ok([chartEntry(1)]));
    await settle(tester);
    expect(find.text('Your shows'), findsOneWidget);
    expect(find.text('Featured'), findsOneWidget);
  });

  testWidgets('shows when charts fail and Retry works below it', (
    tester,
  ) async {
    final library = FakeLibraryRepository();
    await library.subscribe(_show(1));
    final api = FakeItunesApi(charts: const Err(NetworkFailure('down')));

    await pumpApp(tester, library: library, itunes: api);
    await settle(tester);

    expect(find.text('Your shows'), findsOneWidget);
    expect(find.text('Followed Show 1'), findsOneWidget);
    expect(find.text("You're offline"), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Your shows')).dy,
      lessThan(tester.getTopLeft(find.text("You're offline")).dy),
    );

    api.charts = Ok([chartEntry(1)]);
    await tester.ensureVisible(find.text('Retry'));
    await tester.tap(find.text('Retry'));
    await settle(tester);

    expect(find.text('Your shows'), findsOneWidget);
    expect(find.text('Featured'), findsOneWidget);
  });

  testWidgets('tapping a show opens detail in Home tab; Back returns home', (
    tester,
  ) async {
    final library = FakeLibraryRepository();
    final show = _show(1);
    await library.subscribe(show);

    final container = await pumpApp(
      tester,
      library: library,
      itunes: FakeItunesApi(charts: Ok([chartEntry(1)])),
    );
    await settle(tester);

    await tester.tap(find.text('Followed Show 1'));
    await settle(tester);

    expect(find.byType(PodcastScreen), findsOneWidget);
    final screen = tester.widget<PodcastScreen>(find.byType(PodcastScreen));
    expect(screen.feedUrl, show.feedUrl);
    expect(
      GoRouterState.of(tester.element(find.byType(PodcastScreen))).uri.path,
      '/home/podcast',
    );
    expect(routerOf(container).canPop(), isTrue);

    routerOf(container).pop();
    await settle(tester);
    expect(find.byType(PodcastScreen), findsNothing);
    expect(
      routerOf(container).routerDelegate.currentConfiguration.uri.path,
      '/home',
    );
    expect(find.text('Your shows'), findsOneWidget);
  });

  testWidgets('See all switches to the Library tab', (tester) async {
    final library = FakeLibraryRepository();
    await library.subscribe(_show(1));

    final container = await pumpApp(
      tester,
      library: library,
      itunes: FakeItunesApi(charts: Ok([chartEntry(1)])),
    );
    await settle(tester);

    await tester.tap(find.text('See all'));
    await settle(tester);

    expect(
      routerOf(container).routerDelegate.currentConfiguration.uri.path,
      '/library',
    );
    expect(find.byType(LibraryScreen), findsOneWidget);
  });

  testWidgets('keeps horizontal scroll position on unchanged progress saves', (
    tester,
  ) async {
    final library = FakeLibraryRepository();
    for (var i = 1; i <= 12; i++) {
      await library.subscribe(_show(i));
    }

    await pumpApp(
      tester,
      library: library,
      itunes: FakeItunesApi(charts: Ok([chartEntry(1)])),
    );
    await settle(tester);

    final rowList = find.descendant(
      of: find.byKey(const ValueKey('home-your-shows-row')),
      matching: find.byType(Scrollable),
    );
    await tester.drag(rowList, const Offset(-300, 0));
    await settle(tester);
    final before = tester.state<ScrollableState>(rowList).position.pixels;
    expect(before, greaterThan(0));

    // Playback progress on the already-first show does not reset scroll offset.
    library.recordPlayed(_show(12).feedUrl);
    await settle(tester);
    final after = tester.state<ScrollableState>(rowList).position.pixels;
    expect(after, equals(before));
  });

  testWidgets('stays a single scrolling row at compact, wide, and 200% scale', (
    tester,
  ) async {
    final library = FakeLibraryRepository();
    for (var i = 1; i <= 15; i++) {
      await library.subscribe(_show(i));
    }

    await pumpApp(
      tester,
      library: library,
      itunes: FakeItunesApi(
        charts: Ok([for (var i = 1; i <= 10; i++) chartEntry(i)]),
      ),
    );
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    for (final size in const [Size(412, 892), Size(900, 800)]) {
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      await settle(tester);

      final rowList = find.byKey(const PageStorageKey('home-your-shows'));
      expect(rowList, findsOneWidget);
      final listView = tester.widget<ListView>(rowList);
      expect(listView.scrollDirection, Axis.horizontal);
      expect(listView.semanticChildCount, 12);
      expect(tester.takeException(), isNull, reason: 'data @ $size 2x');
    }

    // Also verify chart error state at 200% scale on both widths.
    final errorApi = FakeItunesApi(charts: const Err(NetworkFailure('down')));
    for (final size in const [Size(412, 892), Size(900, 800)]) {
      await pumpApp(tester, library: library, itunes: errorApi, size: size);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      await settle(tester);
      expect(find.text('Your shows'), findsOneWidget);
      expect(find.text("You're offline"), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'error @ $size 2x');
    }
  });

  testWidgets('semantics: header, single button per card, 48dp See all', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      final library = FakeLibraryRepository();
      await library.subscribe(_show(1));
      await pumpApp(
        tester,
        library: library,
        itunes: FakeItunesApi(charts: Ok([chartEntry(1)])),
      );
      await settle(tester);

      final headerNode = tester.getSemantics(find.text('Your shows'));
      expect(headerNode.flagsCollection.isHeader, isTrue);

      final cardNode = tester.getSemantics(
        find.descendant(
          of: find.byKey(const ValueKey('home-your-shows-row')),
          matching: find.byType(PodcastCard),
        ),
      );
      expect(cardNode.flagsCollection.isButton, isTrue);
      expect(cardNode.label, 'Followed Show 1, Host 1');

      final seeAllRect = tester.getSize(
        find.ancestor(
          of: find.text('See all'),
          matching: find.byType(TextButton),
        ),
      );
      expect(seeAllRect.height, greaterThanOrEqualTo(48));
      expect(seeAllRect.width, greaterThanOrEqualTo(48));
    } finally {
      handle.dispose();
    }
  });

  testWidgets('pull to refresh on error screen does not throw NetworkFailure', (
    tester,
  ) async {
    final library = FakeLibraryRepository();
    await library.subscribe(_show(1));
    final api = FakeItunesApi(charts: const Err(NetworkFailure('down')));

    await pumpApp(tester, library: library, itunes: api);
    await settle(tester);
    expect(find.text("You're offline"), findsOneWidget);

    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 300),
      1000,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('Your shows'), findsOneWidget);
    expect(find.text("You're offline"), findsOneWidget);
  });

  testWidgets('charts fade from skeleton to content and error', (tester) async {
    final library = FakeLibraryRepository();
    await library.subscribe(_show(1));
    final dataGate = Completer<Result<List<ChartEntry>>>();

    await pumpApp(tester, library: library, itunes: _GatedItunesApi(dataGate));
    await tester.pump();

    dataGate.complete(Ok([chartEntry(1)]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final fade = find.byType(SliverFadeTransition);
    expect(fade, findsOneWidget);
    expect(
      tester.widget<SliverFadeTransition>(fade).opacity.value,
      lessThan(1.0),
    );
    await settle(tester);
    expect(tester.widget<SliverFadeTransition>(fade).opacity.value, 1.0);

    // Loading -> error also fades.
    final errorGate = Completer<Result<List<ChartEntry>>>();
    await pumpApp(tester, library: library, itunes: _GatedItunesApi(errorGate));
    await tester.pump();

    errorGate.complete(const Err(NetworkFailure('down')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(
      tester.widget<SliverFadeTransition>(fade).opacity.value,
      lessThan(1.0),
    );
    await settle(tester);
    expect(tester.widget<SliverFadeTransition>(fade).opacity.value, 1.0);
  });

  testWidgets('charts fade uses short3 duration under reduced motion', (
    tester,
  ) async {
    final library = FakeLibraryRepository();
    await library.subscribe(_show(1));
    final gate = Completer<Result<List<ChartEntry>>>();

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    await pumpApp(tester, library: library, itunes: _GatedItunesApi(gate));
    await tester.pump();

    gate.complete(Ok([chartEntry(1)]));
    await tester.pump();
    await tester.pump(Durations.short3);

    final fade = find.byType(SliverFadeTransition);
    expect(tester.widget<SliverFadeTransition>(fade).opacity.value, 1.0);
  });
}

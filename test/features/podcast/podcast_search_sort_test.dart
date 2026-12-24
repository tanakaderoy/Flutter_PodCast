import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/features/podcast/data/search_text_provider.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const _feed = 'https://feeds.test/show.xml';

/// Holds each refresh until the test completes it.
class _SlowRepository extends FakePodcastRepository {
  var pending = Completer<Result<void>>();

  @override
  Future<Result<void>> refresh(String feedUrl) {
    refreshes++;
    return pending.future;
  }
}

T _show<T extends FakePodcastRepository>(T repo) =>
    repo..put(const Podcast(feedUrl: _feed, title: 'My Show'), [
      // Newest first, as the database returns them.
      testEpisode(_feed, 3),
      testEpisode(
        _feed,
        2,
      ).copyWith(contentHtml: '<p>With <b>Grace</b> Hopper</p>'),
      testEpisode(_feed, 1),
    ]);

Future<void> _open(WidgetTester tester, FakePodcastRepository repo) async {
  // Tall enough to build every row.
  final c = await pumpApp(tester, podcasts: repo, size: const Size(412, 1600));
  unawaited(routerOf(c).push(Routes.podcast(_feed)));
  await settle(tester);
}

Future<void> _search(WidgetTester tester, String query) async {
  await tester.enterText(find.byType(SearchBar), query);
  await settle(tester);
  // The scroll back to the field starts after the debounce.
  await settle(tester);
}

List<String> _titles(WidgetTester tester) => [
  for (final text in tester.widgetList<Text>(
    find.textContaining(RegExp(r'^Episode \d')),
  ))
    text.data!,
];

void main() {
  testWidgets('search filters by title and notes', (tester) async {
    await _open(tester, _show(FakePodcastRepository()));
    expect(find.text('3 episodes'), findsOneWidget);
    expect(find.byType(SearchBar), findsNothing);

    await tester.tap(find.byTooltip('Search episodes'));
    await settle(tester);
    await _search(tester, 'episode 3');
    expect(_titles(tester), ['Episode 3']);
    expect(find.text('1 of 3 episodes'), findsOneWidget);

    await _search(tester, 'grace hopper');
    expect(_titles(tester), ['Episode 2']);

    await tester.tap(find.byTooltip('Clear'));
    await settle(tester);
    expect(_titles(tester), ['Episode 3', 'Episode 2', 'Episode 1']);
  });

  testWidgets('no matches shows an empty state; closing restores the list', (
    tester,
  ) async {
    await _open(tester, _show(FakePodcastRepository()));
    await tester.tap(find.byTooltip('Search episodes'));
    await settle(tester);
    await _search(tester, 'zebra');
    expect(find.text('No matches'), findsOneWidget);
    expect(find.text('No episodes match "zebra".'), findsOneWidget);
    expect(_titles(tester), isEmpty);

    await tester.tap(find.byTooltip('Close search'));
    await settle(tester);
    expect(find.byType(SearchBar), findsNothing);
    expect(_titles(tester), hasLength(3));
  });

  testWidgets('system back closes the search before leaving the show', (
    tester,
  ) async {
    await _open(tester, _show(FakePodcastRepository()));
    await tester.tap(find.byTooltip('Search episodes'));
    await settle(tester);
    await _search(tester, 'zebra');

    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(SearchBar), findsNothing);
    expect(_titles(tester), hasLength(3));

    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('3 episodes'), findsNothing);
  });

  testWidgets('sort toggles newest and oldest, also while searching', (
    tester,
  ) async {
    await _open(tester, _show(FakePodcastRepository()));
    await tester.tap(find.text('Newest'));
    await settle(tester);
    expect(find.text('Oldest'), findsOneWidget);
    expect(_titles(tester), ['Episode 1', 'Episode 2', 'Episode 3']);

    await tester.tap(find.byTooltip('Search episodes'));
    await settle(tester);
    await _search(tester, 'about');
    expect(_titles(tester), ['Episode 1', 'Episode 2', 'Episode 3']);

    await tester.tap(find.text('Oldest'));
    await settle(tester);
    expect(_titles(tester), ['Episode 3', 'Episode 2', 'Episode 1']);
  });

  testWidgets('stored episodes show before the refresh finishes', (
    tester,
  ) async {
    final repo = _show(_SlowRepository());
    await _open(tester, repo);
    expect(repo.refreshes, 1);
    expect(repo.pending.isCompleted, isFalse);
    expect(_titles(tester), hasLength(3));
    repo.pending.complete(const Ok(null));
    await settle(tester);
    expect(find.textContaining("Couldn't refresh"), findsNothing);
  });

  testWidgets('a failed refresh is reported above the stored episodes', (
    tester,
  ) async {
    final repo = _show(_SlowRepository());
    await _open(tester, repo);
    repo.pending.complete(const Err(NetworkFailure('down')));
    await settle(tester);
    final notice = find.textContaining("Couldn't refresh");
    expect(notice, findsOneWidget);
    expect(find.textContaining('Check your connection'), findsOneWidget);
    expect(_titles(tester), hasLength(3));

    repo.pending = Completer();
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(repo.refreshes, 2);
    repo.pending.complete(const Ok(null));
    await settle(tester);
    expect(notice, findsNothing);
  });

  testWidgets('a successful pull to refresh clears the notice', (tester) async {
    final repo = _show(FakePodcastRepository())
      ..refreshResult = const Err(NetworkFailure('down'));
    await _open(tester, repo);
    expect(find.textContaining("Couldn't refresh"), findsOneWidget);

    repo.refreshResult = const Ok(null);
    await tester.fling(find.text('Episode 3'), const Offset(0, 600), 1000);
    await settle(tester);
    await settle(tester);
    expect(find.textContaining("Couldn't refresh"), findsNothing);
  });

  testWidgets('a query typed before the text is ready waits for it', (
    tester,
  ) async {
    final built = Completer<List<String>>();
    final requests = <List<Episode>>[];
    final c = await pumpApp(
      tester,
      podcasts: _show(FakePodcastRepository()),
      size: const Size(412, 1600),
      overrides: [
        searchTextBuilderProvider.overrideWithValue((episodes) {
          requests.add(episodes);
          return built.future;
        }),
      ],
    );
    unawaited(routerOf(c).push(Routes.podcast(_feed)));
    await settle(tester);
    await tester.tap(find.byTooltip('Search episodes'));
    await settle(tester);
    // Started on opening; the list stays until something is typed.
    expect(requests, hasLength(1));
    expect(_titles(tester), hasLength(3));

    await _search(tester, 'zebra');
    await _search(tester, 'grace');
    expect(find.text('Preparing search\u2026'), findsOneWidget);
    expect(find.text('No matches'), findsNothing);
    expect(_titles(tester), isEmpty);

    built.complete(EpisodeSearch.textsOf(requests.single));
    await settle(tester);
    expect(find.text('Preparing search\u2026'), findsNothing);
    expect(_titles(tester), ['Episode 2']);
    expect(requests, hasLength(1));
  });

  test('long shows are prepared in an isolate, with the same result', () async {
    final short = [testEpisode(_feed, 1)];
    expect(buildSearchTexts(short), isA<List<String>>());
    final long = [
      testEpisode(
        _feed,
        1,
      ).copyWith(contentHtml: 'squid ' * isolateSearchTextLength),
    ];
    final built = buildSearchTexts(long);
    expect(built, isA<Future<List<String>>>());
    expect(await built, EpisodeSearch.textsOf(long));
  });

  testWidgets('the failed refresh and "No matches" are announced', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final repo = _show(FakePodcastRepository())
      ..refreshResult = const Err(NetworkFailure('down'));
    await _open(tester, repo);
    void expectAnnounced(String label) {
      final node = tester.getSemantics(find.bySemanticsLabel(RegExp(label)));
      expect(node.flagsCollection.isLiveRegion, isTrue, reason: label);
      expect(node.label, matches(RegExp(label)));
    }

    expectAnnounced("Couldn't refresh.*\n.*Check your connection");
    await tester.tap(find.byTooltip('Search episodes'));
    await settle(tester);
    await _search(tester, 'zebra');
    expectAnnounced('No matches\n.*zebra');
    semantics.dispose();
  });

  testWidgets('a new query brings the field and first result back on screen', (
    tester,
  ) async {
    final repo = FakePodcastRepository()
      ..put(const Podcast(feedUrl: _feed, title: 'My Show'), [
        for (var i = 28; i > 0; i--) testEpisode(_feed, i),
      ]);
    final c = await pumpApp(tester, podcasts: repo);
    unawaited(routerOf(c).push(Routes.podcast(_feed)));
    await settle(tester);
    await tester.tap(find.byTooltip('Search episodes'));
    await settle(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
    await settle(tester);

    // Typed into the focused field, which is now scrolled off screen.
    tester.testTextInput.enterText('episode 2');
    await settle(tester);
    await settle(tester);
    final appBar = tester.getRect(find.byType(AppBar));
    final field = tester.getRect(find.byType(SearchBar));
    expect(field.top, greaterThanOrEqualTo(appBar.bottom));
    expect(field.bottom, lessThan(892 / 2));
    expect(tester.getRect(find.text('Episode 28')).top, lessThan(892));
    expect(tester.getRect(find.text('Episode 28')).top, greaterThan(field.top));
  });

  testWidgets('a late refresh failure does not move the field', (tester) async {
    final repo = _show(_SlowRepository());
    await _open(tester, repo);
    await tester.tap(find.byTooltip('Search episodes'));
    await settle(tester);
    await settle(tester);
    final before = tester.getRect(find.byType(SearchBar));
    repo.pending.complete(const Err(NetworkFailure('down')));
    await settle(tester);
    expect(find.textContaining("Couldn't refresh"), findsOneWidget);
    expect(tester.getRect(find.byType(SearchBar)), before);
  });

  testWidgets('toolbar targets are at least 48dp and fit a narrow screen '
      'with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 3.2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final c = await pumpApp(
      tester,
      podcasts: _show(FakePodcastRepository()),
      size: const Size(320, 1600),
    );
    unawaited(routerOf(c).push(Routes.podcast(_feed)));
    await settle(tester);
    await tester.tap(find.byTooltip('Search episodes'));
    await settle(tester);
    for (final target in [
      find.byTooltip('Close search'),
      find.ancestor(of: find.text('Newest'), matching: find.byType(Tooltip)),
    ]) {
      final size = tester.getSize(target);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
    expect(tester.takeException(), isNull);
  });
}

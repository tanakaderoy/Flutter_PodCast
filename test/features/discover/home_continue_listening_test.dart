import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/features/discover/domain/continue_listening_repository.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:pod_cast_app/features/podcast/presentation/episode_screen.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const _feed = 'https://shows.test/feed.xml';

InProgressEpisode _item(int n, {int positionMinutes = 7, int? minutes = 30}) =>
    (
      episodeId: testEpisode(_feed, n).id,
      title: 'Episode $n',
      showTitle: 'The Show',
      artworkUrl: null,
      position: Duration(minutes: positionMinutes),
      duration: minutes == null ? null : Duration(minutes: minutes),
    );

class _GatedItunesApi extends FakeItunesApi {
  final chartsGate = Completer<Result<List<ChartEntry>>>();

  @override
  Future<Result<List<ChartEntry>>> topCharts({int limit = 50, int? genreId}) =>
      chartsGate.future;
}

FakeItunesApi _charts() =>
    FakeItunesApi(charts: Ok([for (var i = 1; i <= 12; i++) chartEntry(i)]));

final _section = find.text('Continue listening');
final _row = find.byKey(const PageStorageKey('home-continue-listening'));

void main() {
  testWidgets('takes no space with nothing in progress', (tester) async {
    await pumpApp(tester, itunes: _charts());
    await settle(tester);

    expect(_section, findsNothing);
    expect(_row, findsNothing);
    expect(find.text('Featured'), findsOneWidget);
  });

  testWidgets('cards show title, show, time left and progress, between '
      'Featured and Top charts', (tester) async {
    await pumpApp(
      tester,
      itunes: _charts(),
      continueListening: FakeContinueListeningRepository([
        _item(2),
        _item(1, minutes: null),
      ]),
    );
    await settle(tester);

    expect(_section, findsOneWidget);
    expect(find.text('Episode 2'), findsOneWidget);
    expect(find.text('The Show'), findsNWidgets(2));
    // Unknown length: no time left and no bar.
    expect(find.text('23 min left'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.descendant(of: _row, matching: find.byType(LinearProgressIndicator)),
    );
    expect(bar.value, closeTo(7 / 30, 0.001));
    expect(
      tester.getTopLeft(find.text('Episode 2')).dx,
      lessThan(tester.getTopLeft(find.text('Episode 1')).dx),
    );
    final y = tester.getTopLeft(_section).dy;
    expect(y, greaterThan(tester.getTopLeft(find.text('Featured')).dy));
    expect(y, lessThan(tester.getTopLeft(find.text('Top charts')).dy));
  });

  testWidgets('shows while charts load and when they fail', (tester) async {
    final repo = FakeContinueListeningRepository([_item(1)]);
    final gated = _GatedItunesApi();
    await pumpApp(tester, itunes: gated, continueListening: repo);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(_section, findsOneWidget);
    expect(find.text('Featured'), findsNothing);

    gated.chartsGate.complete(const Err(NetworkFailure('down')));
    await settle(tester);
    expect(_section, findsOneWidget);
    expect(find.text("You're offline"), findsOneWidget);
    expect(
      tester.getTopLeft(_section).dy,
      lessThan(tester.getTopLeft(find.text("You're offline")).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('play resumes from the saved position and stays on Home', (
    tester,
  ) async {
    final episode = testEpisode(_feed, 1);
    final engine = FakePlaybackEngine();
    final progress = FakeProgressStore();
    progress.states[episode.id] = EpisodeState(
      episodeId: episode.id,
      feedUrl: _feed,
      position: const Duration(minutes: 7),
      updatedAt: DateTime.utc(2026),
    );
    final podcasts = FakePodcastRepository()
      ..put(const Podcast(feedUrl: _feed, title: 'The Show'), [episode]);

    final container = await pumpApp(
      tester,
      itunes: _charts(),
      engine: engine,
      progress: progress,
      podcasts: podcasts,
      continueListening: FakeContinueListeningRepository([_item(1)]),
    );
    await settle(tester);

    await tester.ensureVisible(find.byTooltip('Resume Episode 1'));
    await settle(tester);
    await tester.tap(find.byTooltip('Resume Episode 1'));
    await settle(tester);

    expect(engine.calls, ['playEpisode:${episode.id}']);
    expect(engine.lastStartAt, const Duration(minutes: 6, seconds: 58));
    expect(
      routerOf(container).routerDelegate.currentConfiguration.uri.path,
      '/home',
    );

    await tester.tap(find.byTooltip('Pause Episode 1'));
    await settle(tester);
    expect(engine.calls.last, 'pause');
  });

  testWidgets('tapping a card opens the episode in the Home tab', (
    tester,
  ) async {
    final episode = testEpisode(_feed, 1);
    final engine = FakePlaybackEngine();
    await pumpApp(
      tester,
      itunes: _charts(),
      engine: engine,
      podcasts: FakePodcastRepository()
        ..put(const Podcast(feedUrl: _feed, title: 'The Show'), [episode]),
      continueListening: FakeContinueListeningRepository([_item(1)]),
    );
    await settle(tester);

    await tester.ensureVisible(find.text('Episode 1'));
    await settle(tester);
    await tester.tap(find.text('Episode 1'));
    await settle(tester);

    final screen = tester.widget<EpisodeScreen>(find.byType(EpisodeScreen));
    expect(screen.episodeId, episode.id);
    expect(
      GoRouterState.of(tester.element(find.byType(EpisodeScreen))).uri.path,
      '/home/episode',
    );
    expect(engine.calls, isEmpty);
  });

  testWidgets('a card stays under the finger when playing it re-sorts', (
    tester,
  ) async {
    final episodes = [for (var i = 1; i <= 3; i++) testEpisode(_feed, i)];
    final engine = FakePlaybackEngine();
    final repo = FakeContinueListeningRepository([
      _item(1),
      _item(2),
      _item(3),
    ]);
    await pumpApp(
      tester,
      itunes: _charts(),
      engine: engine,
      podcasts: FakePodcastRepository()
        ..put(const Podcast(feedUrl: _feed, title: 'The Show'), episodes),
      continueListening: repo,
      size: const Size(1000, 900),
    );
    await settle(tester);
    await tester.ensureVisible(_row);
    await settle(tester);

    final spot = tester.getCenter(find.byTooltip('Resume Episode 3'));
    await tester.tapAt(spot);
    await settle(tester);
    // The first progress save makes it the most recent.
    repo.items = [_item(3, positionMinutes: 8), _item(1), _item(2)];
    await settle(tester);

    expect(tester.getCenter(find.byTooltip('Pause Episode 3')), spot);
    expect(find.text('22 min left'), findsOneWidget);
    await tester.tapAt(spot);
    await settle(tester);
    expect(engine.calls, ['playEpisode:${episodes[2].id}', 'pause']);
  });

  testWidgets('holds the order on screen and re-sorts on the next visit', (
    tester,
  ) async {
    final repo = FakeContinueListeningRepository([
      _item(1),
      _item(2),
      _item(3),
    ]);
    final container = await pumpApp(
      tester,
      itunes: _charts(),
      continueListening: repo,
      size: const Size(1400, 900),
    );
    await settle(tester);

    List<String> shown() {
      final titles = find.textContaining(RegExp(r'^Episode \d$'));
      final byX = titles.evaluate().toList()
        ..sort(
          (a, b) => tester
              .getTopLeft(find.byWidget(a.widget))
              .dx
              .compareTo(tester.getTopLeft(find.byWidget(b.widget)).dx),
        );
      return [for (final e in byX) (e.widget as Text).data!];
    }

    expect(shown(), ['Episode 1', 'Episode 2', 'Episode 3']);

    repo.items = [_item(3), _item(1), _item(2)];
    await settle(tester);
    expect(shown(), ['Episode 1', 'Episode 2', 'Episode 3']);

    // A new listen goes first, a finished one drops out and one that moves up
    // into the limit goes last.
    repo.items = [_item(4), _item(3), _item(1), _item(5)];
    await settle(tester);
    expect(shown(), ['Episode 4', 'Episode 1', 'Episode 3', 'Episode 5']);

    // Changes made on another tab show in their own order on return.
    routerOf(container).go(Routes.library);
    await settle(tester);
    repo.items = [_item(5), _item(3), _item(4), _item(1)];
    await settle(tester);
    routerOf(container).go(Routes.home);
    await settle(tester);
    expect(shown(), ['Episode 5', 'Episode 3', 'Episode 4', 'Episode 1']);
  });

  testWidgets('the loaded episode keeps its card when rewound to the start', (
    tester,
  ) async {
    final episodes = [for (var i = 1; i <= 2; i++) testEpisode(_feed, i)];
    final engine = FakePlaybackEngine();
    final repo = FakeContinueListeningRepository([_item(1)]);
    await pumpApp(
      tester,
      itunes: _charts(),
      engine: engine,
      continueListening: repo,
    );
    await settle(tester);

    await engine.playEpisode(episodes[0]);
    await settle(tester);
    repo.items = [_item(1, positionMinutes: 0)];
    await settle(tester);
    expect(find.text('Episode 1'), findsWidgets);
    expect(find.text('30 min left'), findsOneWidget);

    // Something else in the player: nothing left to continue.
    await engine.playEpisode(episodes[1]);
    await settle(tester);
    expect(_section, findsNothing);

    // One that never had a card doesn't get one at the start.
    repo.items = [_item(2, positionMinutes: 0)];
    await settle(tester);
    expect(_section, findsNothing);
  });

  testWidgets('updates live and keeps scroll position on progress saves', (
    tester,
  ) async {
    final repo = FakeContinueListeningRepository([
      for (var i = 1; i <= 8; i++) _item(i),
    ]);
    await pumpApp(tester, itunes: _charts(), continueListening: repo);
    await settle(tester);

    final scrollable = find.descendant(
      of: _row,
      matching: find.byType(Scrollable),
    );
    await tester.ensureVisible(_row);
    await settle(tester);
    await tester.drag(scrollable, const Offset(-300, 0));
    await settle(tester);
    final before = tester.state<ScrollableState>(scrollable).position.pixels;
    expect(before, greaterThan(0));

    repo.items = [
      _item(1, positionMinutes: 12),
      for (var i = 2; i <= 8; i++) _item(i),
    ];
    await settle(tester);
    expect(find.text('18 min left'), findsOneWidget);
    expect(tester.state<ScrollableState>(scrollable).position.pixels, before);

    // Finished episodes drop out; the last one takes the section with it.
    repo.items = [_item(2)];
    await settle(tester);
    expect(find.text('Episode 1'), findsNothing);
    expect(find.text('Episode 2'), findsOneWidget);

    repo.items = [];
    await settle(tester);
    expect(_section, findsNothing);
  });

  testWidgets('no overflow at 200% text on narrow and wide screens', (
    tester,
  ) async {
    final repo = FakeContinueListeningRepository([
      (
        episodeId: 'long',
        title: 'A very long episode title that goes on and on ' * 3,
        showTitle: 'An equally long show name that cannot possibly fit',
        artworkUrl: null,
        position: const Duration(minutes: 1),
        duration: const Duration(hours: 3, minutes: 59),
      ),
      _item(2),
    ]);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    for (final size in const [Size(320, 640), Size(412, 892), Size(900, 800)]) {
      for (final api in [
        _charts(),
        FakeItunesApi(charts: const Err(NetworkFailure('down'))),
      ]) {
        await pumpApp(tester, itunes: api, continueListening: repo, size: size);
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        await settle(tester);
        expect(_section, findsOneWidget, reason: '$size');
        expect(tester.takeException(), isNull, reason: '$size');
      }
    }
  });

  testWidgets('cards and play buttons are labelled 48dp targets', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await pumpApp(
        tester,
        itunes: _charts(),
        continueListening: FakeContinueListeningRepository([_item(1)]),
      );
      await settle(tester);
      await tester.ensureVisible(_row);
      await settle(tester);

      final card = tester.getSemantics(
        find.bySemanticsLabel('Episode 1, The Show, 23 min left'),
      );
      expect(card.flagsCollection.isButton, isTrue);
      expect(card.rect.height, greaterThanOrEqualTo(48));
      expect(card.rect.width, greaterThanOrEqualTo(48));

      final button = find.ancestor(
        of: find.byIcon(Icons.play_arrow_rounded),
        matching: find.byType(IconButton),
      );
      expect(find.byTooltip('Resume Episode 1'), findsOneWidget);
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(button).width, greaterThanOrEqualTo(48));
    } finally {
      handle.dispose();
    }
  });
}

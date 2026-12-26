import 'dart:async';
import 'dart:ui' show DisplayFeature, DisplayFeatureState;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/library/presentation/library_screen.dart';
import 'package:pod_cast_app/features/player/presentation/mini_player.dart';
import 'package:pod_cast_app/features/player/presentation/now_playing_screen.dart';
import 'package:pod_cast_app/features/player/presentation/play_pause_button.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';
import 'package:pod_cast_app/features/podcast/presentation/episode_screen.dart';
import 'package:pod_cast_app/features/podcast/presentation/podcast_screen.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_screen.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_screen.dart';
import 'package:pod_cast_app/features/settings/presentation/storage_breakdown_screen.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/podcast_card.dart';
import 'package:pod_cast_app/ui/components/subscribe_button.dart';
import 'package:podcast_core/podcast_core.dart';

import '../helpers/fakes.dart';
import '../helpers/fold.dart';
import '../helpers/pump_app.dart';

const _cover = Size(412, 892);
const _inner = Size(840, 700);
const _hinge = Rect.fromLTWH(400, 0, 40, 700);
const _tabletopFold = 446.0;

final _book = [verticalFold(_inner, at: _hinge.left, thickness: _hinge.width)];
final _tabletop = [horizontalFold(_cover, at: _tabletopFold)];

/// Shows A to L in the library, each with [episodes] episodes.
Future<ProviderContainer> _pump(
  WidgetTester tester, {
  Size size = _cover,
  List<DisplayFeature> features = const [],
  FakePlaybackEngine? engine,
  FakeDownloadRepository? downloads,
  int episodes = 40,
}) async {
  tester.view.displayFeatures = features;
  final library = FakeLibraryRepository();
  final podcasts = FakePodcastRepository();
  for (final name in 'LKJIHGFEDCBA'.split('')) {
    final show = Podcast(feedUrl: 'f$name', title: 'Show $name', author: 'Me');
    await library.subscribe(show);
    podcasts.put(show, [
      for (var i = episodes; i > 0; i--) testEpisode('f$name', i),
    ]);
  }
  final c = await pumpApp(
    tester,
    size: size,
    library: library,
    podcasts: podcasts,
    engine: engine,
    downloads: downloads,
    initialLocation: Routes.library,
  );
  await settle(tester);
  return c;
}

FakeDownloadRepository _downloaded(Episode episode) => FakeDownloadRepository()
  ..podcasts[episode.feedUrl] = Podcast(
    feedUrl: episode.feedUrl,
    title: 'Stored Show',
  )
  ..feeds[episode.id] = episode.feedUrl
  ..entryEpisodes[episode.id] = episode
  ..rows[episode.id] = DownloadInfo(
    episodeId: episode.id,
    status: DownloadStatus.complete,
    relativePath: 'episodes/1.mp3',
    bytesDone: 1500000,
    updatedAt: DateTime.utc(2026, 2),
  );

Future<void> _refold(
  WidgetTester tester,
  Size size, [
  List<DisplayFeature> features = const [],
]) async {
  setWindow(tester, size, features);
  await settle(tester);
  await settle(tester);
}

Finder _card(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(PodcastCard));

Future<void> _tapCard(WidgetTester tester, String title) async {
  await tester.tap(_card(title));
  await settle(tester);
}

/// Every button, text and slider on screen stays off [fold].
void _expectClearOf(WidgetTester tester, Rect fold) {
  for (final type in [
    Text,
    IconButton,
    FilledButton,
    InkWell,
    Slider,
    ArtworkImage,
    PlayPauseButton,
    ListTile,
    TextField,
  ]) {
    for (final e in find.byType(type).hitTestable().evaluate()) {
      final box = e.renderObject! as RenderBox;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      expect(
        rect.overlaps(fold) ||
            // A fold has no thickness to overlap.
            (fold.height == 0 &&
                rect.top < fold.top - 0.5 &&
                rect.bottom > fold.top + 0.5),
        isFalse,
        reason: '$type at $rect: ${e.widget}',
      );
    }
  }
}

PodcastScreen _podcast(WidgetTester tester) =>
    tester.widget(find.byType(PodcastScreen));

void main() {
  group('book', () {
    testWidgets('the library and a show sit on either side of the hinge', (
      tester,
    ) async {
      final c = await _pump(tester, size: _inner, features: _book);
      expect(find.text('Pick a show'), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(
        tester.getRect(find.byType(NavigationBar)).right,
        lessThanOrEqualTo(_hinge.left),
      );
      _expectClearOf(tester, _hinge);

      await _tapCard(tester, 'Show A');
      expect(find.text('Pick a show'), findsNothing);
      expect(
        tester.getRect(find.byType(PodcastScreen)),
        const Rect.fromLTRB(440, 0, 840, 700),
      );
      expect(
        tester.getRect(find.byType(LibraryScreen)).right,
        lessThanOrEqualTo(_hinge.left),
      );
      expect(
        routerOf(c).routerDelegate.currentConfiguration.uri.path,
        '/library/podcast',
      );
      _expectClearOf(tester, _hinge);
    });

    testWidgets('picking another show replaces the open one', (tester) async {
      await _pump(tester, size: _inner, features: _book);
      await _tapCard(tester, 'Show A');
      await tester.tap(find.text('Episode 40'));
      await settle(tester);
      expect(find.byType(EpisodeScreen), findsOneWidget);
      expect(find.byType(PodcastScreen), findsNothing);

      await _tapCard(tester, 'Show B');
      await settle(tester);
      expect(find.byType(EpisodeScreen), findsNothing);
      expect(_podcast(tester).feedUrl, 'fB');

      // Back closes the detail, whatever was opened before it.
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(PodcastScreen), findsNothing);
      expect(find.byType(LibraryScreen), findsOneWidget);
      expect(find.text('Pick a show'), findsOneWidget);
    });

    testWidgets('back steps through the detail pane, then the list', (
      tester,
    ) async {
      await _pump(tester, size: _inner, features: _book);
      await _tapCard(tester, 'Show A');
      await tester.tap(find.text('Episode 40'));
      await settle(tester);

      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(EpisodeScreen), findsNothing);
      expect(find.byType(PodcastScreen), findsOneWidget);
    });

    testWidgets('the player opens over the detail; the list stays usable', (
      tester,
    ) async {
      final engine = FakePlaybackEngine();
      final c = await _pump(
        tester,
        size: _inner,
        features: _book,
        engine: engine,
      );
      await engine.playEpisode(testEpisode('fA', 1), autoplay: false);
      await settle(tester);
      expect(
        tester.getRect(find.byKey(playerPanelKey)).right,
        lessThanOrEqualTo(_hinge.left),
      );
      _expectClearOf(tester, _hinge);

      c.read(playerPanelProvider.notifier).expand();
      await settle(tester);
      expect(
        tester.getRect(find.byKey(playerPanelKey)),
        const Rect.fromLTRB(440, 0, 840, 700),
      );
      expect(find.byType(NavigationBar).hitTestable(), findsOneWidget);
      _expectClearOf(tester, _hinge);

      await _tapCard(tester, 'Show B');
      await settle(tester);
      expect(find.byType(NowPlayingScreen), findsNothing);
      expect(_podcast(tester).feedUrl, 'fB');
    });

    testWidgets('back closes the player before the detail', (tester) async {
      final engine = FakePlaybackEngine();
      final c = await _pump(
        tester,
        size: _inner,
        features: _book,
        engine: engine,
      );
      await _tapCard(tester, 'Show A');
      await engine.playEpisode(testEpisode('fA', 1), autoplay: false);
      await settle(tester);
      c.read(playerPanelProvider.notifier).expand();
      await settle(tester);
      expect(find.byType(PodcastScreen), findsNothing);

      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(NowPlayingScreen), findsNothing);
      expect(find.byType(PodcastScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(PodcastScreen), findsNothing);
    });

    testWidgets('settings: categories left, their settings right', (
      tester,
    ) async {
      final c = await _pump(tester, size: _inner, features: _book);
      unawaited(routerOf(c).push(Routes.settings));
      await settle(tester);
      await tester.tap(find.text('Appearance'));
      await settle(tester);

      expect(
        tester.getRect(find.widgetWithText(ListTile, 'Playback')).right,
        lessThanOrEqualTo(_hinge.left),
      );
      expect(
        tester.getRect(find.text('Theme').hitTestable()).left,
        greaterThanOrEqualTo(_hinge.right),
      );
      _expectClearOf(tester, _hinge);
    });

    testWidgets('the new settings pages stay in the right pane', (
      tester,
    ) async {
      final c = await _pump(tester, size: _inner, features: _book);
      for (final path in [
        Routes.autoDownloadSettings,
        Routes.storageSettings,
      ]) {
        unawaited(routerOf(c).push(path));
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(
          tester.getRect(find.byType(AppBar)).left,
          greaterThanOrEqualTo(_hinge.right),
          reason: path,
        );
        _expectClearOf(tester, _hinge);
        routerOf(c).pop();
        await settle(tester);
      }
    });

    testWidgets('a long press opens its sheet in the right pane', (
      tester,
    ) async {
      await _pump(tester, size: _inner, features: _book);
      await tester.longPress(_card('Show A'));
      await settle(tester);
      expect(
        tester.getRect(find.byType(BottomSheet)).left,
        greaterThanOrEqualTo(_hinge.right),
      );
    });

    testWidgets('a downloaded episode in Library opens beside the list', (
      tester,
    ) async {
      final episode = testEpisode('fB', 7);
      await _pump(
        tester,
        size: _inner,
        features: _book,
        downloads: _downloaded(episode),
      );
      await _tapCard(tester, 'Show A');
      await tester.tap(find.widgetWithText(Tab, 'Downloads'));
      await settle(tester);
      await tester.tap(find.text('Episode 7'));
      await settle(tester);
      expect(
        tester.widget<EpisodeScreen>(find.byType(EpisodeScreen)).episodeId,
        episode.id,
      );

      // It took the place of the show.
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(EpisodeScreen), findsNothing);
      expect(find.byType(PodcastScreen), findsNothing);
      expect(find.byType(LibraryScreen), findsOneWidget);
    });

    testWidgets('sheets, dialogs and snackbars open in the right pane', (
      tester,
    ) async {
      final engine = FakePlaybackEngine();
      final c = await _pump(
        tester,
        size: _inner,
        features: _book,
        engine: engine,
      );
      await tester.tap(find.byTooltip('Up next'));
      await settle(tester);
      expect(
        tester.getRect(find.byType(QueueScreen)).left,
        greaterThanOrEqualTo(_hinge.right),
      );
      routerOf(c).pop();
      await settle(tester);

      await _tapCard(tester, 'Show A');
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byType(SubscribeButton));
        await settle(tester);
      }
      await settle(tester);
      expect(
        tester
            .getRect(
              find.descendant(
                of: find.byType(SnackBar),
                matching: find.byType(Material),
              ),
            )
            .left,
        greaterThanOrEqualTo(_hinge.right),
      );
    });
  });

  group('tabletop', () {
    testWidgets('Now Playing: artwork above the fold, controls below', (
      tester,
    ) async {
      final engine = FakePlaybackEngine();
      final c = await _pump(tester, features: _tabletop, engine: engine);
      await engine.playEpisode(testEpisode('fA', 1), autoplay: false);
      await settle(tester);
      // The control deck.
      expect(
        tester.getRect(find.byType(MiniPlayer)).top,
        greaterThanOrEqualTo(_tabletopFold),
      );
      expect(find.byTooltip('Skip back 10 seconds'), findsOneWidget);

      c.read(playerPanelProvider.notifier).expand();
      await settle(tester);
      expect(tester.takeException(), isNull);
      final player = find.byType(NowPlayingScreen);
      Rect inPlayer(Type type) => tester.getRect(
        find.descendant(of: player, matching: find.byType(type)),
      );
      expect(inPlayer(ArtworkImage).bottom, lessThanOrEqualTo(_tabletopFold));
      expect(
        inPlayer(ArtworkImage),
        nowPlayingArtworkRect(
          _cover,
          EdgeInsets.zero,
          TextDirection.ltr,
          fold: const Rect.fromLTWH(0, _tabletopFold, 412, 0),
        ),
      );
      expect(inPlayer(Slider).top, greaterThanOrEqualTo(_tabletopFold));
      expect(
        inPlayer(PlayPauseButton).top,
        greaterThanOrEqualTo(_tabletopFold),
      );
      expect(inPlayer(PlayPauseButton).bottom, lessThanOrEqualTo(892));
      _expectClearOf(tester, const Rect.fromLTWH(0, _tabletopFold, 412, 0));
    });

    testWidgets('a wide tabletop puts the titles beside the artwork', (
      tester,
    ) async {
      const size = Size(700, 640);
      final engine = FakePlaybackEngine();
      final c = await _pump(
        tester,
        size: size,
        features: [horizontalFold(size, at: 300, thickness: 30)],
        engine: engine,
      );
      expect(find.byType(NavigationRail), findsNothing);
      await engine.playEpisode(testEpisode('fA', 1), autoplay: false);
      await settle(tester);
      c.read(playerPanelProvider.notifier).expand();
      await settle(tester);
      expect(tester.takeException(), isNull);
      _expectClearOf(tester, const Rect.fromLTWH(0, 300, 700, 30));
      final art = tester.getRect(
        find.descendant(
          of: find.byType(NowPlayingScreen),
          matching: find.byType(ArtworkImage),
        ),
      );
      final title = tester.getRect(
        find.descendant(
          of: find.byType(NowPlayingScreen),
          matching: find.text('Episode 1'),
        ),
      );
      expect(title.left, greaterThan(art.right));
    });

    testWidgets('podcast: header above the fold, episodes below', (
      tester,
    ) async {
      await _pump(tester);
      await _tapCard(tester, 'Show A');
      await tester.drag(find.text('Episode 40'), const Offset(0, -600));
      await settle(tester);
      final top = tester
          .widgetList<Text>(find.textContaining('Episode ').hitTestable())
          .map((t) => t.data)
          .skip(2)
          .first!;

      await _refold(tester, _cover, _tabletop);
      expect(
        tester.getRect(find.byType(SubscribeButton)).bottom,
        lessThanOrEqualTo(_tabletopFold),
      );
      expect(
        tester.getRect(find.text(top)).top,
        greaterThanOrEqualTo(_tabletopFold - 200),
      );
      for (final e in find.byType(EpisodeListItem).hitTestable().evaluate()) {
        final box = e.renderObject! as RenderBox;
        expect(
          box.localToGlobal(box.size.bottomLeft(Offset.zero)).dy,
          greaterThan(_tabletopFold),
        );
      }

      // The list does not lose its place, and gets the header back.
      await _refold(tester, _cover);
      expect(find.text(top).hitTestable(), findsOneWidget);
    });

    testWidgets('other screens stay above the fold', (tester) async {
      await _pump(tester, features: _tabletop);
      expect(
        tester.getRect(find.byType(LibraryScreen)).bottom,
        greaterThanOrEqualTo(_tabletopFold),
      );
      expect(
        tester.getRect(find.byType(GridView)).bottom,
        lessThanOrEqualTo(_tabletopFold),
      );
      expect(
        tester.getRect(find.byType(NavigationBar)).top,
        greaterThanOrEqualTo(_tabletopFold),
      );
    });

    testWidgets('propping it up while playing opens the player for as long', (
      tester,
    ) async {
      final engine = FakePlaybackEngine();
      final c = await _pump(tester, engine: engine);
      await engine.playEpisode(testEpisode('fA', 1));
      await settle(tester);

      await _refold(tester, _cover, _tabletop);
      expect(find.byType(NowPlayingScreen), findsOneWidget);
      await _refold(tester, _cover);
      expect(find.byType(NowPlayingScreen), findsNothing);

      // One the listener opened stays open.
      c.read(playerPanelProvider.notifier).expand();
      await settle(tester);
      await _refold(tester, _cover, _tabletop);
      await _refold(tester, _cover);
      expect(find.byType(NowPlayingScreen), findsOneWidget);
    });

    testWidgets('paused audio does not open the player', (tester) async {
      final engine = FakePlaybackEngine();
      await _pump(tester, engine: engine);
      await engine.playEpisode(testEpisode('fA', 1), autoplay: false);
      await settle(tester);
      await _refold(tester, _cover, _tabletop);
      expect(find.byType(NowPlayingScreen), findsNothing);
    });
  });

  group('folding and unfolding', () {
    testWidgets('keeps the route, the open show and the scroll offsets', (
      tester,
    ) async {
      final c = await _pump(tester);
      final library = tester.state(
        find.descendant(
          of: find.byType(LibraryScreen),
          matching: find.byType(Scaffold),
        ),
      );
      await _tapCard(tester, 'Show A');
      final show = tester.state(find.byType(PodcastScreen));
      ScrollPosition position() => tester
          .stateList<ScrollableState>(
            find.descendant(
              of: find.byType(PodcastScreen),
              matching: find.byType(Scrollable),
            ),
          )
          .first
          .position;
      await tester.drag(find.text('Episode 40'), const Offset(0, -500));
      await settle(tester);
      final offset = position().pixels;
      expect(offset, greaterThan(300));
      final location = routerOf(c).routerDelegate.currentConfiguration;

      for (final (size, features) in [
        (_inner, _book),
        (_inner, const <DisplayFeature>[]),
        (_cover, const <DisplayFeature>[]),
      ]) {
        await _refold(tester, size, features);
        expect(tester.takeException(), isNull);
        expect(tester.state(find.byType(PodcastScreen)), same(show));
        expect(position().pixels, offset);
        expect(routerOf(c).routerDelegate.currentConfiguration, location);
      }
      // Folded, the show covers the library; back returns to it.
      expect(find.byType(LibraryScreen), findsNothing);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(
        tester.state(
          find.descendant(
            of: find.byType(LibraryScreen),
            matching: find.byType(Scaffold),
          ),
        ),
        same(library),
      );
    });

    testWidgets('the tab button returns to the list in every layout', (
      tester,
    ) async {
      final c = await _pump(tester, size: _inner, features: _book);
      for (final (size, features) in [
        (_inner, _book),
        (_cover, _tabletop),
        (_cover, const <DisplayFeature>[]),
      ]) {
        await _refold(tester, _inner, _book);
        await _tapCard(tester, 'Show A');
        await _refold(tester, size, features);
        expect(find.byType(PodcastScreen), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Library'),
          ),
        );
        await settle(tester);
        await settle(tester);
        expect(
          routerOf(c).routerDelegate.currentConfiguration.uri.path,
          Routes.library,
        );
        expect(find.byType(PodcastScreen), findsNothing);
        expect(find.byType(LibraryScreen), findsOneWidget);
      }
    });

    testWidgets('unfolding shows the artwork of the card that was opened', (
      tester,
    ) async {
      await _pump(tester);
      await _tapCard(tester, 'Show A');
      await settle(tester);
      await _refold(tester, _inner, _book);
      final art = find.descendant(
        of: _card('Show A'),
        matching: find.byType(CustomPaint),
      );
      final other = find.descendant(
        of: _card('Show B'),
        matching: find.byType(CustomPaint),
      );
      expect(other, findsWidgets);
      expect(art.evaluate().length, other.evaluate().length);

      // Folded again, back still flies it home.
      await _refold(tester, _cover);
      await tester.binding.handlePopRoute();
      await settle(tester);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(art, findsWidgets);
    });

    testWidgets('moves the open show to its pane instead of jumping', (
      tester,
    ) async {
      await _pump(tester);
      await _tapCard(tester, 'Show A');
      setWindow(tester, _inner, _book);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final moving = tester.getRect(
        find.descendant(
          of: find.byType(PodcastScreen),
          matching: find.byType(Scaffold),
        ),
      );
      expect(moving.left, inExclusiveRange(0, 440));
      await settle(tester);
    });

    testWidgets('keeps the open player open', (tester) async {
      final engine = FakePlaybackEngine();
      final c = await _pump(tester, engine: engine);
      await engine.playEpisode(testEpisode('fA', 1));
      await settle(tester);
      c.read(playerPanelProvider.notifier).expand();
      await settle(tester);
      final calls = [...engine.calls];

      for (final (size, features) in [
        (_inner, _book),
        (_cover, _tabletop),
        (_inner, const <DisplayFeature>[]),
        (_cover, const <DisplayFeature>[]),
      ]) {
        await _refold(tester, size, features);
        expect(tester.takeException(), isNull);
        expect(find.byType(NowPlayingScreen), findsOneWidget);
      }
      expect(engine.calls, calls);
    });

    testWidgets('settings keep the picked category', (tester) async {
      final c = await _pump(tester, size: _inner, features: _book);
      unawaited(routerOf(c).push(Routes.settings));
      await settle(tester);
      await tester.tap(find.text('About'));
      await settle(tester);

      await _refold(tester, _cover);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text('About').hitTestable(), findsOneWidget);
      await _refold(tester, _inner, _book);
      final tile = tester.widget<ListTile>(
        find.widgetWithText(ListTile, 'About'),
      );
      expect(tile.selected, isTrue);
    });
  });

  group('open and flat', () {
    testWidgets('a show opens beside the list, divided at the crease', (
      tester,
    ) async {
      const size = Size(880, 700);
      await _pump(
        tester,
        size: size,
        features: [
          verticalFold(size, at: 440, state: DisplayFeatureState.postureFlat),
        ],
      );
      final grid = find.byType(GridView);
      expect(tester.getRect(grid).right, 880);

      await _tapCard(tester, 'Show A');
      final pane = tester.getRect(
        find.descendant(
          of: find.byType(PodcastScreen),
          matching: find.byType(Scaffold),
        ),
      );
      expect(pane.left, closeTo(440, 0.5));
      expect(tester.getRect(grid).right, closeTo(440, 0.5));

      await _tapCard(tester, 'Show B');
      expect(_podcast(tester).feedUrl, 'fB');
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(PodcastScreen), findsNothing);
      expect(tester.getRect(grid).right, 880);
    });

    testWidgets('the search text survives opening a result beside it', (
      tester,
    ) async {
      tester.view.displayFeatures = _book;
      final c = await pumpApp(
        tester,
        size: _inner,
        itunes: FakeItunesApi(
          searchResults: const {
            'news': Ok([
              PodcastSearchResult(
                itunesId: 7,
                title: 'Morning Show',
                feedUrl: 'https://feeds.test/news.xml',
              ),
            ]),
          },
        ),
        initialLocation: '/search?q=news',
      );
      await settle(tester);
      await settle(tester);
      await tester.tap(find.text('Morning Show'));
      await settle(tester);

      expect(_podcast(tester).feedUrl, 'https://feeds.test/news.xml');
      expect(find.widgetWithText(TextField, 'news'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(PodcastScreen), findsNothing);
      expect(find.widgetWithText(TextField, 'news'), findsOneWidget);
      expect(
        routerOf(c).routerDelegate.currentConfiguration.uri.path,
        Routes.search,
      );
    });
  });

  group('short windows', () {
    for (final (size, keyboard) in const [
      (Size(640, 300), 0.0),
      (Size(700, 412), 0.0),
      (Size(800, 480), 280.0),
    ]) {
      testWidgets('the rail fits $size with a $keyboard keyboard', (
        tester,
      ) async {
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
        await _pump(tester, size: size);
        expect(tester.takeException(), isNull);
        expect(find.byType(NavigationRail), findsOneWidget);
        await tester.ensureVisible(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.text('Library'),
          ),
        );
      });
    }

    testWidgets('play stays above the system bar without chapters', (
      tester,
    ) async {
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
      tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 48);
      final engine = FakePlaybackEngine();
      final c = await _pump(tester, size: const Size(360, 640), engine: engine);
      await engine.playEpisode(
        testEpisode('fA', 1).copyWith(
          title: 'A title that is long enough to take all three of the lines',
        ),
        podcast: const Podcast(feedUrl: 'fA', title: 'Show A'),
        autoplay: false,
      );
      await settle(tester);
      c.read(playerPanelProvider.notifier).expand();
      await settle(tester);
      final play = tester.getRect(
        find.descendant(
          of: find.byType(NowPlayingScreen),
          matching: find.byType(PlayPauseButton),
        ),
      );
      expect(play.bottom, lessThanOrEqualTo(640 - 48));
    });
  });

  for (final (size, features) in [
    (_cover, const <DisplayFeature>[]),
    (_inner, _book),
  ]) {
    testWidgets('a show opens from the storage list at $size', (tester) async {
      final c = await _pump(
        tester,
        size: size,
        features: features,
        downloads: _downloaded(testEpisode('fB', 7)),
      );
      tester.view.padding = const FakeViewPadding(bottom: 48);
      addTearDown(tester.view.resetPadding);
      unawaited(routerOf(c).push(Routes.settings));
      await settle(tester);
      unawaited(routerOf(c).push(Routes.storageSettings));
      await settle(tester);
      await tester.tap(find.text('Stored Show'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(_podcast(tester).feedUrl, 'fB');
      expect(
        tester.getRect(find.byType(PodcastScreen)).bottom,
        lessThanOrEqualTo(size.height - 48),
        reason: 'under the system bar',
      );

      // An episode opened from there stacks on top as well.
      await tester.tap(find.text('Episode 40'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(EpisodeScreen), findsOneWidget);

      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(EpisodeScreen), findsNothing);
      expect(find.byType(PodcastScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(PodcastScreen), findsNothing);
      expect(find.byType(StorageBreakdownScreen), findsOneWidget);
    });
  }

  testWidgets('a phone in landscape shows a show full screen', (tester) async {
    await _pump(tester, size: const Size(915, 412));
    expect(find.byType(NavigationRail), findsOneWidget);
    await _tapCard(tester, 'Show A');
    expect(find.byType(LibraryScreen), findsNothing);
    final rail = tester.getRect(find.byType(NavigationRail));
    expect(
      tester.getRect(find.byType(PodcastScreen)).width,
      closeTo(915 - rail.width, 2),
    );

    // The same width with more height has room for both.
    await _refold(tester, const Size(915, 480));
    expect(find.byType(LibraryScreen), findsOneWidget);
    expect(find.byType(PodcastScreen), findsOneWidget);
  });

  testWidgets('card artwork is not rebuilt by its flight on a phone', (
    tester,
  ) async {
    await _pump(tester);
    Element art() => find
        .descendant(
          of: find.ancestor(
            of: find.text('Show A', skipOffstage: false),
            matching: find.byType(PodcastCard, skipOffstage: false),
          ),
          matching: find.byType(CustomPaint, skipOffstage: false),
          skipOffstage: false,
        )
        .evaluate()
        .first;
    final before = art();
    await _tapCard(tester, 'Show A');
    await settle(tester);
    expect(art(), same(before));
    await tester.binding.handlePopRoute();
    await settle(tester);
    await settle(tester);
    expect(art(), same(before));
  });

  testWidgets('predictive back closes only the detail beside the list', (
    tester,
  ) async {
    await _pump(tester, size: _inner, features: _book);
    await _tapCard(tester, 'Show A');
    for (final (method, args) in [
      (
        'startBackGesture',
        <String, Object?>{
          'touchOffset': <double>[5, 300],
          'progress': 0.0,
          'swipeEdge': 0,
        },
      ),
      ('commitBackGesture', null),
    ]) {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.backGesture.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
        (_) {},
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.byType(PodcastScreen), findsNothing);
    expect(find.byType(LibraryScreen), findsOneWidget);
  });
}

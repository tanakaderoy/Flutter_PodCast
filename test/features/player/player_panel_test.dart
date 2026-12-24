import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/core/utils/streams.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/presentation/mini_player.dart';
import 'package:pod_cast_app/features/player/presentation/now_playing_screen.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/presentation/podcast_screen.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_screen.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

Rect panelRect(WidgetTester tester) =>
    tester.getRect(find.byKey(playerPanelKey));

/// An engine whose loaded episode can be cleared (playback stopped).
class _StoppableEngine extends FakePlaybackEngine {
  final _np = StreamController<NowPlaying?>.broadcast();
  NowPlaying? _loaded;

  @override
  Stream<NowPlaying?> get nowPlaying => currentThen(() => _loaded, _np.stream);

  @override
  NowPlaying? get currentNowPlaying => _loaded;

  @override
  Future<void> playEpisode(
    Episode episode, {
    Podcast? podcast,
    Duration? startAt,
    bool autoplay = true,
  }) async {
    await super.playEpisode(
      episode,
      podcast: podcast,
      startAt: startAt,
      autoplay: autoplay,
    );
    _loaded = super.currentNowPlaying;
    _np.add(_loaded);
  }

  void unload() {
    _loaded = null;
    _np.add(null);
  }

  Future<void> dispose() => _np.close();
}

Future<void> _backGesture(
  WidgetTester tester,
  String method, [
  double progress = 0,
]) async {
  final withEvent =
      method == 'startBackGesture' || method == 'updateBackGestureProgress';
  final message = const StandardMethodCodec().encodeMethodCall(
    MethodCall(
      method,
      withEvent
          ? <String, Object?>{
              'touchOffset': <double>[5, 300],
              'progress': progress,
              'swipeEdge': 0,
            }
          : null,
    ),
  );
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    SystemChannels.backGesture.name,
    message,
    (_) {},
  );
}

/// Whether the primary focus is inside a widget matched by [finder].
bool _focusIsIn(Finder finder) {
  final focused = FocusManager.instance.primaryFocus?.context;
  if (focused == null) return false;
  return find
      .ancestor(
        of: find.byElementPredicate((e) => e == focused, skipOffstage: false),
        matching: finder,
      )
      .evaluate()
      .isNotEmpty;
}

Future<ProviderContainer> _expanded(
  WidgetTester tester,
  FakePlaybackEngine engine, {
  Episode? episode,
}) async {
  final c = await pumpApp(tester, engine: engine, size: const Size(412, 915));
  await engine.playEpisode(episode ?? testEpisode('f', 1), autoplay: false);
  await settle(tester);
  c.read(playerPanelProvider.notifier).expand();
  await settle(tester);
  expect(find.byType(NowPlayingScreen), findsOneWidget);
  return c;
}

void _reduceMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

String _location(ProviderContainer c) =>
    routerOf(c).routerDelegate.currentConfiguration.uri.toString();

/// A complete back swipe, as Android sends it with gesture navigation.
Future<void> _swipeBack(WidgetTester tester) async {
  await _backGesture(tester, 'startBackGesture');
  await _backGesture(tester, 'updateBackGestureProgress', 0.6);
  await tester.pump();
  await _backGesture(tester, 'commitBackGesture');
  await tester.pumpAndSettle();
}

/// Opens a podcast on top of a tab's first page, as the tabs do.
Future<void> _openPodcast(
  WidgetTester tester,
  ProviderContainer c,
  String base,
) async {
  routerOf(c).go(base);
  await settle(tester);
  unawaited(routerOf(c).push(Routes.podcast('f', base: base)));
  await settle(tester);
}

void main() {
  const full = Rect.fromLTWH(0, 0, 412, 915);

  testWidgets(
    'a second finger on the scrubber mid-pull does not freeze the panel',
    (tester) async {
      await _expanded(tester, FakePlaybackEngine());
      final slider = tester.getCenter(find.byType(Slider));

      final pull = await tester.startGesture(
        const Offset(200, 150),
        pointer: 1,
      );
      await pull.moveBy(const Offset(0, 100));
      // Lands before the next frame stops Now Playing taking pointers.
      final scrub = await tester.startGesture(slider, pointer: 2);
      await tester.pump();
      final mid = panelRect(tester).top;
      expect(mid, greaterThan(50));

      await pull.moveBy(const Offset(0, 350));
      await tester.pump();
      expect(panelRect(tester).top, greaterThan(mid + 300));

      await scrub.up();
      await pull.up();
      await settle(tester);
      expect(find.byType(NowPlayingScreen), findsNothing);
      expect(find.byType(MiniPlayer), findsOneWidget);

      // Not stuck: it opens again and back still collapses it.
      await tester.tap(find.text('Episode 1'));
      await settle(tester);
      expect(panelRect(tester), full);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(NowPlayingScreen), findsNothing);
    },
  );

  testWidgets(
    'pulling down moves the panel, not the content; scrolled notes scroll',
    (tester) async {
      final notes = [
        for (var i = 0; i < 80; i++) '<p>Line $i of the notes.</p>',
      ].join();
      await _expanded(
        tester,
        FakePlaybackEngine(),
        episode: testEpisode('f', 1).copyWith(contentHtml: notes),
      );
      final scrollable = find
          .descendant(
            of: find.byType(NowPlayingScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      double pixels() =>
          tester.state<ScrollableState>(scrollable).position.pixels;

      // Scrolled down, a downward drag scrolls the notes back and never
      // collapses the panel.
      await tester.dragFrom(const Offset(200, 700), const Offset(0, -500));
      await settle(tester);
      final scrolled = pixels();
      expect(scrolled, greaterThan(300));
      final drag = await tester.startGesture(const Offset(200, 300));
      for (var i = 0; i < 5; i++) {
        await drag.moveBy(const Offset(0, 30));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(panelRect(tester), full);
      expect(pixels(), lessThan(scrolled - 100));
      await drag.up();
      await settle(tester);
      expect(panelRect(tester), full);
      expect(find.byType(NowPlayingScreen), findsOneWidget);

      // Back at the top, pulling down moves the panel while the content
      // stays put (no bounce or stretch), then collapses it.
      tester.state<ScrollableState>(scrollable).position.jumpTo(0);
      await settle(tester);
      final pull = await tester.startGesture(const Offset(200, 300));
      for (var i = 0; i < 4; i++) {
        await pull.moveBy(const Offset(0, 40));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(pixels(), 0);
      expect(panelRect(tester).top, greaterThan(100));
      await pull.moveBy(const Offset(0, 300));
      await pull.up();
      await settle(tester);
      expect(find.byType(NowPlayingScreen), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'expanded Now Playing names a route, takes focus and Escape collapses',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        final engine = FakePlaybackEngine();
        await pumpApp(tester, engine: engine, size: const Size(412, 915));
        await engine.playEpisode(testEpisode('f', 1), autoplay: false);
        await settle(tester);

        await tester.tap(find.text('Episode 1'));
        await settle(tester);
        final data = tester
            .getSemantics(find.bySemanticsLabel('Now Playing'))
            .getSemanticsData();
        expect(data.flagsCollection.scopesRoute, isTrue);
        expect(data.flagsCollection.namesRoute, isTrue);
        expect(_focusIsIn(find.byTooltip('Close player')), isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle(tester);
        expect(find.byType(NowPlayingScreen), findsNothing);
        expect(_focusIsIn(find.byType(MiniPlayer)), isTrue);
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets('reduced motion crossfades a tap instead of morphing', (
    tester,
  ) async {
    _reduceMotion(tester);
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine, size: const Size(412, 915));
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);
    final rest = panelRect(tester);

    await tester.tap(find.text('Episode 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 75));
    // Halfway: Now Playing is already full size and the mini-player has not
    // moved; the two only fade.
    expect(panelRect(tester), full);
    expect(tester.getRect(find.byType(MiniPlayer)).top, closeTo(rest.top, 1));
    await settle(tester);
    expect(find.byType(MiniPlayer), findsNothing);
    expect(panelRect(tester), full);

    await tester.tap(find.byTooltip('Close player'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 75));
    expect(panelRect(tester), full);
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsNothing);
    expect(panelRect(tester), rest);
  });

  testWidgets('predictive back shrinks the panel; commit collapses it', (
    tester,
  ) async {
    await _expanded(tester, FakePlaybackEngine());

    await _backGesture(tester, 'startBackGesture');
    await _backGesture(tester, 'updateBackGestureProgress', 0.5);
    await tester.pump();
    expect(panelRect(tester).width, closeTo(412 * 0.95, 0.5));

    await _backGesture(tester, 'cancelBackGesture');
    await settle(tester);
    expect(panelRect(tester), full);
    expect(find.byType(NowPlayingScreen), findsOneWidget);

    await _backGesture(tester, 'startBackGesture');
    await _backGesture(tester, 'updateBackGestureProgress', 0.8);
    await tester.pump();
    await _backGesture(tester, 'commitBackGesture');
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsNothing);
    expect(find.byType(MiniPlayer), findsOneWidget);
  });

  testWidgets('taps on the shell are absorbed while the panel animates', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine, size: const Size(412, 915));
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);
    final account = tester.getCenter(find.byTooltip('Settings and account'));

    await tester.tap(find.text('Episode 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(panelRect(tester).top, greaterThan(account.dy + 50));
    await tester.tapAt(account);
    await settle(tester);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(panelRect(tester), full);
  });

  testWidgets('a restored mini-player starts above the navigation bar', (
    tester,
  ) async {
    _reduceMotion(tester);
    final store = InMemoryKeyValueStore(onboardingDone: false);
    final engine = FakePlaybackEngine();
    final c = await pumpApp(
      tester,
      engine: engine,
      store: store,
      size: const Size(412, 915),
    );
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    final sub = c.listen(nowPlayingProvider, (_, _) {});
    addTearDown(sub.close);
    await settle(tester);
    expect(find.byKey(playerPanelKey), findsNothing);

    store.values['onboarding_done'] = true;
    routerOf(c).go(Routes.home);
    for (var i = 0; i < 10; i++) {
      await tester.pump();
      if (find.byKey(playerPanelKey).evaluate().isNotEmpty) break;
    }
    // First frame: already in its docked place.
    final navTop = tester.getRect(find.byType(NavigationBar)).top;
    expect(panelRect(tester).bottom, closeTo(navTop - 8, 0.5));
  });

  testWidgets('stopping playback while expanded animates the collapse', (
    tester,
  ) async {
    final engine = _StoppableEngine();
    addTearDown(engine.dispose);
    await _expanded(tester, engine);

    engine.unload();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 50));
    final mid = panelRect(tester);
    expect(mid.height, lessThan(914));
    expect(mid.height, greaterThan(300));

    // The collapse, then the mini-player's exit.
    await settle(tester);
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsNothing);
    expect(find.byType(MiniPlayer), findsNothing);
  });

  testWidgets('/player keeps the current page and its extra', (tester) async {
    final engine = FakePlaybackEngine();
    final c = await pumpApp(tester, engine: engine);
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    const hint = PodcastSearchResult(
      itunesId: 7,
      title: 'Hinted Show',
      feedUrl: 'f',
    );
    routerOf(c).go(Routes.podcast('f', base: Routes.library), extra: hint);
    await settle(tester);
    final before = _location(c);
    expect(tester.widget<PodcastScreen>(find.byType(PodcastScreen)).hint, hint);

    routerOf(c).go(Routes.player);
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsOneWidget);
    expect(_location(c), before);
    expect(
      tester
          .widget<PodcastScreen>(
            find.byType(PodcastScreen, skipOffstage: false),
          )
          .hint,
      hint,
    );
  });

  testWidgets('/player over a root page pops back to the shell first', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    final c = await pumpApp(tester, engine: engine);
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    routerOf(c).go(Routes.library);
    await settle(tester);
    unawaited(routerOf(c).push(Routes.settings));
    await settle(tester);
    expect(find.byType(SettingsScreen), findsOneWidget);

    routerOf(c).go(Routes.player);
    // The root page's pop (which re-enables the shell's tickers), then the
    // panel's expansion.
    await settle(tester);
    await settle(tester);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.byType(NowPlayingScreen), findsOneWidget);
    expect(
      routerOf(c).routerDelegate.currentConfiguration.uri.path,
      Routes.library,
    );
  });

  group('back gesture and pages under the player (#46)', () {
    final screen = find.byType(PodcastScreen);

    for (final base in [
      Routes.home,
      Routes.search,
      Routes.inbox,
      Routes.library,
    ]) {
      testWidgets('closes only the player over a podcast in $base', (
        tester,
      ) async {
        final engine = FakePlaybackEngine();
        final c = await pumpApp(tester, engine: engine);
        await _openPodcast(tester, c, base);
        await engine.playEpisode(testEpisode('f', 1), autoplay: false);
        await settle(tester);
        final location = _location(c);
        c.read(playerPanelProvider.notifier).expand();
        await settle(tester);

        await _swipeBack(tester);
        expect(find.byType(NowPlayingScreen), findsNothing);
        expect(screen, findsOneWidget);
        expect(_location(c), location);

        // The next one leaves the podcast screen.
        await _swipeBack(tester);
        expect(screen, findsNothing);
      });
    }

    testWidgets('the back key still closes the player, then the page', (
      tester,
    ) async {
      final engine = FakePlaybackEngine();
      final c = await pumpApp(tester, engine: engine);
      await _openPodcast(tester, c, Routes.library);
      await engine.playEpisode(testEpisode('f', 1), autoplay: false);
      await settle(tester);
      c.read(playerPanelProvider.notifier).expand();
      await settle(tester);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(NowPlayingScreen), findsNothing);
      expect(screen, findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(screen, findsNothing);
    });

    testWidgets('a cancelled gesture changes nothing', (tester) async {
      final engine = FakePlaybackEngine();
      final c = await pumpApp(tester, engine: engine);
      await _openPodcast(tester, c, Routes.library);
      await engine.playEpisode(testEpisode('f', 1), autoplay: false);
      await settle(tester);
      final location = _location(c);
      c.read(playerPanelProvider.notifier).expand();
      await settle(tester);
      final rect = panelRect(tester);

      await _backGesture(tester, 'startBackGesture');
      await _backGesture(tester, 'updateBackGestureProgress', 0.6);
      await tester.pump();
      await _backGesture(tester, 'cancelBackGesture');
      await settle(tester);

      expect(panelRect(tester), rect);
      expect(find.byType(NowPlayingScreen), findsOneWidget);
      expect(_location(c), location);
    });

    testWidgets('while the panel is still opening, closes only the panel', (
      tester,
    ) async {
      final engine = FakePlaybackEngine();
      final c = await pumpApp(tester, engine: engine);
      await _openPodcast(tester, c, Routes.library);
      await engine.playEpisode(testEpisode('f', 1), autoplay: false);
      await settle(tester);
      c.read(playerPanelProvider.notifier).expand();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await _swipeBack(tester);
      expect(find.byType(NowPlayingScreen), findsNothing);
      expect(screen, findsOneWidget);
    });

    testWidgets('leaves the pages of other tabs alone', (tester) async {
      final c = await pumpApp(tester);
      await _openPodcast(tester, c, Routes.library);
      await _openPodcast(tester, c, Routes.search);

      await _swipeBack(tester);
      expect(screen, findsNothing);

      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      expect(screen, findsOneWidget);
    });

    testWidgets('over a page above the shell, pops only that page', (
      tester,
    ) async {
      final c = await pumpApp(tester);
      await _openPodcast(tester, c, Routes.library);
      unawaited(routerOf(c).push(Routes.settings));
      await settle(tester);

      await _swipeBack(tester);
      expect(find.byType(SettingsScreen), findsNothing);
      expect(screen, findsOneWidget);
    });
  });
}

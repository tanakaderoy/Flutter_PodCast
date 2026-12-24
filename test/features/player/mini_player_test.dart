import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/player/presentation/mini_player.dart';
import 'package:pod_cast_app/features/player/presentation/now_playing_screen.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

Rect panelRect(WidgetTester tester) =>
    tester.getRect(find.byKey(playerPanelKey));

void main() {
  testWidgets('appears when something is loaded and toggles playback', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine);
    expect(find.byType(Card), findsNothing);
    expect(find.text('Episode 1'), findsNothing);

    await engine.playEpisode(
      testEpisode('f', 1),
      podcast: const Podcast(feedUrl: 'f', title: 'My Show'),
    );
    await settle(tester);
    final mini = find.byType(MiniPlayer);
    expect(
      find.descendant(of: mini, matching: find.text('Episode 1')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: mini, matching: find.text('My Show')),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(of: mini, matching: find.byTooltip('Pause')),
    );
    await settle(tester);
    expect(engine.calls.last, 'pause');
    expect(
      find.descendant(of: mini, matching: find.byTooltip('Play')),
      findsOneWidget,
    );
  });

  testWidgets('tapping the mini-player opens Now Playing', (tester) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine);
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.text('Episode 1'),
      ),
    );
    await settle(tester);
    expect(find.byTooltip('Close player'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
  });

  testWidgets('dragging halfway grows the panel with the finger', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine, size: const Size(412, 915));
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);

    final rest = panelRect(tester);
    expect(rest.height, closeTo(66, 0.5));
    expect(rest.left, closeTo(8, 0.5));

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(MiniPlayer)),
    );
    await gesture.moveBy(const Offset(0, -150));
    await gesture.moveBy(const Offset(0, -150));
    await tester.pump();

    // Partially expanded: taller, wider and higher, but not full screen.
    final mid = panelRect(tester);
    expect(mid.height, greaterThan(rest.height + 200));
    expect(mid.height, lessThan(915 - 100));
    expect(mid.top, closeTo(rest.top - 300, 1));
    expect(mid.left, lessThan(rest.left));
    expect(mid.left, greaterThan(0));
    // Now Playing is built (fading in) without any route push.
    expect(find.byType(NowPlayingScreen), findsOneWidget);

    // Less than halfway: springs back to the mini-player.
    await gesture.up();
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsNothing);
    expect(panelRect(tester), rest);
  });

  testWidgets('releasing past halfway expands to full screen', (tester) async {
    final engine = FakePlaybackEngine();
    final c = await pumpApp(tester, engine: engine, size: const Size(412, 915));
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);
    final location = routerOf(c).routerDelegate.currentConfiguration.uri
        .toString();

    await tester.drag(find.byType(MiniPlayer), const Offset(0, -500));
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsOneWidget);
    expect(panelRect(tester), const Rect.fromLTWH(0, 0, 412, 915));
    expect(find.byTooltip('Close player'), findsOneWidget);
    // The navigation bar slid out of view; the location did not change.
    expect(
      tester.getRect(find.byType(NavigationBar)).top,
      greaterThanOrEqualTo(915),
    );
    expect(
      routerOf(c).routerDelegate.currentConfiguration.uri.toString(),
      location,
    );
  });

  testWidgets('a short drag springs back without opening', (tester) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine);
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);
    final rest = panelRect(tester);

    await tester.drag(find.byType(MiniPlayer), const Offset(0, -60));
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsNothing);
    expect(find.byType(MiniPlayer), findsOneWidget);
    expect(panelRect(tester), rest);
  });

  testWidgets('an upward fling opens even from a short drag', (tester) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine, size: const Size(412, 915));
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);

    await tester.fling(find.byType(MiniPlayer), const Offset(0, -120), 1500);
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsOneWidget);
    expect(panelRect(tester), const Rect.fromLTWH(0, 0, 412, 915));
  });

  testWidgets('dragging Now Playing down collapses it into the mini-player', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine, size: const Size(412, 915));
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);
    final rest = panelRect(tester);
    await tester.tap(find.text('Episode 1'));
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsOneWidget);

    // Halfway down the panel follows the finger.
    final gesture = await tester.startGesture(const Offset(200, 30));
    await gesture.moveBy(const Offset(0, 100));
    await gesture.moveBy(const Offset(0, 100));
    await tester.pump();
    final mid = panelRect(tester);
    expect(mid.top, greaterThan(150));
    expect(mid.height, greaterThan(rest.height));
    await gesture.moveBy(const Offset(0, 300));
    await gesture.up();
    await settle(tester);

    expect(find.byType(NowPlayingScreen), findsNothing);
    expect(panelRect(tester), rest);
    expect(
      tester.getRect(find.byType(NavigationBar)).bottom,
      closeTo(915, 0.5),
    );
  });

  testWidgets('system back collapses the expanded panel first', (tester) async {
    final engine = FakePlaybackEngine();
    final c = await pumpApp(tester, engine: engine, size: const Size(412, 915));
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    routerOf(c).go(Routes.library);
    await settle(tester);
    unawaited(routerOf(c).push(Routes.settings));
    await settle(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(
      routerOf(c).routerDelegate.currentConfiguration.uri.path,
      Routes.library,
    );

    c.read(playerPanelProvider.notifier).expand();
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsOneWidget);

    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsNothing);
    expect(find.byType(MiniPlayer), findsOneWidget);
    expect(
      routerOf(c).routerDelegate.currentConfiguration.uri.path,
      Routes.library,
    );
  });

  testWidgets('the close button collapses Now Playing', (tester) async {
    final engine = FakePlaybackEngine();
    final c = await pumpApp(tester, engine: engine);
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);
    c.read(playerPanelProvider.notifier).expand();
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsOneWidget);

    await tester.tap(find.byTooltip('Close player'));
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsNothing);
    expect(find.byType(MiniPlayer), findsOneWidget);
  });

  testWidgets('the /player deep link expands the panel in place', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    final c = await pumpApp(tester, engine: engine);
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    routerOf(c).go(Routes.library);
    await settle(tester);

    routerOf(c).go(Routes.player);
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsOneWidget);
    expect(
      routerOf(c).routerDelegate.currentConfiguration.uri.path,
      Routes.library,
    );
  });

  testWidgets('wide layouts dock and expand the panel in the content pane', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine, size: const Size(1000, 800));
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);
    final rail = tester.getRect(find.byType(NavigationRail));
    expect(panelRect(tester).left, closeTo(rail.right + 8, 0.5));

    await tester.tap(find.text('Episode 1'));
    await settle(tester);
    expect(panelRect(tester), Rect.fromLTRB(rail.right, 0, 1000, 800));
    expect(find.byType(NavigationRail), findsOneWidget);

    // Picking a destination collapses the panel.
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Library'),
      ),
    );
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsNothing);
  });

  testWidgets('BUG-005: canceling a past-threshold drag never opens player', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine, size: const Size(412, 915));
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(MiniPlayer)),
    );
    await gesture.moveBy(const Offset(0, -500));
    await tester.pump();
    await gesture.cancel();
    await settle(tester);

    expect(find.byType(NowPlayingScreen), findsNothing);
    expect(find.byType(MiniPlayer), findsOneWidget);
  });

  testWidgets(
    'MINOR-001: canceling a second finger does not abort an active first-finger drag',
    (tester) async {
      final engine = FakePlaybackEngine();
      await pumpApp(tester, engine: engine, size: const Size(412, 915));
      await engine.playEpisode(testEpisode('f', 1), autoplay: false);
      await settle(tester);

      final center = tester.getCenter(find.byType(MiniPlayer));
      final first = await tester.startGesture(center, pointer: 1);
      await first.moveBy(const Offset(0, -500));
      await tester.pump();

      final second = await tester.startGesture(
        center + const Offset(20, 0),
        pointer: 2,
      );
      await second.cancel();
      await tester.pump();

      await first.up();
      await settle(tester);
      expect(find.byType(NowPlayingScreen), findsOneWidget);
    },
  );

  testWidgets(
    'BUG-006: a downward flick after pulling up collapses right away',
    (tester) async {
      final engine = FakePlaybackEngine();
      await pumpApp(tester, engine: engine, size: const Size(412, 915));
      await engine.playEpisode(testEpisode('f', 1), autoplay: false);
      await settle(tester);
      final rest = panelRect(tester);

      final fling = await tester.startGesture(
        tester.getCenter(find.byType(MiniPlayer)),
      );
      await fling.moveBy(
        const Offset(0, -500),
        timeStamp: const Duration(milliseconds: 10),
      );
      await tester.pump();
      await fling.moveBy(
        const Offset(0, 30),
        timeStamp: const Duration(milliseconds: 26),
      );
      await tester.pump();
      final releaseTop = panelRect(tester).top;
      await fling.up(timeStamp: const Duration(milliseconds: 42));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(panelRect(tester).top, greaterThan(releaseTop));
      await settle(tester);
      expect(find.byType(NowPlayingScreen), findsNothing);
      expect(panelRect(tester), rest);
    },
  );

  testWidgets(
    'BUG-019: progress bar falls back to episode duration and snapshot position',
    (tester) async {
      final engine = FakePlaybackEngine();
      await pumpApp(tester, engine: engine);
      await engine.playEpisode(
        testEpisode('f', 1), // duration: 30m
        startAt: const Duration(minutes: 15),
        autoplay: false,
      );
      await settle(tester);

      final bar = tester.widget<LinearProgressIndicator>(
        find.descendant(
          of: find.byType(MiniPlayer),
          matching: find.byType(LinearProgressIndicator),
        ),
      );
      expect(bar.value, closeTo(0.5, 0.01));
    },
  );

  testWidgets(
    'BUG-022: semantics labels card with custom Play/Pause action and no progressBar role',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        final engine = FakePlaybackEngine();
        await pumpApp(tester, engine: engine);
        await engine.playEpisode(
          testEpisode('f', 1),
          podcast: const Podcast(feedUrl: 'f', title: 'My Show'),
          autoplay: false,
        );
        await settle(tester);

        final node = tester.getSemantics(find.byType(MiniPlayer));
        final data = node.getSemanticsData();
        expect(data.label, contains('Now playing: Episode 1'));
        expect(data.hint, 'Double tap to open player');
        expect(data.customSemanticsActionIds, isNotEmpty);
        expect(data.role, isNot(equals(SemanticsRole.progressBar)));
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'A11Y-005 & BUG-028: hides skip below 360dp and updates skip icon',
    (tester) async {
      final engine = FakePlaybackEngine();
      final store = InMemoryKeyValueStore(onboardingDone: true)
        ..values['skip_forward_seconds'] = 45;
      await pumpApp(
        tester,
        engine: engine,
        store: store,
        size: const Size(320, 640),
      );
      await engine.playEpisode(testEpisode('f', 1), autoplay: false);
      await settle(tester);
      expect(find.byTooltip('Skip forward 45 seconds'), findsNothing);

      tester.view.physicalSize = const Size(412, 915);
      await settle(tester);
      expect(find.byTooltip('Skip forward 45 seconds'), findsOneWidget);
      expect(find.byIcon(Icons.forward_30_rounded), findsNothing);
      expect(find.text('45'), findsOneWidget);
    },
  );

  testWidgets('A11Y-008: reduced motion opens with a short tween', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine, size: const Size(412, 915));
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);

    await tester.tap(find.text('Episode 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pump();
    expect(panelRect(tester), const Rect.fromLTWH(0, 0, 412, 915));
    expect(find.byTooltip('Close player'), findsOneWidget);
    expect(find.byType(Hero), findsNothing);
  });

  testWidgets('semantics report the collapsed state and hide covered UI', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      final engine = FakePlaybackEngine();
      await pumpApp(tester, engine: engine);
      await engine.playEpisode(testEpisode('f', 1), autoplay: false);
      await settle(tester);
      final data = tester
          .getSemantics(find.byType(MiniPlayer))
          .getSemanticsData();
      expect(data.flagsCollection.isExpanded, Tristate.isFalse);

      await tester.tap(find.text('Episode 1'));
      await settle(tester);
      expect(find.bySemanticsLabel('Library'), findsNothing);
      expect(find.bySemanticsLabel('Playback position'), findsOneWidget);
    } finally {
      handle.dispose();
    }
  });
}

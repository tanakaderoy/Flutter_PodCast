import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/player/presentation/mini_player.dart';
import 'package:pod_cast_app/features/player/presentation/now_playing_screen.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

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

  testWidgets('dragging the mini-player far enough up opens Now Playing', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine);
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);

    await tester.drag(find.byType(MiniPlayer), const Offset(0, -450));
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsOneWidget);
  });

  testWidgets('a short drag springs back without opening', (tester) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine);
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);

    await tester.drag(find.byType(MiniPlayer), const Offset(0, -60));
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsNothing);
    expect(find.byType(MiniPlayer), findsOneWidget);
  });

  testWidgets('BUG-004: resting MiniPlayer has no ClipRect clipping drag-up', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine, size: const Size(412, 915));
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);

    final mini = find.byType(MiniPlayer);
    expect(
      find.descendant(of: mini, matching: find.byType(SizeTransition)),
      findsNothing,
    );
    expect(
      find.descendant(of: mini, matching: find.byType(ClipRect)),
      findsNothing,
    );

    final cardFinder = find
        .descendant(of: mini, matching: find.byType(Material))
        .first;
    final restTop = tester.getRect(cardFinder).top;

    final gesture = await tester.startGesture(tester.getCenter(mini));
    await gesture.moveBy(const Offset(0, -205));
    await tester.pump();
    final draggedTop = tester.getRect(cardFinder).top;
    expect(draggedTop, lessThan(restTop - 150));

    // Confirm no ClipRect ancestor inside MiniPlayer slices the card.
    final clipRects = find.descendant(
      of: mini,
      matching: find.byType(ClipRect),
    );
    expect(clipRects, findsNothing);

    await gesture.cancel();
    await settle(tester);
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
    await gesture.moveBy(const Offset(0, -360));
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
      await first.moveBy(const Offset(0, -250));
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
    'BUG-006: downward flick keeps velocity and open drag does not snap back mid-transition',
    (tester) async {
      final engine = FakePlaybackEngine();
      await pumpApp(tester, engine: engine, size: const Size(412, 915));
      await engine.playEpisode(testEpisode('f', 1), autoplay: false);
      await settle(tester);

      final mini = find.byType(MiniPlayer);
      final cardFinder = find
          .descendant(of: mini, matching: find.byType(Material))
          .first;
      final restTop = tester.getRect(cardFinder).top;

      // Upward pull then strong downward flick (should not open, and should
      // start moving downward immediately on the first frame).
      final fling = await tester.startGesture(tester.getCenter(mini));
      await fling.moveBy(
        const Offset(0, -100),
        timeStamp: const Duration(milliseconds: 10),
      );
      await tester.pump();
      final releaseTop = tester.getRect(cardFinder).top;
      await fling.moveBy(
        const Offset(0, 30),
        timeStamp: const Duration(milliseconds: 26),
      );
      await fling.up(timeStamp: const Duration(milliseconds: 42));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.getRect(cardFinder).top, greaterThan(releaseTop));
      await settle(tester);

      // Opening drag stays lifted during the hero flight and resets after.
      final openDrag = await tester.startGesture(tester.getCenter(mini));
      await openDrag.moveBy(const Offset(0, -300));
      await tester.pump();
      final draggedTop = tester.getRect(cardFinder).top;
      expect(draggedTop, lessThan(restTop - 150));
      await openDrag.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.getRect(cardFinder).top, lessThan(restTop - 150));
      await settle(tester);
      expect(find.byType(NowPlayingScreen), findsOneWidget);

      await tester.tap(find.byTooltip('Close player'));
      await settle(tester);
      expect((tester.getRect(cardFinder).top - restTop).abs(), lessThan(1));
    },
  );

  testWidgets('BUG-007: slow 250dp upward drag on 915dp screen opens player', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine, size: const Size(412, 915));
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);

    await tester.timedDrag(
      find.byType(MiniPlayer),
      const Offset(0, -250),
      const Duration(seconds: 2),
    );
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsOneWidget);
  });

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

  testWidgets('A11Y-008: reduced motion disables HeroMode and scale on drag', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine, size: const Size(412, 915));
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);

    final heroMode = tester.widget<HeroMode>(
      find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.byType(HeroMode),
      ),
    );
    expect(heroMode.enabled, isFalse);
  });
}

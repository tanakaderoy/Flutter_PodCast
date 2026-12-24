import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/core/utils/streams.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/presentation/now_playing_screen.dart';
import 'package:pod_cast_app/features/player/presentation/play_pause_button.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/timestamp_text.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

class _PositionedEngine extends FakePlaybackEngine {
  final _pos = StreamController<Duration>.broadcast();
  Duration _currentPos = Duration.zero;

  void emitPosition(Duration d) {
    _currentPos = d;
    _pos.add(d);
    emit(currentSnapshot.copyWith(position: d));
  }

  @override
  Stream<Duration> get position => currentThen(() => _currentPos, _pos.stream);

  Future<void> dispose() => _pos.close();
}

void main() {
  testWidgets(
    'BUG-003: renders cleanly at split-screen heights 412x240 and 412x320',
    (tester) async {
      final engine = FakePlaybackEngine();
      await pumpApp(
        tester,
        engine: engine,
        initialLocation: Routes.player,
        size: const Size(412, 240),
      );
      await engine.playEpisode(testEpisode('f', 1), autoplay: false);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(NowPlayingScreen), findsOneWidget);

      tester.view.physicalSize = const Size(412, 320);
      await settle(tester);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'REG-002: _Scrubber clock Row does not overflow at 412x240 @ 2.0x text scale',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final engine = _PositionedEngine();
      addTearDown(engine.dispose);
      await pumpApp(
        tester,
        engine: engine,
        initialLocation: Routes.player,
        size: const Size(412, 240),
      );
      await engine.playEpisode(
        testEpisode('f', 1).copyWith(duration: const Duration(hours: 2)),
        autoplay: false,
      );
      engine.emitPosition(const Duration(hours: 1, minutes: 2, seconds: 3));
      await settle(tester);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('BUG-028: landscape 915x412 keeps controls visible on-screen', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    final store = InMemoryKeyValueStore(onboardingDone: true)
      ..values['skip_back_seconds'] = 15
      ..values['skip_forward_seconds'] = 45;
    await pumpApp(
      tester,
      engine: engine,
      store: store,
      initialLocation: Routes.player,
      size: const Size(915, 412),
    );
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);

    expect(tester.takeException(), isNull);
    final playRect = tester.getRect(find.byType(PlayPauseButton));
    expect(playRect.bottom, lessThanOrEqualTo(412));
    expect(playRect.top, greaterThanOrEqualTo(0));
    expect(find.byIcon(Icons.replay_10_rounded), findsNothing);
    expect(find.byIcon(Icons.forward_30_rounded), findsNothing);
    expect(find.text('15'), findsOneWidget);
    expect(find.text('45'), findsOneWidget);
  });

  testWidgets(
    'BUG-008: drag down dismisses on Android 412x915 while slider drag and cancel do not',
    (tester) async {
      final engine = FakePlaybackEngine();
      final c = await pumpApp(
        tester,
        engine: engine,
        size: const Size(412, 915),
      );
      await engine.playEpisode(testEpisode('f', 1), autoplay: false);
      await settle(tester);
      c.read(playerPanelProvider.notifier).expand();
      await settle(tester);
      expect(find.byType(NowPlayingScreen), findsOneWidget);

      // Horizontal/diagonal drag on Slider must not dismiss.
      await tester.drag(find.byType(Slider), const Offset(80, 140));
      await settle(tester);
      expect(find.byType(NowPlayingScreen), findsOneWidget);

      // Canceled downward drag must not dismiss.
      final cancelDrag = await tester.startGesture(const Offset(200, 200));
      await cancelDrag.moveBy(const Offset(0, 200));
      await tester.pump();
      await cancelDrag.cancel();
      await settle(tester);
      expect(find.byType(NowPlayingScreen), findsOneWidget);

      // A downward drag past halfway collapses the panel.
      await tester.dragFrom(const Offset(200, 200), const Offset(0, 450));
      await settle(tester);
      expect(find.byType(NowPlayingScreen), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'BUG-020 & A11Y-004: clamps elapsed/remaining when position > duration and exposes 30s slider semantics',
    (tester) async {
      final handle = tester.ensureSemantics();
      final engine = _PositionedEngine();
      addTearDown(engine.dispose);
      try {
        await pumpApp(
          tester,
          engine: engine,
          initialLocation: Routes.player,
          size: const Size(412, 915),
        );
        await engine.playEpisode(testEpisode('f', 1), autoplay: false); // 30m
        engine.emitPosition(const Duration(minutes: 35));
        await settle(tester);

        expect(find.text('30:00'), findsOneWidget);
        expect(find.text('0:00'), findsOneWidget);
        expect(find.text('35:00'), findsNothing);
        expect(find.text('5:00'), findsNothing);

        // Now move to 10:00 and verify 30s semantics stepping.
        engine.emitPosition(const Duration(minutes: 10));
        await settle(tester);

        final sliderSemantics = tester.getSemantics(find.byType(Slider));
        final data = sliderSemantics.getSemanticsData();
        expect(data.flagsCollection.isSlider, isTrue);
        expect(data.label, 'Playback position');
        expect(data.value, '10 min of 30 min');
        expect(data.increasedValue, '10 min 30 sec');
        expect(data.decreasedValue, '9 min 30 sec');

        engine.calls.clear();
        sliderSemantics.owner!.performAction(
          sliderSemantics.id,
          SemanticsAction.increase,
        );
        await tester.pump();
        expect(engine.calls, contains('seek:0:10:30.000000'));
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'BUG-021: PlayPauseButton animates via ref.listen and shows buffering spinner while paused',
    (tester) async {
      final engine = FakePlaybackEngine();
      await pumpApp(tester, engine: engine, initialLocation: Routes.player);
      await engine.playEpisode(testEpisode('f', 1), autoplay: false);
      await settle(tester);

      // Buffering while paused shows spinner and Buffering tooltip.
      engine.emit(
        engine.currentSnapshot.copyWith(
          playing: false,
          processing: PlayerProcessing.buffering,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(PlayPauseButton),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('Buffering'), findsOneWidget);

      // Transition to playing and emit an unrelated tick at +100ms; the 200ms
      // icon morph should still complete at ~200ms instead of restarting.
      engine.emit(
        engine.currentSnapshot.copyWith(
          playing: true,
          processing: PlayerProcessing.ready,
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      engine.emit(
        engine.currentSnapshot.copyWith(
          playing: true,
          processing: PlayerProcessing.ready,
          buffered: const Duration(seconds: 10),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      final icon = tester.widget<AnimatedIcon>(
        find.descendant(
          of: find.byType(PlayPauseButton),
          matching: find.byType(AnimatedIcon),
        ),
      );
      expect(icon.progress.value, 1.0);
    },
  );

  testWidgets(
    'A11Y-008 & A11Y-010: empty subtitle skips artwork label, title is header, reduced motion opens without Hero',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final handle = tester.ensureSemantics();
      try {
        final engine = FakePlaybackEngine();
        await pumpApp(
          tester,
          engine: engine,
          initialLocation: Routes.player,
          size: const Size(412, 915),
        );
        await engine.playEpisode(testEpisode('f', 1), autoplay: false);
        await settle(tester);

        expect(find.byType(NowPlayingScreen), findsOneWidget);
        expect(find.byType(Hero), findsNothing);

        final art = tester.widget<ArtworkImage>(find.byType(ArtworkImage));
        expect(art.semanticLabel, isNull);

        final titleNode = tester.getSemantics(find.text('Episode 1'));
        expect(titleNode.flagsCollection.isHeader, isTrue);
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets('shows the episode notes under the controls', (tester) async {
    final engine = FakePlaybackEngine();
    await pumpApp(
      tester,
      engine: engine,
      initialLocation: Routes.player,
      size: const Size(412, 915),
    );
    await engine.playEpisode(
      testEpisode('f', 1).copyWith(
        contentHtml: '<p>Show <b>notes</b> here.</p><p>Second line.</p>',
      ),
      autoplay: false,
    );
    await settle(tester);

    expect(find.text('Episode notes'), findsOneWidget);
    final notes = find.byType(TimestampText);
    expect(notes, findsOneWidget);
    expect(
      tester.widget<TimestampText>(notes).text,
      allOf(contains('Show notes here.'), contains('Second line.')),
    );
    // Below the transport controls.
    expect(
      tester.getRect(notes).top,
      greaterThan(tester.getRect(find.byType(PlayPauseButton)).bottom),
    );
    final heading = tester.getSemantics(find.text('Episode notes'));
    expect(heading.flagsCollection.isHeader, isTrue);
  });

  testWidgets('hides the notes section when the episode has none', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine, initialLocation: Routes.player);
    await engine.playEpisode(
      testEpisode('f', 1).copyWith(description: '  '),
      autoplay: false,
    );
    await settle(tester);

    expect(find.byType(NowPlayingScreen), findsOneWidget);
    expect(find.text('Episode notes'), findsNothing);
    expect(find.byType(TimestampText), findsNothing);
  });
}

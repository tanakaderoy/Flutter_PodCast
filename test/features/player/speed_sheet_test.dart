import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/player/presentation/speed_button.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/haptics.dart';
import '../../helpers/pump_app.dart';

void main() {
  const feed = 'https://feeds.test/a.xml';
  late FakePlaybackEngine engine;
  late FakeShowSpeedStore shows;
  late InMemoryKeyValueStore store;

  setUp(() {
    engine = FakePlaybackEngine();
    shows = FakeShowSpeedStore();
    store = InMemoryKeyValueStore(
      onboardingDone: true,
      values: {'playback_speed': 1.2},
    );
  });

  Future<void> openPlayer(
    WidgetTester tester, {
    Size size = const Size(412, 892),
  }) async {
    await pumpApp(
      tester,
      engine: engine,
      showSpeeds: shows,
      store: store,
      initialLocation: Routes.player,
      size: size,
    );
    await engine.playEpisode(testEpisode(feed, 1), autoplay: false);
    await settle(tester);
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.ensureVisible(find.byType(SpeedButton));
    await settle(tester);
    await tester.tap(find.byType(SpeedButton));
    await settle(tester);
  }

  Finder onButton(String text) =>
      find.descendant(of: find.byType(SpeedButton), matching: find.text(text));

  Set<bool> scope(WidgetTester tester) => tester
      .widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>))
      .selected;

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await settle(tester);
    await tester.tap(finder);
    await settle(tester);
  }

  testWidgets('the button shows the speed; a preset changes the default', (
    tester,
  ) async {
    await openPlayer(tester);
    expect(onButton('1.2×'), findsOneWidget);

    await openSheet(tester);
    expect(scope(tester), {false});
    await tapVisible(tester, find.widgetWithText(ChoiceChip, '1.5×'));

    expect(store.getDouble('playback_speed'), 1.5);
    expect(shows.speeds, isEmpty);
    expect(engine.speeds.last, 1.5);
    await tapVisible(tester, find.text('Done'));
    expect(onButton('1.5×'), findsOneWidget);
  });

  testWidgets('This show keeps the speed to this show', (tester) async {
    await openPlayer(tester);
    await openSheet(tester);
    await tapVisible(tester, find.text('This show'));
    expect(shows.speeds, {feed: 1.2});
    await tapVisible(tester, find.widgetWithText(ChoiceChip, '2.0×'));

    expect(shows.speeds, {feed: 2.0});
    expect(store.getDouble('playback_speed'), 1.2);
    expect(engine.speeds.last, 2);

    await tapVisible(tester, find.text('All shows'));
    expect(shows.speeds, isEmpty);
    expect(engine.speeds.last, 1.2);
  });

  testWidgets('a show with its own speed ignores a new default', (
    tester,
  ) async {
    shows.speeds[feed] = 2;
    await openPlayer(tester);
    await openSheet(tester);
    expect(scope(tester), {true});
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '2.0×'))
          .selected,
      isTrue,
    );
  });

  testWidgets('the slider moves in steps of 0.1 from 0.5 to 3.0', (
    tester,
  ) async {
    await openPlayer(tester);
    await openSheet(tester);
    final slider = tester.widget<Slider>(find.byType(Slider).last);
    expect((slider.min, slider.max, slider.divisions), (0.5, 3.0, 25));
    slider.onChanged!(1.7000000000000002);
    await settle(tester);
    expect(store.getDouble('playback_speed'), 1.7);
  });

  testWidgets('skip silence and volume boost turn on and persist', (
    tester,
  ) async {
    await openPlayer(tester);
    expect(engine.skipSilence, isFalse);
    await openSheet(tester);
    await tapVisible(tester, find.text('Skip silence'));
    await tapVisible(tester, find.text('Volume boost'));

    expect((engine.skipSilence, engine.volumeBoost), (true, true));
    final prefs = AppPreferences(store);
    expect((prefs.skipSilence, prefs.volumeBoost), (true, true));
  });

  testWidgets('they are hidden where the player does not support them', (
    tester,
  ) async {
    engine.supportsAudioEffects = false;
    await openPlayer(tester);
    await openSheet(tester);
    expect(find.byType(ChoiceChip), findsWidgets);
    expect(find.text('Skip silence'), findsNothing);
    expect(find.text('Volume boost'), findsNothing);
  });

  testWidgets('the sheet fits a small window with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openPlayer(tester, size: const Size(320, 480));
    await openSheet(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Playback speed'), findsOneWidget);
  });

  for (final fromSettings in [false, true]) {
    testWidgets('picking a speed moves nothing in the sheet '
        '(${fromSettings ? 'Settings' : 'Now Playing'})', (tester) async {
      store.values['playback_speed'] = 1.0;
      if (fromSettings) {
        await pumpApp(
          tester,
          store: store,
          initialLocation: '/settings',
          size: const Size(412, 1800),
        );
        await settle(tester);
        await tester.tap(find.text('Default speed'));
        await settle(tester);
      } else {
        await openPlayer(tester);
        await openSheet(tester);
      }
      List<Rect> layout() => [
        for (final preset in kPlaybackSpeedPresets)
          tester.getRect(
            find.widgetWithText(ChoiceChip, '${preset.toStringAsFixed(1)}×'),
          ),
        tester.getRect(find.byType(Slider).last),
        if (!fromSettings) tester.getRect(find.byType(SegmentedButton<bool>)),
        tester.getRect(find.text('Done')),
      ];

      final before = layout();
      for (final preset in kPlaybackSpeedPresets) {
        await tester.tap(
          find.widgetWithText(ChoiceChip, '${preset.toStringAsFixed(1)}×'),
        );
        await settle(tester);
        expect(layout(), before, reason: '$preset');
      }
      if (!fromSettings) {
        final label = tester.getRect(find.text('All shows'));
        await tester.tap(find.text('This show'));
        await settle(tester);
        expect(layout(), before);
        expect(tester.getRect(find.text('All shows')), label);
      }
    });
  }

  testWidgets('each control vibrates once', (tester) async {
    await openPlayer(tester);
    await openSheet(tester);
    final log = recordHaptics(tester);
    for (final control in [
      find.widgetWithText(ChoiceChip, '1.5×'),
      find.text('This show'),
      find.text('Reset'),
      find.text('Skip silence'),
      find.text('Volume boost'),
    ]) {
      log.clear();
      await tapVisible(tester, control);
      expect(log, [clickHaptic], reason: '$control');
    }
  });

  testWidgets('the show settings give a show its own speed', (tester) async {
    const podcast = Podcast(feedUrl: feed, title: 'Show');
    await pumpApp(
      tester,
      engine: engine,
      showSpeeds: shows,
      store: store,
      podcasts: FakePodcastRepository()..put(podcast, [testEpisode(feed, 1)]),
      initialLocation: Routes.podcast(feed),
    );
    await settle(tester);
    await tester.tap(find.byTooltip('Show settings'));
    await settle(tester);
    expect(find.text('Use default (1.2×)'), findsOneWidget);
    await tapVisible(tester, find.text('Playback speed'));
    await tapVisible(tester, find.text('This show'));
    await tapVisible(tester, find.widgetWithText(ChoiceChip, '1.8×'));

    expect(shows.speeds, {feed: 1.8});
    // Nothing from this show is loaded.
    expect(engine.speeds.last, 1.2);
  });
}

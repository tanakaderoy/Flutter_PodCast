import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/features/player/domain/sleep_timer.dart';
import 'package:pod_cast_app/features/player/presentation/sleep_timer_button.dart';
import 'package:pod_cast_app/features/player/presentation/speed_button.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_button.dart';

import '../../helpers/fakes.dart';
import '../../helpers/haptics.dart';
import '../../helpers/pump_app.dart';

void main() {
  const feed = 'https://feeds.test/a.xml';
  const running = SleepTimer(
    remaining: Duration(minutes: 14, seconds: 59),
    total: Duration(minutes: 15),
  );
  late FakePlaybackEngine engine;

  setUp(() => engine = FakePlaybackEngine());

  Future<void> openPlayer(
    WidgetTester tester, {
    String location = Routes.player,
    Size size = const Size(412, 892),
  }) async {
    await pumpApp(
      tester,
      engine: engine,
      initialLocation: location,
      size: size,
    );
    await engine.playEpisode(testEpisode(feed, 1));
    await settle(tester);
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.ensureVisible(find.byType(SleepTimerButton));
    await settle(tester);
    await tester.tap(find.byType(SleepTimerButton));
    await settle(tester);
  }

  Finder onButton(String text) => find.descendant(
    of: find.byType(SleepTimerButton),
    matching: find.text(text),
  );
  Finder chip(String text) => find.widgetWithText(ChoiceChip, text);

  Future<void> tapOn(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await settle(tester);
    await tester.tap(finder);
    await settle(tester);
  }

  testWidgets('a preset starts a timer that shows on Now Playing', (
    tester,
  ) async {
    await openPlayer(tester);
    expect(onButton('Sleep'), findsOneWidget);
    await openSheet(tester);
    expect(find.text('Off'), findsOneWidget);
    await tapOn(tester, chip('15 min'));
    expect(engine.currentSleepTimer?.total, const Duration(minutes: 15));

    engine.emitSleepTimer(running);
    await settle(tester);
    expect(onButton('14:59'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(chip('15 min')).selected, isTrue);

    await tapOn(tester, find.text('Extend 5 min'));
    expect(onButton('19:59'), findsOneWidget);
    await tapOn(tester, find.text('Turn off'));
    expect(engine.currentSleepTimer, isNull);
    await tapOn(tester, find.text('Done'));
    expect(onButton('Sleep'), findsOneWidget);
  });

  testWidgets('end of episode cannot be extended', (tester) async {
    await openPlayer(tester);
    await openSheet(tester);
    await tapOn(tester, chip('End of episode'));
    expect(engine.currentSleepTimer, const SleepTimer.endOfEpisode());
    expect(onButton('End'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Extend 5 min'),
          )
          .enabled,
      isFalse,
    );
  });

  testWidgets('the custom slider sets the timer when released', (tester) async {
    await openPlayer(tester);
    await openSheet(tester);
    Slider slider() => tester.widget<Slider>(find.byType(Slider).last);
    expect((slider().min, slider().max, slider().divisions), (5, 120, 23));
    slider().onChanged!(90);
    await settle(tester);
    expect(find.text('1 hr 30 min'), findsOneWidget);
    expect(engine.currentSleepTimer, isNull);
    slider().onChangeEnd!(90);
    await settle(tester);
    expect(engine.currentSleepTimer?.total, const Duration(minutes: 90));
  });

  testWidgets('nothing moves when a timer starts, counts down or ends', (
    tester,
  ) async {
    await openPlayer(tester);
    List<Rect> row() => [
      for (final type in [SpeedButton, SleepTimerButton, UpNextButton])
        tester.getRect(find.byType(type)),
    ];
    // Scrolls the row into view.
    await openSheet(tester);
    final rowBefore = row();
    const chips = ['5 min', '15 min', '30 min', '45 min', '60 min'];
    List<Rect> sheet() => [
      for (final c in [...chips, 'End of episode']) tester.getRect(chip(c)),
      tester.getRect(find.text('Turn off')),
      tester.getRect(find.text('Extend 5 min')),
      tester.getRect(find.byType(Slider).last),
      tester.getRect(find.text('Done')),
    ];
    final before = sheet();
    for (final c in [...chips, 'End of episode']) {
      await tester.tap(chip(c));
      await settle(tester);
      expect(sheet(), before, reason: c);
      expect(row(), rowBefore, reason: c);
    }
    engine.emitSleepTimer(running);
    await settle(tester);
    expect(sheet(), before);
    expect(row(), rowBefore);
    await tester.tap(find.text('Turn off'));
    await settle(tester);
    expect(sheet(), before);
  });

  testWidgets('each control vibrates once', (tester) async {
    await openPlayer(tester);
    await openSheet(tester);
    final log = recordHaptics(tester);
    for (final control in [
      chip('15 min'),
      // Starts over.
      chip('15 min'),
      find.text('Extend 5 min'),
      chip('End of episode'),
      find.text('Turn off'),
    ]) {
      log.clear();
      await tapOn(tester, control);
      expect(log, [clickHaptic], reason: '$control');
    }
    // The end is silent: the listener may be asleep.
    engine.emitSleepTimer(running);
    await settle(tester);
    log.clear();
    engine.emitSleepTimer(null);
    await settle(tester);
    expect(log, isEmpty);
  });

  testWidgets('the sheet fits a small window with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openPlayer(tester, size: const Size(320, 480));
    await openSheet(tester);
    engine.emitSleepTimer(const SleepTimer.endOfEpisode());
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Sleep timer'), findsOneWidget);
  });

  testWidgets('the mini-player shows a moon while a timer runs', (
    tester,
  ) async {
    await openPlayer(tester, location: Routes.home);
    final moon = find.descendant(
      of: find.byType(SleepTimerBadge),
      matching: find.byIcon(Icons.bedtime_rounded),
    );
    expect(moon, findsNothing);
    engine.emitSleepTimer(running);
    await settle(tester);
    expect(moon, findsOneWidget);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/features/player/domain/sleep_timer.dart';

void main() {
  late SleepCountdown countdown;
  late List<double> volumes;
  late int elapsed;

  void run(String name, Future<void> Function(WidgetTester tester) body) {
    // For its fake clock and timers.
    testWidgets(name, (tester) async {
      volumes = [];
      elapsed = 0;
      countdown = SleepCountdown(
        clock: tester.binding.clock.now,
        onVolume: volumes.add,
        onElapsed: () => elapsed++,
      );
      await body(tester);
      await countdown.dispose();
    });
  }

  run('counts down in whole seconds and elapses once', (tester) async {
    final seen = <SleepTimer?>[];
    countdown.changes.listen(seen.add);
    countdown.start(const Duration(seconds: 15));
    await tester.pump(const Duration(seconds: 15));
    await tester.pump(const Duration(minutes: 1));

    expect(seen, [
      for (var s = 15; s > 0; s--)
        SleepTimer(
          remaining: Duration(seconds: s),
          total: const Duration(seconds: 15),
        ),
      null,
    ]);
    expect(elapsed, 1);
  });

  run('the fade starts 10 seconds before the end', (tester) async {
    countdown.start(const Duration(minutes: 5));
    await tester.pump(const Duration(minutes: 4, seconds: 49, milliseconds: 9));
    expect(volumes.toSet(), {1.0});
    expect(countdown.stopsWithEpisode, isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(volumes.last, inExclusiveRange(0, 1));
    expect(countdown.stopsWithEpisode, isTrue);
  });

  run('extending adds to the time left', (tester) async {
    countdown.start(const Duration(minutes: 5));
    await tester.pump(const Duration(minutes: 4));
    countdown.extend(const Duration(minutes: 5));
    expect(countdown.current?.remaining, const Duration(minutes: 6));
    await tester.pump(const Duration(minutes: 5, seconds: 59));
    expect(elapsed, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(elapsed, 1);
  });

  run('a new timer replaces the running one', (tester) async {
    countdown
      ..start(const Duration(minutes: 5))
      ..start(const Duration(minutes: 15));
    await tester.pump(const Duration(minutes: 14));
    expect(elapsed, 0);
    countdown.startEndOfEpisode();
    await tester.pump(const Duration(hours: 1));
    expect(elapsed, 0);
    expect(countdown.stopsWithEpisode, isTrue);
  });

  run('cancelling stops it', (tester) async {
    countdown.start(const Duration(minutes: 5));
    await tester.pump(const Duration(minutes: 4, seconds: 55));
    countdown.cancel();
    expect(volumes.last, 1);
    expect(countdown.current, isNull);
    await tester.pump(const Duration(minutes: 5));
    expect(elapsed, 0);
  });

  run('only a timed timer can be extended', (tester) async {
    countdown.extend(const Duration(minutes: 5));
    expect(countdown.current, isNull);
    countdown
      ..startEndOfEpisode()
      ..extend(const Duration(minutes: 5));
    expect(countdown.current, const SleepTimer.endOfEpisode());
  });
}

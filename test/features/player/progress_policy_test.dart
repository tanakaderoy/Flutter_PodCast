import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/features/player/domain/progress_policy.dart';

Duration s(int seconds) => Duration(seconds: seconds);

void main() {
  group('isPlayed', () {
    final cases = <(Duration, Duration?, bool, bool)>[
      (s(0), s(600), false, false),
      (s(569), s(600), false, false),
      (s(570), s(600), false, true),
      (s(600), s(600), false, true),
      (s(10), s(600), true, true),
      (s(100), null, false, false),
      (s(20), s(25), false, false), // shorter than the tail
    ];
    for (final (pos, dur, completed, expected) in cases) {
      test('$pos / $dur completed=$completed -> $expected', () {
        expect(
          ProgressPolicy.isPlayed(
            position: pos,
            duration: dur,
            completed: completed,
          ),
          expected,
        );
      });
    }
  });

  group('resumeAt', () {
    final cases = <(Duration?, bool, Duration?)>[
      (null, false, null),
      (s(3), false, null),
      (s(5), false, s(5)),
      (s(120), false, s(120)),
      (s(120), true, null),
    ];
    for (final (saved, played, expected) in cases) {
      test('$saved played=$played -> $expected', () {
        expect(ProgressPolicy.resumeAt(saved: saved, played: played), expected);
      });
    }
  });

  test('shouldSave every 5 s', () {
    final t = DateTime.utc(2026);
    expect(ProgressPolicy.shouldSave(null, t), isTrue);
    expect(ProgressPolicy.shouldSave(t, t.add(s(4))), isFalse);
    expect(ProgressPolicy.shouldSave(t, t.add(s(5))), isTrue);
  });
}

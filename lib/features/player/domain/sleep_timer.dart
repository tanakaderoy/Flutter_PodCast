import 'dart:async';

import 'package:flutter/animation.dart' show Curves;
import 'package:flutter/foundation.dart' show immutable;

/// A running sleep timer, as shown in the UI.
@immutable
final class SleepTimer {
  /// Stops playback after [remaining] of [total].
  const SleepTimer({
    required Duration this.remaining,
    required Duration this.total,
  });

  /// Stops playback at the end of the current episode.
  const SleepTimer.endOfEpisode() : remaining = null, total = null;

  /// In whole seconds, rounded up. Null at the end of the episode.
  final Duration? remaining;

  /// What the timer was set, or last extended, to.
  final Duration? total;

  bool get isEndOfEpisode => remaining == null;

  @override
  bool operator ==(Object other) =>
      other is SleepTimer &&
      other.remaining == remaining &&
      other.total == total;

  @override
  int get hashCode => Object.hash(remaining, total);
}

/// Runs the sleep timer inside the audio handler, so that it works while the
/// app is in the background: counts down, fades the volume out, then calls
/// [_onElapsed]. Time passes while playback is paused too.
final class SleepCountdown {
  SleepCountdown({
    required this._clock,
    required this._onVolume,
    required this._onElapsed,
  });

  /// The volume fades out over this long at the end.
  static const fade = Duration(seconds: 10);
  static const _fadeStep = Duration(milliseconds: 100);
  static const _second = Duration(seconds: 1);

  final DateTime Function() _clock;
  final void Function(double volume) _onVolume;
  final void Function() _onElapsed;

  final _changes = StreamController<SleepTimer?>.broadcast();
  SleepTimer? _current;
  DateTime? _endsAt;
  Duration _total = Duration.zero;
  Timer? _tick;

  SleepTimer? get current => _current;
  Stream<SleepTimer?> get changes => _changes.stream;

  Duration? get _left => _endsAt?.difference(_clock());

  /// The volume playback should have now, from 0 to 1.
  double get volume {
    final left = _left;
    if (left == null || left >= fade) return 1;
    if (left <= Duration.zero) return 0;
    return 1 -
        Curves.easeIn.transform(1 - left.inMicroseconds / fade.inMicroseconds);
  }

  /// Whether nothing may follow the current episode if it ends now. That
  /// includes the fade: the next episode would only play for a moment.
  bool get stopsWithEpisode {
    if (_current?.isEndOfEpisode ?? false) return true;
    final left = _left;
    return left != null && left <= fade;
  }

  void start(Duration duration) {
    _endsAt = _clock().add(duration);
    _total = duration;
    check();
  }

  void startEndOfEpisode() {
    _endsAt = null;
    _tick?.cancel();
    _publish(const SleepTimer.endOfEpisode());
    _onVolume(1);
  }

  /// Does nothing unless a timed timer is running.
  void extend(Duration by) {
    final left = _left;
    if (left != null) start((left.isNegative ? Duration.zero : left) + by);
  }

  void cancel() {
    _clear();
    _onVolume(1);
  }

  /// Brings the timer up to date with the clock. Runs by itself, but late if
  /// the system froze the app while it was paused.
  void check() {
    _tick?.cancel();
    final left = _left;
    if (left == null) return;
    if (left <= Duration.zero) {
      _clear();
      _onElapsed();
      return;
    }
    _onVolume(volume);
    final partial = left.inMicroseconds % _second.inMicroseconds;
    final seconds = left.inSeconds + (partial == 0 ? 0 : 1);
    _publish(
      SleepTimer(
        remaining: Duration(seconds: seconds),
        total: _total,
      ),
    );
    final next = left <= fade
        ? (left < _fadeStep ? left : _fadeStep)
        : partial == 0
        ? _second
        : Duration(microseconds: partial);
    _tick = Timer(next, check);
  }

  void _clear() {
    _tick?.cancel();
    _endsAt = null;
    _publish(null);
  }

  void _publish(SleepTimer? timer) {
    if (timer == _current) return;
    _current = timer;
    _changes.add(timer);
  }

  Future<void> dispose() {
    _tick?.cancel();
    _endsAt = null;
    return _changes.close();
  }
}

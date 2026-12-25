/// Pure rules for progress persistence (ARCHITECTURE 8.3).
abstract final class ProgressPolicy {
  /// Save cadence while playing.
  static const saveInterval = Duration(seconds: 5);

  /// Positions this close to the end count as played.
  static const playedTail = Duration(seconds: 30);

  /// Saved positions shorter than this start from the beginning.
  static const minResume = Duration(seconds: 5);

  /// How far before the saved position resuming starts, for context.
  static const resumeRewind = Duration(seconds: 2);

  /// Whether an episode at [position] of [duration] is finished.
  static bool isPlayed({
    required Duration position,
    required Duration? duration,
    bool completed = false,
  }) {
    if (completed) return true;
    if (duration == null || duration <= playedTail) return false;
    return position >= duration - playedTail;
  }

  /// Where to start an episode given its saved state.
  static Duration? resumeAt({required Duration? saved, required bool played}) {
    if (played || saved == null || saved < minResume) return null;
    return saved - resumeRewind;
  }

  /// Whether a tick at [now] should persist, given the last save time.
  static bool shouldSave(DateTime? lastSave, DateTime now) =>
      lastSave == null || now.difference(lastSave) >= saveInterval;
}

import 'dart:math' as math;

import 'package:pod_cast_app/features/sync/domain/sync_records.dart';

/// How a local record and its cloud version are reconciled.
enum MergeOutcome {
  /// The cloud version replaces the local one.
  takeRemote,

  /// The local version is newer and is uploaded.
  keepLocal,

  /// The local version is older but the only one worth keeping: it is stamped
  /// newer than the cloud version, then uploaded.
  keepLocalAsNewest,
}

/// Pure conflict rules.
abstract final class SyncMerge {
  /// Last write wins by `updatedAt`; on a tie the cloud wins, so that every
  /// device ends up with the same version.
  ///
  /// The first time a record meets its cloud version ([firstMeeting]), a blank
  /// one never replaces real progress: opening an episode for a moment before
  /// signing in must not reset it everywhere.
  static MergeOutcome resolve({
    required SyncRecord local,
    required SyncRecord remote,
    required bool firstMeeting,
  }) {
    if (firstMeeting && local.isBlank != remote.isBlank) {
      if (local.isBlank) return MergeOutcome.takeRemote;
      return local.updatedAt > remote.updatedAt
          ? MergeOutcome.keepLocal
          : MergeOutcome.keepLocalAsNewest;
    }
    return local.updatedAt > remote.updatedAt
        ? MergeOutcome.keepLocal
        : MergeOutcome.takeRemote;
  }

  /// A time for a change made now to a record last seen at [seen]. Always
  /// later than [seen], even if the device that wrote it has a fast clock.
  static int stamp({required int now, required int seen}) =>
      math.max(now, seen + 1);
}

/// When local changes are uploaded.
abstract final class PushPolicy {
  /// Lets a burst of changes go up together.
  static const settle = Duration(seconds: 2);

  /// Least time between position uploads while playing.
  static const progressInterval = Duration(seconds: 30);

  /// Wait before the attempt after [failures] failed ones in a row.
  static Duration retryDelay(int failures) =>
      Duration(seconds: math.min(60, 10 * (1 << math.min(failures - 1, 3))));

  /// How long to wait before uploading a change of [kind] noticed at [now].
  static Duration delay({
    required SyncKind kind,
    required bool playing,
    required DateTime? lastPush,
    required DateTime now,
  }) {
    if (kind != SyncKind.progress || !playing || lastPush == null) {
      return settle;
    }
    final left = progressInterval - now.difference(lastPush);
    // A clock set back must not hold uploads for longer than one interval.
    if (left > progressInterval) return progressInterval;
    return left > settle ? left : settle;
  }
}

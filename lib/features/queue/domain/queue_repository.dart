import 'package:flutter/foundation.dart' show immutable;
import 'package:pod_cast_app/features/player/domain/progress_policy.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// One episode in Up next, with what is needed to show and play it.
@immutable
final class QueuedEpisode {
  const QueuedEpisode(this.episode, {this.podcast, this.state});

  final Episode episode;
  final Podcast? podcast;
  final EpisodeState? state;

  /// Where playing it starts; null is the beginning.
  Duration? get startAt => ProgressPolicy.resumeAt(
    saved: state?.position,
    played: state?.played ?? false,
  );

  /// Listening time left, or null if the length is unknown.
  Duration? get remaining {
    // Measured before feed, as in [EpisodeWithState.duration].
    final total = state?.duration ?? episode.duration;
    if (total == null) return null;
    // Counted from the saved position: the resume rewind is not time left.
    final heard = startAt == null ? Duration.zero : state!.position;
    final left = total - heard;
    return left.isNegative ? Duration.zero : left;
  }

  @override
  bool operator ==(Object other) =>
      other is QueuedEpisode &&
      other.episode == episode &&
      other.podcast == podcast &&
      other.state == state;

  @override
  int get hashCode => Object.hash(episode, podcast, state);
}

/// Where a removed episode was, so it can be put back: [order] is the whole
/// queue as it was, since positions change while Undo is on offer.
typedef QueueSlot = ({String episodeId, List<String> order, int addedAt});

/// [queue] with the removed [slots] put back, each after the nearest episode
/// that was ahead of it, else before the nearest one that was behind it, else
/// first. Episodes queued since keep their order.
List<String> restoredOrder(List<String> queue, List<QueueSlot> slots) {
  final result = [...queue];
  final sorted = [...slots]
    ..sort(
      (a, b) =>
          a.order.indexOf(a.episodeId).compareTo(b.order.indexOf(b.episodeId)),
    );
  for (final slot in sorted) {
    if (result.contains(slot.episodeId)) continue;
    final was = slot.order.indexOf(slot.episodeId);
    var at = 0;
    final ahead = slot.order.take(was).toList().reversed;
    final before = ahead.where(result.contains).firstOrNull;
    if (before != null) {
      at = result.indexOf(before) + 1;
    } else {
      final behind = slot.order.skip(was + 1).where(result.contains);
      if (behind.firstOrNull case final next?) at = result.indexOf(next);
    }
    result.insert(at, slot.episodeId);
  }
  return result;
}

/// Up next (DESIGN_SYSTEM 11.7): the `queue_entries` table is the source of
/// truth; the player and the UI both watch it.
abstract interface class QueueRepository {
  /// The queue in play order; emits the current value on listen.
  Stream<List<QueuedEpisode>> watch();

  /// The queue in play order.
  Future<List<QueuedEpisode>> items();

  /// Puts the episode first, moving it if already queued.
  Future<void> playNext(String episodeId);

  /// Puts the episode last, moving it if already queued.
  Future<void> addLast(String episodeId);

  /// Returns where it was, or null if it was not queued.
  Future<QueueSlot?> remove(String episodeId);

  /// Puts [episodeIds] in this order. Queued episodes that are not listed
  /// keep their places.
  Future<void> reorder(List<String> episodeIds);

  /// Empties the queue and returns what was in it.
  Future<List<QueueSlot>> clear();

  /// Puts removed episodes back (undo).
  Future<void> restore(List<QueueSlot> slots);
}

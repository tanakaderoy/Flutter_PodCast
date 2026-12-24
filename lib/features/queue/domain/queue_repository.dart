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
    final total = episode.duration ?? state?.duration;
    if (total == null) return null;
    final left = total - (startAt ?? Duration.zero);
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

/// Where a removed episode was, so it can be put back.
typedef QueueSlot = ({String episodeId, double sortKey, int addedAt});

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

import 'package:flutter/foundation.dart' show immutable;
import 'package:podcast_core/podcast_core.dart';

/// App-side playback state of an episode (never overwritten by feed refresh).
@immutable
final class EpisodeState {
  const EpisodeState({
    required this.episodeId,
    required this.feedUrl,
    required this.position,
    required this.updatedAt,
    this.duration,
    this.played = false,
    this.lastPlayedAt,
  });

  final String episodeId;
  final String feedUrl;
  final Duration position;
  final Duration? duration;
  final bool played;
  final DateTime? lastPlayedAt;
  final DateTime updatedAt;

  @override
  bool operator ==(Object other) =>
      other is EpisodeState &&
      other.episodeId == episodeId &&
      other.feedUrl == feedUrl &&
      other.position == position &&
      other.duration == duration &&
      other.played == played &&
      other.lastPlayedAt == lastPlayedAt &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(
    episodeId,
    feedUrl,
    position,
    duration,
    played,
    lastPlayedAt,
    updatedAt,
  );
}

/// An episode joined with its optional [EpisodeState].
@immutable
final class EpisodeWithState {
  const EpisodeWithState(this.episode, [this.state]);

  final Episode episode;
  final EpisodeState? state;

  /// The length measured while playing, which the player shows. The feed's
  /// can be wrong, so it only stands in until then.
  Duration? get duration => state?.duration ?? episode.duration;

  @override
  bool operator ==(Object other) =>
      other is EpisodeWithState &&
      other.episode == episode &&
      other.state == state;

  @override
  int get hashCode => Object.hash(episode, state);
}

/// Podcasts and episodes cached in the local database, refreshed from feeds.
abstract interface class PodcastRepository {
  /// Fetches and stores the feed. 304 Not Modified is a successful no-op.
  Future<Result<void>> refresh(String feedUrl);

  /// Whether the stored copy is missing or older than [maxAge].
  Future<bool> isStale(String feedUrl, {Duration maxAge});

  /// Stores minimal metadata (e.g. from search) so a header can render
  /// before the feed is fetched. Never overwrites existing rows.
  Future<void> ensurePodcast(Podcast podcast);

  /// Stores minimal podcast and episode metadata (e.g. from episode search)
  /// so Episode detail, playback, queue and downloads work before the feed is
  /// fetched. Never overwrites existing rows.
  Future<void> ensureEpisode(Podcast podcast, Episode episode);

  Stream<Podcast?> watchPodcast(String feedUrl);
  Stream<List<EpisodeWithState>> watchEpisodes(String feedUrl);
  Future<Episode?> episode(String id);
  Future<Podcast?> podcast(String feedUrl);
}

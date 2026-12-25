import 'package:flutter/foundation.dart' show immutable;
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// One row of the Inbox: an episode of a followed show.
@immutable
final class InboxItem {
  const InboxItem(this.entry, {required this.podcastTitle, this.artworkUrl});

  /// Without show notes (`contentHtml`), which the list does not need.
  final EpisodeWithState entry;
  final String podcastTitle;

  /// The show's artwork, or the episode's when the show has none.
  final String? artworkUrl;

  Episode get episode => entry.episode;

  @override
  bool operator ==(Object other) =>
      other is InboxItem &&
      other.entry == entry &&
      other.podcastTitle == podcastTitle &&
      other.artworkUrl == artworkUrl;

  @override
  int get hashCode => Object.hash(entry, podcastTitle, artworkUrl);
}

/// An episode that a refresh found for the first time.
@immutable
final class NewEpisode {
  const NewEpisode({
    required this.id,
    required this.title,
    required this.podcastTitle,
  });

  final String id;
  final String title;
  final String podcastTitle;

  @override
  bool operator ==(Object other) =>
      other is NewEpisode &&
      other.id == id &&
      other.title == title &&
      other.podcastTitle == podcastTitle;

  @override
  int get hashCode => Object.hash(id, title, podcastTitle);
}

/// What was stored for a feed before refreshing it: whether it had ever been
/// fetched, and the date of its newest episode.
typedef FeedMark = ({bool fetched, DateTime? newest});

/// Episodes across all followed shows.
abstract interface class InboxRepository {
  /// The newest [limit] episodes of followed shows, newest first (undated
  /// last).
  Stream<List<InboxItem>> watch({required int limit});

  Future<FeedMark> mark(String feedUrl);

  /// Episodes of [feedUrl] first stored at or after [since] and published
  /// after [publishedAfter]. Undated episodes are left out.
  Future<List<NewEpisode>> addedSince(
    String feedUrl, {
    required DateTime since,
    DateTime? publishedAfter,
  });

  /// Marks the episode played and returns what was stored before, for undo.
  Future<EpisodeState?> markPlayed(Episode episode);

  /// Puts back what [markPlayed] returned.
  Future<void> restoreState(String episodeId, EpisodeState? previous);
}

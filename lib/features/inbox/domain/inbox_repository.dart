import 'package:flutter/foundation.dart' show immutable;
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// Episode filter on the Inbox screen (DESIGN_SYSTEM 11.8).
enum InboxFilter { all, unplayed, downloaded }

/// One row of the Inbox: an episode of a followed show.
@immutable
final class InboxItem {
  const InboxItem(
    this.entry, {
    required this.podcastTitle,
    this.artworkUrl,
    this.isNew = false,
  });

  /// Found by a refresh and not seen yet.
  final bool isNew;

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
      other.artworkUrl == artworkUrl &&
      other.isNew == isNew;

  @override
  int get hashCode => Object.hash(entry, podcastTitle, artworkUrl, isNew);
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

/// One state a mark replaced and the one it wrote, for undo.
typedef MarkUndo = ({EpisodeState? previous, EpisodeState written});

/// Episodes across all followed shows.
abstract interface class InboxRepository {
  /// The newest [limit] episodes of followed shows that match [filter], newest
  /// first (undated last), without the archived ones. The filter applies
  /// before the limit.
  Stream<List<InboxItem>> watch({
    required int limit,
    InboxFilter filter = InboxFilter.all,
  });

  /// How many episodes of followed shows are new: not seen, played or started.
  Stream<int> watchNewCount();

  /// Flags episodes a refresh has just found. Archived ones stay archived.
  Future<void> markNew(Iterable<String> episodeIds);

  /// Clears every new flag and returns the episodes that had one, for undo.
  Future<List<String>> markAllSeen();

  /// Removes the episode from the Inbox only. Returns what [unarchive] needs.
  Future<int> archive(String episodeId);

  Future<void> unarchive(String episodeId, int previous);

  Future<FeedMark> mark(String feedUrl);

  /// Episodes of [feedUrl] first stored at or after [since] and published
  /// after [publishedAfter]. Undated episodes are left out.
  Future<List<NewEpisode>> addedSince(
    String feedUrl, {
    required DateTime since,
    DateTime? publishedAfter,
  });

  /// Marks the episode played. Returns what [undoMarks] needs.
  Future<MarkUndo> markPlayed(Episode episode);

  /// Marks the episode unplayed, to start from the beginning. Returns what
  /// [undoMarks] needs.
  Future<MarkUndo> markUnplayed(Episode episode);

  /// Marks played every episode of the same show published before [episode],
  /// except [exceptId]; none when [episode] is undated. Returns what
  /// [undoMarks] needs, by episode id, for each one it changed.
  Future<Map<String, MarkUndo>> markOlderPlayed(
    Episode episode, {
    String? exceptId,
  });

  /// Marks played every unplayed episode of [feedUrl], except [exceptId].
  /// Returns what [undoMarks] needs, by episode id, for each one it changed.
  Future<Map<String, MarkUndo>> markAllPlayed(
    String feedUrl, {
    String? exceptId,
  });

  /// Puts back what each mark replaced. A state written since the mark (by
  /// listening, say) is newer and is left alone.
  Future<void> undoMarks(Map<String, MarkUndo> marks);

  /// The stored state of one episode.
  Future<EpisodeState?> state(String episodeId);

  /// [state], then again on every change.
  Stream<EpisodeState?> watchState(String episodeId);
}

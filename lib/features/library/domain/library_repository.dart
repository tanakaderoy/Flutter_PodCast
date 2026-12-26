import 'package:flutter/foundation.dart' show immutable;
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// Ordering for followed shows in Library (DESIGN_SYSTEM 11.9).
enum LibrarySort { recentlyUpdated, titleAZ, recentlyPlayed }

/// One item in the Library History tab.
@immutable
final class HistoryEntry {
  const HistoryEntry({
    required this.entry,
    required this.podcastTitle,
    required this.playedAt,
    this.artworkUrl,
  });

  final EpisodeWithState entry;
  final String podcastTitle;
  final DateTime playedAt;
  final String? artworkUrl;

  Episode get episode => entry.episode;

  @override
  bool operator ==(Object other) =>
      other is HistoryEntry &&
      other.entry == entry &&
      other.podcastTitle == podcastTitle &&
      other.playedAt == playedAt &&
      other.artworkUrl == artworkUrl;

  @override
  int get hashCode => Object.hash(entry, podcastTitle, playedAt, artworkUrl);
}

/// Followed podcasts (the `subscribed` flag on `podcasts`) and listening
/// history.
abstract interface class LibraryRepository {
  /// Followed shows, most recently followed first.
  Stream<List<Podcast>> watchSubscriptions();

  /// Followed shows sorted by [sort].
  Stream<List<Podcast>> watchLibraryShows(LibrarySort sort);

  /// The followed shows as they are now.
  Future<List<Podcast>> subscriptions();

  /// Followed shows ordered by the later of follow time and last listen time,
  /// newest first (ties by title), capped at [limit].
  Stream<List<Podcast>> watchRecentShows({int limit = 12});

  Stream<bool> watchIsSubscribed(String feedUrl);

  /// Unplayed episodes per followed feed URL; shows with none are absent.
  ///
  /// Counts from the newest episode already out when the show was followed, so
  /// a new follow starts at one rather than the whole back catalogue. Undated
  /// episodes are never counted.
  Stream<Map<String, int>> watchUnplayedCounts();

  /// Follows [podcast]; inserts a minimal row if it is not stored yet.
  Future<void> subscribe(Podcast podcast);
  Future<void> unsubscribe(String feedUrl);

  /// Played and listened episodes, newest first.
  Stream<List<HistoryEntry>> watchHistory({int limit = 200});

  /// Clears listening history (except [exceptEpisodeId] if loaded in player).
  Future<void> clearHistory({String? exceptEpisodeId});
}

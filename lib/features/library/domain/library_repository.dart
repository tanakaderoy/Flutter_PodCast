import 'package:podcast_core/podcast_core.dart';

/// Followed podcasts (the `subscribed` flag on `podcasts`).
abstract interface class LibraryRepository {
  /// Followed shows, most recently followed first.
  Stream<List<Podcast>> watchSubscriptions();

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
}

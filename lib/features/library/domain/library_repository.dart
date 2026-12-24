import 'package:podcast_core/podcast_core.dart';

/// Followed podcasts (the `subscribed` flag on `podcasts`).
abstract interface class LibraryRepository {
  /// Followed shows, most recently followed first.
  Stream<List<Podcast>> watchSubscriptions();
  Stream<bool> watchIsSubscribed(String feedUrl);

  /// Follows [podcast]; inserts a minimal row if it is not stored yet.
  Future<void> subscribe(Podcast podcast);
  Future<void> unsubscribe(String feedUrl);
}

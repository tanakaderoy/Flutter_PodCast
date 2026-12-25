import 'package:pod_cast_app/core/utils/concurrency.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// Fetches newly imported feeds, a few at a time, so they get artwork, author
/// and episodes.
final class ImportedFeedRefresher {
  ImportedFeedRefresher(this._podcasts, {this.concurrency = 4});

  final PodcastRepository _podcasts;

  /// Most feeds fetched at once.
  final int concurrency;

  /// Refreshes every feed and returns how many could not be loaded. One
  /// failing feed does not stop the others.
  Future<int> refresh(List<String> feedUrls) async {
    var failures = 0;
    await forEachLimited(feedUrls, concurrency, (url) async {
      try {
        if (await _podcasts.refresh(url) is Err) failures++;
      } catch (_) {
        failures++;
      }
    });
    return failures;
  }
}

import 'dart:math' as math;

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
    var next = 0;
    var failures = 0;
    Future<void> worker() async {
      while (next < feedUrls.length) {
        final url = feedUrls[next++];
        try {
          if (await _podcasts.refresh(url) is Err) failures++;
        } catch (_) {
          failures++;
        }
      }
    }

    await Future.wait([
      for (var i = 0; i < math.min(concurrency, feedUrls.length); i++) worker(),
    ]);
    return failures;
  }
}

import 'package:podcast_core/podcast_core.dart';

/// The last successful chart of each storefront and genre, for when the
/// network is gone. A `null` genre is the overall chart.
///
/// Best effort: neither method throws.
abstract interface class ChartCache {
  /// `null` when nothing usable is stored.
  Future<List<ChartEntry>?> read(String country, int? genreId);

  Future<void> write(String country, int? genreId, List<ChartEntry> entries);
}

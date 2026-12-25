import 'package:pod_cast_app/features/discover/domain/chart_cache.dart';
import 'package:podcast_core/podcast_core.dart';

/// In-memory [ChartCache].
class FakeChartCache implements ChartCache {
  final saved = <(String, int?), List<ChartEntry>>{};

  @override
  Future<List<ChartEntry>?> read(String country, int? genreId) async =>
      saved[(country, genreId)];

  @override
  Future<void> write(
    String country,
    int? genreId,
    List<ChartEntry> entries,
  ) async => saved[(country, genreId)] = entries;
}

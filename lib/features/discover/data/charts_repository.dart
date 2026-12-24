import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/network/http_providers.dart';
import 'package:pod_cast_app/features/discover/data/file_chart_cache.dart';
import 'package:pod_cast_app/features/discover/domain/chart_cache.dart';
import 'package:podcast_core/podcast_core.dart';

/// One chart, and whether it is the saved copy rather than a fresh one.
final class Charts {
  const Charts(this.entries, {required this.country, this.stale = false});

  final List<ChartEntry> entries;

  /// The device storefront the chart was loaded for.
  final String country;
  final bool stale;
}

/// Network-first charts that fall back to the last successful one.
final class ChartsRepository {
  const ChartsRepository(this._api, this._cache, {required this.country});

  final ItunesApi _api;
  final ChartCache _cache;
  final String country;

  Future<Result<Charts>> load({int? genreId}) async {
    final result = await _api.topCharts(limit: 50, genreId: genreId);
    if (result case Ok(:final value) when value.isNotEmpty) {
      unawaited(_cache.write(country, genreId, value));
      return Ok(Charts(value, country: country));
    }
    // A failure, or an empty answer that shouldn't replace a saved chart.
    final saved = await _cache.read(country, genreId);
    if (saved != null) {
      return Ok(Charts(saved, country: country, stale: true));
    }
    return result.map((entries) => Charts(entries, country: country));
  }
}

final chartCacheProvider = Provider<ChartCache>((ref) => FileChartCache());

final chartsRepositoryProvider = Provider<ChartsRepository>(
  (ref) => ChartsRepository(
    ref.watch(itunesApiProvider),
    ref.watch(chartCacheProvider),
    country: ref.watch(storefrontProvider),
  ),
);

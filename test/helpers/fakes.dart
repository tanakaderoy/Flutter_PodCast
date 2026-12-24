// Fakes shared by widget and provider tests; grows with each feature.
import 'dart:async';

import 'package:podcast_core/podcast_core.dart';

/// In-memory [ItunesApi].
class FakeItunesApi implements ItunesApi {
  FakeItunesApi({
    this.charts = const Ok([]),
    this.searchResults = const {},
    this.lookups = const {},
  });

  Result<List<ChartEntry>> charts;
  Map<String, Result<List<PodcastSearchResult>>> searchResults;
  Map<int, PodcastSearchResult> lookups;
  final searches = <String>[];

  /// When set, searches wait for this before answering.
  Completer<void>? gate;

  @override
  Future<Result<List<ChartEntry>>> topCharts({
    int limit = 50,
    int? genreId,
  }) async => charts;

  @override
  Future<Result<List<PodcastSearchResult>>> search(
    String term, {
    int limit = 50,
  }) async {
    searches.add(term);
    await gate?.future;
    return searchResults[term] ?? const Ok([]);
  }

  @override
  Future<Result<List<PodcastSearchResult>>> lookup(List<int> ids) async => Ok([
    for (final id in ids)
      if (lookups[id] case final r?) r,
  ]);
}

PodcastSearchResult searchResult(int id, {String? title}) =>
    PodcastSearchResult(
      itunesId: id,
      title: title ?? 'Show $id',
      author: 'Author $id',
      feedUrl: 'https://feeds.test/$id.xml',
    );

ChartEntry chartEntry(int id) =>
    ChartEntry(itunesId: id, title: 'Chart $id', author: 'Author $id');

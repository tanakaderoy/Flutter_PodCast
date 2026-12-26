import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/chart_entry.dart';
import '../models/episode_search_result.dart';
import '../models/podcast_search_result.dart';
import '../net/capped_http.dart';
import '../net/safe_url.dart';
import '../result.dart';
import 'storefront.dart';

/// iTunes directory operations. The app depends on this interface so tests
/// can fake it.
abstract interface class ItunesApi {
  Future<Result<List<PodcastSearchResult>>> search(String term, {int limit});
  Future<Result<List<EpisodeSearchResult>>> searchEpisodes(
    String term, {
    int limit,
  });
  Future<Result<List<PodcastSearchResult>>> lookup(List<int> ids);
  Future<Result<List<ChartEntry>>> topCharts({int limit, int? genreId});
}

/// HTTP implementation of [ItunesApi] (iTunes Search API + Apple charts).
final class ItunesClient implements ItunesApi {
  ItunesClient(
    this._client, {
    this.country = 'US',
    this.timeout = const Duration(seconds: 15),
  });

  final http.Client _client;
  final String country;
  final Duration timeout;

  /// `https://itunes.apple.com/search?...`
  Uri searchUri(String term, {int limit = 50}) =>
      Uri.https('itunes.apple.com', '/search', {
        'media': 'podcast',
        'entity': 'podcast',
        'term': term.trim(),
        'limit': '$limit',
        'country': country,
      });

  /// `https://itunes.apple.com/search?media=podcast&entity=podcastEpisode&...`
  Uri searchEpisodesUri(String term, {int limit = 50}) =>
      Uri.https('itunes.apple.com', '/search', {
        'media': 'podcast',
        'entity': 'podcastEpisode',
        'term': term.trim(),
        'limit': '$limit',
        'country': country,
      });

  /// `https://itunes.apple.com/lookup?id=1,2&entity=podcast`
  ///
  /// Lookups resolve chart rows, so they ask the storefront the chart is from.
  Uri lookupUri(List<int> ids) => Uri.https('itunes.apple.com', '/lookup', {
    'id': ids.join(','),
    'entity': 'podcast',
    'country': chartStorefront(country),
  });

  /// Apple marketing-tools chart, or the legacy per-genre chart when
  /// [genreId] is set (the new API has no genre filter).
  Uri topChartsUri({int limit = 50, int? genreId}) {
    final c = chartStorefront(country).toLowerCase();
    if (genreId != null) {
      return Uri.https(
        'itunes.apple.com',
        '/$c/rss/toppodcasts/limit=$limit/genre=$genreId/json',
      );
    }
    return Uri.https(
      'rss.marketingtools.apple.com',
      '/api/v2/$c/podcasts/top/$limit/podcasts.json',
    );
  }

  @override
  Future<Result<List<PodcastSearchResult>>> search(
    String term, {
    int limit = 50,
  }) async {
    if (term.trim().isEmpty) return const Ok([]);
    return _getJson(searchUri(term, limit: limit), _results);
  }

  @override
  Future<Result<List<EpisodeSearchResult>>> searchEpisodes(
    String term, {
    int limit = 50,
  }) async {
    if (term.trim().isEmpty) return const Ok([]);
    return _getJson(searchEpisodesUri(term, limit: limit), _episodeResults);
  }

  @override
  Future<Result<List<PodcastSearchResult>>> lookup(List<int> ids) async {
    if (ids.isEmpty) return const Ok([]);
    return _getJson(lookupUri(ids), _results);
  }

  @override
  Future<Result<List<ChartEntry>>> topCharts({int limit = 50, int? genreId}) {
    return _getJson(
      topChartsUri(limit: limit, genreId: genreId),
      genreId == null ? _charts : _legacyCharts,
    );
  }

  Future<Result<T>> _getJson<T>(
    Uri uri,
    T Function(Object? json) decode,
  ) async {
    final result = await cappedGet(
      _client,
      uri,
      maxBytes: BodyLimits.apiBytes,
      timeout: timeout,
      headers: const {'Accept': 'application/json'},
    );
    switch (result) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: final response):
        if (response.statusCode != 200) {
          return Err(HttpStatusFailure(response.statusCode, uri));
        }
        try {
          return Ok(decode(jsonDecode(response.body)));
        } on FormatException catch (e) {
          return Err(ParseFailure(e.message));
        } on TypeError catch (e) {
          return Err(ParseFailure('Unexpected JSON shape: $e'));
        }
    }
  }
}

List<PodcastSearchResult> _results(Object? json) {
  final results = (json as Map<String, Object?>)['results'] as List<Object?>;
  return [
    for (final r in results.whereType<Map<String, Object?>>())
      if (SafeUrl.httpsString(r['feedUrl'] as String?) case final feedUrl?)
        _sanitize(PodcastSearchResult.fromItunesJson(r), feedUrl),
  ];
}

List<EpisodeSearchResult> _episodeResults(Object? json) {
  final results = (json as Map<String, Object?>)['results'] as List<Object?>;
  final out = <EpisodeSearchResult>[];
  for (final r in results.whereType<Map<String, Object?>>()) {
    try {
      out.add(EpisodeSearchResult.fromItunesJson(r));
    } on FormatException {
      // Skip items missing required podcast/audio URLs.
    }
  }
  return out;
}

PodcastSearchResult _sanitize(PodcastSearchResult r, String feedUrl) =>
    PodcastSearchResult(
      itunesId: r.itunesId,
      title: r.title,
      author: r.author,
      feedUrl: feedUrl,
      artworkUrl: SafeUrl.httpsString(r.artworkUrl),
      genre: r.genre,
      trackCount: r.trackCount,
    );

List<ChartEntry> _charts(Object? json) {
  final feed = (json as Map<String, Object?>)['feed'] as Map<String, Object?>;
  final results = feed['results'] as List<Object?>? ?? const [];
  return [
    for (final r in results.whereType<Map<String, Object?>>())
      _sanitizeChart(ChartEntry.fromJson(r)),
  ];
}

/// Legacy `itunes.apple.com/{cc}/rss/toppodcasts/.../json` shape.
List<ChartEntry> _legacyCharts(Object? json) {
  final feed = (json as Map<String, Object?>)['feed'] as Map<String, Object?>;
  final entries = feed['entry'];
  final list = switch (entries) {
    final List<Object?> l => l,
    final Map<String, Object?> m => [m],
    _ => const <Object?>[],
  };
  String? label(Map<String, Object?> e, String key) =>
      (e[key] as Map<String, Object?>?)?['label'] as String?;
  return [
    for (final e in list.whereType<Map<String, Object?>>())
      _sanitizeChart(
        ChartEntry(
          itunesId: int.parse(
            ((e['id'] as Map<String, Object?>)['attributes']
                    as Map<String, Object?>)['im:id']
                as String,
          ),
          title: label(e, 'im:name') ?? '',
          author: label(e, 'im:artist') ?? '',
          artworkUrl: upscaleArtwork(
            ((e['im:image'] as List<Object?>?)?.lastOrNull
                    as Map<String, Object?>?)?['label']
                as String?,
          ),
          genres: [
            if (((e['category'] as Map<String, Object?>?)?['attributes']
                    as Map<String, Object?>?)?['label']
                case final String g)
              g,
          ],
        ),
      ),
  ];
}

ChartEntry _sanitizeChart(ChartEntry c) => ChartEntry(
  itunesId: c.itunesId,
  title: c.title,
  author: c.author,
  artworkUrl: SafeUrl.httpsString(c.artworkUrl),
  genres: c.genres,
);

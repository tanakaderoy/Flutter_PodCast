// Fakes shared by widget and provider tests; grows with each feature.
import 'dart:async';

import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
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

/// In-memory [PodcastRepository].
class FakePodcastRepository implements PodcastRepository {
  final podcasts = <String, Podcast>{};
  final episodes = <String, List<EpisodeWithState>>{};
  Result<void> refreshResult = const Ok(null);
  bool stale = true;
  int refreshes = 0;
  final _changes = StreamController<void>.broadcast();

  void put(Podcast p, List<Episode> eps) {
    podcasts[p.feedUrl] = p;
    episodes[p.feedUrl] = [for (final e in eps) EpisodeWithState(e)];
    _changes.add(null);
  }

  @override
  Future<Result<void>> refresh(String feedUrl) async {
    refreshes++;
    return refreshResult;
  }

  @override
  Future<bool> isStale(String feedUrl, {Duration? maxAge}) async => stale;

  @override
  Future<void> ensurePodcast(Podcast podcast) async {
    podcasts.putIfAbsent(podcast.feedUrl, () => podcast);
    _changes.add(null);
  }

  Stream<T> _watch<T>(T Function() read) async* {
    yield read();
    await for (final _ in _changes.stream) {
      yield read();
    }
  }

  @override
  Stream<Podcast?> watchPodcast(String feedUrl) =>
      _watch(() => podcasts[feedUrl]);

  @override
  Stream<List<EpisodeWithState>> watchEpisodes(String feedUrl) =>
      _watch(() => episodes[feedUrl] ?? const []);

  @override
  Future<Episode?> episode(String id) async {
    for (final list in episodes.values) {
      for (final e in list) {
        if (e.episode.id == id) return e.episode;
      }
    }
    return null;
  }

  @override
  Future<Podcast?> podcast(String feedUrl) async => podcasts[feedUrl];
}

Episode testEpisode(String feedUrl, int n) => Episode(
  id: Episode.idOf(feedUrl, 'g$n'),
  feedUrl: feedUrl,
  guid: 'g$n',
  title: 'Episode $n',
  description: 'About episode $n',
  audioUrl: 'https://cdn.test/$n.mp3',
  duration: const Duration(minutes: 30),
  publishedAt: DateTime.utc(2026, 1, n),
);

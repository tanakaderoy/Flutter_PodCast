import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/network/connectivity_provider.dart';
import 'package:pod_cast_app/core/network/http_providers.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/features/discover/data/charts_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// Apple top podcasts of the device's storefront, by genre id (`null` is the
/// overall chart).
final chartsProvider = FutureProvider.family<Charts, int?>((
  ref,
  genreId,
) async {
  final repository = ref.watch(chartsRepositoryProvider);
  final result = await repository.load(genreId: genreId);
  if (result case Ok(:final value)) {
    if (value.stale) {
      ref.read(isOfflineProvider.notifier).markOffline();
    } else {
      ref.read(isOfflineProvider.notifier).markOnline();
    }
  } else if (result case Err(:final failure)) {
    ref.read(isOfflineProvider.notifier).reportFailure(failure);
  }
  return result.getOrThrow();
});

/// The category picked for Home's top charts; `null` is all categories.
final chartGenreProvider = NotifierProvider<ChartGenreController, ChartGenre?>(
  ChartGenreController.new,
);

class ChartGenreController extends Notifier<ChartGenre?> {
  @override
  ChartGenre? build() => null;

  void select(ChartGenre? genre) {
    state = genre;
    if (genre == null) return;
    // Picking a category again retries one that failed or is out of date.
    final provider = chartsProvider(genre.id);
    if (needsReload(ref.read(provider))) ref.invalidate(provider);
  }
}

/// Whether a retry should load [charts] again: it failed, is a saved copy or
/// is empty, and isn't already loading.
bool needsReload(AsyncValue<Charts> charts) =>
    !charts.isLoading &&
    (charts.hasError ||
        (charts.value?.stale ?? false) ||
        (charts.value?.entries.isEmpty ?? false));

/// What Home shows for [charts] in the [country] storefront. A provider keeps
/// its last value while reloading and after a failure, so: another region's
/// chart is never shown, a kept chart that failed to refresh is marked stale,
/// and a retry with nothing to show is loading rather than still failed.
AsyncValue<Charts> displayedCharts(AsyncValue<Charts> charts, String country) {
  final kept = charts.value;
  if (kept != null && kept.country == country) {
    if (charts.isLoading) {
      return kept.entries.isEmpty ? const AsyncLoading() : AsyncData(kept);
    }
    if (!charts.hasError) return AsyncData(kept);
    return AsyncData(Charts(kept.entries, country: country, stale: true));
  }
  if (charts.isLoading) return const AsyncLoading();
  if (charts.error case final error?) {
    return AsyncError(error, charts.stackTrace ?? StackTrace.empty);
  }
  return const AsyncLoading();
}

/// Resolves an iTunes id to a search result with a feed URL.
Future<Result<PodcastSearchResult>> resolveItunesId(
  ItunesApi api,
  int itunesId,
) async {
  final result = await api.lookup([itunesId]);
  return switch (result) {
    Ok(:final value) when value.isNotEmpty => Ok(value.first),
    Ok() => const Err(NotFoundFailure('Podcast')),
    Err(:final failure) => Err(failure),
  };
}

/// Search target on the Search results page (DESIGN_SYSTEM 8.6 / 11.3).
enum SearchMode { podcasts, episodes }

/// Recent search history (max 10, newest first) persisted in preferences.
final recentSearchesProvider =
    NotifierProvider<RecentSearchesController, List<String>>(
      RecentSearchesController.new,
    );

class RecentSearchesController extends Notifier<List<String>> {
  @override
  List<String> build() => ref.watch(appPreferencesProvider).recentSearches;

  Future<void> add(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    final next = [
      trimmed,
      for (final existing in state)
        if (existing != trimmed) existing,
    ].take(AppPreferences.maxRecentSearches).toList();
    state = next;
    await ref.read(appPreferencesProvider).setRecentSearches(next);
  }

  Future<void> remove(String query) async {
    final next = [
      for (final existing in state)
        if (existing != query) existing,
    ];
    state = next;
    await ref.read(appPreferencesProvider).setRecentSearches(next);
  }

  Future<void> clear() async {
    state = const [];
    await ref.read(appPreferencesProvider).setRecentSearches(const []);
  }
}

/// Search state: the term the results belong to, the active mode, plus the
/// podcast and episode results.
final class SearchState {
  const SearchState({
    this.term = '',
    this.mode = SearchMode.podcasts,
    this.results = const AsyncData([]),
    this.episodeResults = const AsyncData([]),
  });

  final String term;
  final SearchMode mode;
  final AsyncValue<List<PodcastSearchResult>> results;
  final AsyncValue<List<EpisodeSearchResult>> episodeResults;

  SearchState copyWith({
    String? term,
    SearchMode? mode,
    AsyncValue<List<PodcastSearchResult>>? results,
    AsyncValue<List<EpisodeSearchResult>>? episodeResults,
  }) => SearchState(
    term: term ?? this.term,
    mode: mode ?? this.mode,
    results: results ?? this.results,
    episodeResults: episodeResults ?? this.episodeResults,
  );
}

final searchControllerProvider =
    NotifierProvider<SearchController, SearchState>(SearchController.new);

/// Debounced iTunes search; results for stale terms are dropped.
class SearchController extends Notifier<SearchState> {
  static const debounce = Duration(milliseconds: 350);

  Timer? _timer;
  String _episodeTerm = '';

  @override
  SearchState build() {
    ref.onDispose(() => _timer?.cancel());
    return const SearchState();
  }

  void setMode(SearchMode mode) {
    if (state.mode == mode) return;
    state = state.copyWith(mode: mode);
    if (mode == SearchMode.episodes &&
        state.term.isNotEmpty &&
        (_episodeTerm != state.term || state.episodeResults.hasError)) {
      state = state.copyWith(episodeResults: const AsyncLoading());
      unawaited(_runEpisodes(state.term));
    }
  }

  /// Schedules a search after [debounce]; an empty term clears results.
  void onQueryChanged(String term) {
    _timer?.cancel();
    final trimmed = term.trim();
    if (trimmed.isEmpty) {
      _episodeTerm = '';
      state = SearchState(mode: state.mode);
      return;
    }
    state = SearchState(
      term: trimmed,
      mode: state.mode,
      results: const AsyncLoading(),
      episodeResults: state.mode == SearchMode.episodes
          ? const AsyncLoading()
          : const AsyncData([]),
    );
    _timer = Timer(debounce, () => unawaited(_runForMode(trimmed)));
  }

  /// Searches immediately (keyboard submit, retry).
  Future<void> submit(String term) {
    _timer?.cancel();
    final trimmed = term.trim();
    if (trimmed.isEmpty) {
      _episodeTerm = '';
      state = SearchState(mode: state.mode);
      return Future.value();
    }
    state = SearchState(
      term: trimmed,
      mode: state.mode,
      results: state.mode == SearchMode.podcasts
          ? const AsyncLoading()
          : state.results,
      episodeResults: state.mode == SearchMode.episodes
          ? const AsyncLoading()
          : state.episodeResults,
    );
    return _runForMode(trimmed);
  }

  Future<void> _runForMode(String term) =>
      state.mode == SearchMode.episodes ? _runEpisodes(term) : _run(term);

  Future<void> _run(String term) async {
    final result = await ref.read(itunesApiProvider).search(term);
    if (!ref.mounted || state.term != term) return; // stale
    ref.read(isOfflineProvider.notifier).reportResult(result);
    state = state.copyWith(
      results: switch (result) {
        Ok(:final value) => AsyncData(value),
        Err(:final failure) => AsyncError(failure, StackTrace.current),
      },
    );
  }

  Future<void> _runEpisodes(String term) async {
    _episodeTerm = term;
    final result = await ref.read(itunesApiProvider).searchEpisodes(term);
    if (!ref.mounted || state.term != term) return; // stale
    ref.read(isOfflineProvider.notifier).reportResult(result);
    state = state.copyWith(
      episodeResults: switch (result) {
        Ok(:final value) => AsyncData(value),
        Err(:final failure) => AsyncError(failure, StackTrace.current),
      },
    );
  }
}

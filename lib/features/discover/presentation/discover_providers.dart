import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/network/http_providers.dart';
import 'package:podcast_core/podcast_core.dart';

/// Apple top podcasts (US).
final topChartsProvider = FutureProvider<List<ChartEntry>>((ref) async {
  final result = await ref.watch(itunesApiProvider).topCharts(limit: 50);
  return result.getOrThrow();
});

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

/// Search state: the term the results belong to, plus the results.
final class SearchState {
  const SearchState({this.term = '', this.results = const AsyncData([])});

  final String term;
  final AsyncValue<List<PodcastSearchResult>> results;
}

final searchControllerProvider =
    NotifierProvider<SearchController, SearchState>(SearchController.new);

/// Debounced iTunes search; results for stale terms are dropped.
class SearchController extends Notifier<SearchState> {
  static const debounce = Duration(milliseconds: 350);

  Timer? _timer;

  @override
  SearchState build() {
    ref.onDispose(() => _timer?.cancel());
    return const SearchState();
  }

  /// Schedules a search after [debounce]; an empty term clears results.
  void onQueryChanged(String term) {
    _timer?.cancel();
    final trimmed = term.trim();
    if (trimmed.isEmpty) {
      state = const SearchState();
      return;
    }
    state = SearchState(term: trimmed, results: const AsyncLoading());
    _timer = Timer(debounce, () => unawaited(_run(trimmed)));
  }

  /// Searches immediately (keyboard submit, retry).
  Future<void> submit(String term) {
    _timer?.cancel();
    final trimmed = term.trim();
    if (trimmed.isEmpty) {
      state = const SearchState();
      return Future.value();
    }
    state = SearchState(term: trimmed, results: const AsyncLoading());
    return _run(trimmed);
  }

  Future<void> _run(String term) async {
    final result = await ref.read(itunesApiProvider).search(term);
    if (!ref.mounted || state.term != term) return; // stale
    state = SearchState(
      term: term,
      results: switch (result) {
        Ok(:final value) => AsyncData(value),
        Err(:final failure) => AsyncError(failure, StackTrace.current),
      },
    );
  }
}

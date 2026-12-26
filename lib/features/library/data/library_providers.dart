import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/features/library/data/sqflite_library_repository.dart';
import 'package:pod_cast_app/features/library/domain/library_repository.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/features/sync/data/sync_providers.dart';
import 'package:podcast_core/podcast_core.dart';

/// Active tab in the Library screen.
enum LibraryTab { shows, downloads, history }

final libraryTabProvider = NotifierProvider<LibraryTabController, LibraryTab>(
  LibraryTabController.new,
);

class LibraryTabController extends Notifier<LibraryTab> {
  @override
  LibraryTab build() => LibraryTab.shows;

  void select(LibraryTab tab) {
    if (state != tab) state = tab;
  }
}

final librarySortProvider =
    NotifierProvider<LibrarySortController, LibrarySort>(
      LibrarySortController.new,
    );

class LibrarySortController extends Notifier<LibrarySort> {
  @override
  LibrarySort build() {
    final name = ref.watch(appPreferencesProvider).librarySortName;
    return LibrarySort.values.firstWhere(
      (s) => s.name == name,
      orElse: () => LibrarySort.recentlyUpdated,
    );
  }

  Future<void> set(LibrarySort sort) async {
    state = sort;
    await ref.read(appPreferencesProvider).setLibrarySortName(sort.name);
  }
}

final libraryRepositoryProvider = Provider<LibraryRepository>(
  (ref) => SqfliteLibraryRepository(
    ref.watch(databaseProvider),
    ref.watch(tableChangeBusProvider),
    clock: ref.watch(clockProvider),
  ),
);

final subscriptionsProvider = StreamProvider<List<Podcast>>(
  (ref) => ref.watch(libraryRepositoryProvider).watchSubscriptions(),
);

final libraryShowsProvider = StreamProvider<List<Podcast>>((ref) {
  final sort = ref.watch(librarySortProvider);
  return ref.watch(libraryRepositoryProvider).watchLibraryShows(sort);
});

final libraryHistoryProvider = StreamProvider<List<HistoryEntry>>(
  (ref) => ref.watch(libraryRepositoryProvider).watchHistory(),
);

final recentShowsProvider = StreamProvider<List<Podcast>>(
  (ref) => ref.watch(libraryRepositoryProvider).watchRecentShows(),
);

final unplayedCountsProvider = StreamProvider<Map<String, int>>(
  (ref) => ref.watch(libraryRepositoryProvider).watchUnplayedCounts(),
);

final isSubscribedProvider = StreamProvider.family<bool, String>(
  (ref, feedUrl) =>
      ref.watch(libraryRepositoryProvider).watchIsSubscribed(feedUrl),
);

final libraryControllerProvider = Provider<LibraryController>(
  LibraryController.new,
);

/// Follow/unfollow commands; every write schedules a sync.
class LibraryController {
  LibraryController(this._ref);

  final Ref _ref;

  Future<void> subscribe(Podcast podcast) async {
    await _ref.read(libraryRepositoryProvider).subscribe(podcast);
    _ref.read(syncRepositoryProvider).scheduleSync();
    // Make sure episodes are available (refresh failures are non-fatal).
    unawaited(_ref.read(podcastRepositoryProvider).refresh(podcast.feedUrl));
  }

  Future<void> unsubscribe(String feedUrl) async {
    await _ref.read(libraryRepositoryProvider).unsubscribe(feedUrl);
    _ref.read(syncRepositoryProvider).scheduleSync();
  }
}

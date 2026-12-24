import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/features/library/data/sqflite_library_repository.dart';
import 'package:pod_cast_app/features/library/domain/library_repository.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/features/sync/data/sync_providers.dart';
import 'package:podcast_core/podcast_core.dart';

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

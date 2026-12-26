import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/core/network/connectivity_provider.dart';
import 'package:pod_cast_app/core/network/http_providers.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/features/podcast/data/feed_fetcher.dart';
import 'package:pod_cast_app/features/podcast/data/sqflite_podcast_repository.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';

final feedFetcherProvider = Provider<FeedFetcher>(
  (ref) => HttpFeedFetcher(ref.watch(httpClientProvider)),
);

final podcastRepositoryProvider = Provider<PodcastRepository>(
  (ref) => SqflitePodcastRepository(
    ref.watch(databaseProvider),
    ref.watch(feedFetcherProvider),
    ref.watch(tableChangeBusProvider),
    clock: ref.watch(clockProvider),
  ),
);

final podcastProvider = StreamProvider.autoDispose.family<Podcast?, String>(
  (ref, feedUrl) => ref.watch(podcastRepositoryProvider).watchPodcast(feedUrl),
);

final episodesProvider = StreamProvider.autoDispose
    .family<List<EpisodeWithState>, String>(
      (ref, feedUrl) =>
          ref.watch(podcastRepositoryProvider).watchEpisodes(feedUrl),
    );

final episodeProvider = FutureProvider.autoDispose.family<Episode?, String>(
  (ref, id) => ref.watch(podcastRepositoryProvider).episode(id),
);

/// Refreshes the feed when the screen opens and the copy is stale.
/// Errors surface as [AsyncError] with the [Failure].
final refreshOnOpenProvider = FutureProvider.autoDispose.family<void, String>((
  ref,
  feedUrl,
) async {
  final repo = ref.watch(podcastRepositoryProvider);
  if (!await repo.isStale(feedUrl)) return;
  final result = await repo.refresh(feedUrl);
  ref.read(isOfflineProvider.notifier).reportResult(result);
  result.getOrThrow();
});

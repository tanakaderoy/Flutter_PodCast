import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/queue/data/sqflite_queue_repository.dart';
import 'package:pod_cast_app/features/queue/domain/queue_repository.dart';

final queueRepositoryProvider = Provider<QueueRepository>(
  (ref) => SqfliteQueueRepository(
    ref.watch(databaseProvider),
    ref.watch(tableChangeBusProvider),
  ),
);

final queueProvider =
    StreamNotifierProvider<QueueController, List<QueuedEpisode>>(
      QueueController.new,
    );

/// The queue and its commands. Removing and reordering show at once; the
/// database then confirms.
class QueueController extends StreamNotifier<List<QueuedEpisode>> {
  QueueRepository get _repo => ref.read(queueRepositoryProvider);

  @override
  Stream<List<QueuedEpisode>> build() =>
      ref.watch(queueRepositoryProvider).watch();

  Future<void> playNext(String episodeId) => _repo.playNext(episodeId);

  Future<void> addLast(String episodeId) => _repo.addLast(episodeId);

  Future<QueueSlot?> remove(String episodeId) {
    if (state.value case final items?) {
      state = AsyncData([
        for (final i in items)
          if (i.episode.id != episodeId) i,
      ]);
    }
    return _repo.remove(episodeId);
  }

  /// Puts the listed episodes in this order (see [QueueRepository.reorder]).
  Future<void> reorder(List<String> episodeIds) {
    if (state.value case final items?) {
      final byId = {for (final i in items) i.episode.id: i};
      final listed = episodeIds.toSet();
      var next = 0;
      state = AsyncData([
        for (final i in items)
          listed.contains(i.episode.id) ? byId[episodeIds[next++]]! : i,
      ]);
    }
    return _repo.reorder(episodeIds);
  }

  Future<List<QueueSlot>> clear() {
    state = const AsyncData([]);
    return _repo.clear();
  }

  Future<void> restore(List<QueueSlot> slots) => _repo.restore(slots);
}

/// What plays after the loaded episode, which is never listed here.
final upNextProvider = Provider<List<QueuedEpisode>>((ref) {
  final current = ref.watch(
    nowPlayingProvider.select((n) => n.value?.episode.id),
  );
  final queue = ref.watch(queueProvider).value ?? const [];
  return [
    for (final i in queue)
      if (i.episode.id != current) i,
  ];
});

/// Whether an episode is in the queue.
final isQueuedProvider = Provider.family<bool, String>(
  (ref, episodeId) => ref.watch(
    queueProvider.select(
      (q) => q.value?.any((i) => i.episode.id == episodeId) ?? false,
    ),
  ),
);

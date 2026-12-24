import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/features/discover/data/sqflite_continue_listening_repository.dart';
import 'package:pod_cast_app/features/discover/domain/continue_listening_repository.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';

final continueListeningRepositoryProvider =
    Provider<ContinueListeningRepository>(
      (ref) => SqfliteContinueListeningRepository(
        ref.watch(databaseProvider),
        ref.watch(tableChangeBusProvider),
      ),
    );

final continueListeningProvider = StreamProvider<List<InProgressEpisode>>((
  ref,
) {
  final loaded = ref.watch(
    nowPlayingProvider.select((now) => now.value?.episode.id),
  );
  return ref
      .watch(continueListeningRepositoryProvider)
      .watchInProgress(loadedEpisodeId: loaded);
});

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/features/discover/data/sqflite_continue_listening_repository.dart';
import 'package:pod_cast_app/features/discover/domain/continue_listening_repository.dart';

final continueListeningRepositoryProvider =
    Provider<ContinueListeningRepository>(
      (ref) => SqfliteContinueListeningRepository(
        ref.watch(databaseProvider),
        ref.watch(tableChangeBusProvider),
      ),
    );

final continueListeningProvider = StreamProvider<List<InProgressEpisode>>(
  (ref) => ref.watch(continueListeningRepositoryProvider).watchInProgress(),
);

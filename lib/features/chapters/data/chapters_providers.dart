import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/core/network/http_providers.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/features/chapters/data/sqflite_chapters_repository.dart';
import 'package:pod_cast_app/features/chapters/domain/chapters_repository.dart';
import 'package:podcast_core/podcast_core.dart';

final chaptersApiProvider = Provider<ChaptersApi>(
  (ref) => ChaptersClient(ref.watch(httpClientProvider)),
);

final chaptersRepositoryProvider = Provider<ChaptersRepository>(
  (ref) => SqfliteChaptersRepository(
    ref.watch(databaseProvider),
    ref.watch(chaptersApiProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// Which chapter file to load, and for which episode.
typedef ChapterSource = ({String episodeId, String url});

/// A failure is a value here, so it is not retried behind the user's back;
/// invalidate to try again.
final chaptersProvider = FutureProvider.autoDispose
    .family<Result<ChapterList>, ChapterSource>(
      (ref, source) => ref
          .watch(chaptersRepositoryProvider)
          .chapters(source.episodeId, source.url),
    );

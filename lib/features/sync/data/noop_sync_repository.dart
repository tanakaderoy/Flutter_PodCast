import 'package:pod_cast_app/features/sync/domain/sync_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// Used when Firebase is unavailable.
final class NoopSyncRepository implements SyncRepository {
  const NoopSyncRepository();

  @override
  Stream<SyncStatus> get status => Stream.value(SyncStatus.disabled);

  @override
  Future<void> syncNow() async {}

  @override
  void scheduleSync() {}

  @override
  Future<void> confirmAccount() async {}

  @override
  Future<Result<void>> deleteCloudData() async =>
      const Err(UnexpectedFailure('sync unavailable'));
}

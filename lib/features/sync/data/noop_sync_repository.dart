import 'package:pod_cast_app/features/sync/domain/sync_repository.dart';

/// Used while signed out or when Firebase is unavailable.
final class NoopSyncRepository implements SyncRepository {
  const NoopSyncRepository();

  @override
  Stream<SyncStatus> get status => Stream.value(SyncStatus.disabled);

  @override
  Future<void> syncNow() async {}

  @override
  void scheduleSync() {}
}

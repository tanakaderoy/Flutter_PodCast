import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/features/sync/data/noop_sync_repository.dart';
import 'package:pod_cast_app/features/sync/domain/sync_repository.dart';

/// Firestore implementation arrives with ticket #19.
final syncRepositoryProvider = Provider<SyncRepository>(
  (ref) => const NoopSyncRepository(),
);

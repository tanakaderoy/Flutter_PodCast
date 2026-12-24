import 'package:flutter/foundation.dart' show immutable;

enum SyncPhase { disabled, idle, syncing, error }

/// Sync state for the Account screen.
@immutable
final class SyncStatus {
  const SyncStatus(this.phase, {this.lastSyncedAt, this.error});

  static const disabled = SyncStatus(SyncPhase.disabled);

  final SyncPhase phase;
  final DateTime? lastSyncedAt;
  final Object? error;
}

/// Backs up subscriptions and progress for signed-in users (ticket #19).
abstract interface class SyncRepository {
  Stream<SyncStatus> get status;

  /// Push then pull.
  Future<void> syncNow();

  /// Debounced sync after a local change.
  void scheduleSync();
}

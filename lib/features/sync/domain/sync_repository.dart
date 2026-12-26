import 'package:flutter/foundation.dart' show immutable;
import 'package:podcast_core/podcast_core.dart';

enum SyncPhase { disabled, idle, syncing, error }

/// Sync state for the Account screen.
@immutable
final class SyncStatus {
  const SyncStatus(this.phase, {this.lastSyncedAt, this.failure});

  static const disabled = SyncStatus(SyncPhase.disabled);

  final SyncPhase phase;
  final DateTime? lastSyncedAt;
  final Failure? failure;

  /// Only the connection is missing; sync resumes by itself.
  bool get offline => phase == SyncPhase.error && failure is NetworkFailure;

  @override
  bool operator ==(Object other) =>
      other is SyncStatus &&
      other.phase == phase &&
      other.lastSyncedAt == lastSyncedAt &&
      other.failure == failure;

  @override
  int get hashCode => Object.hash(phase, lastSyncedAt, failure);
}

/// Backs up subscriptions and progress for signed-in users (ticket #19).
abstract interface class SyncRepository {
  /// Emits the current status on listen.
  Stream<SyncStatus> get status;

  /// Pull, merge, then push.
  Future<void> syncNow();

  /// Uploads soon, after a local change.
  void scheduleSync();

  /// Deletes the account's cloud data and stops syncing until the next
  /// sign-in. Local data is kept.
  Future<Result<void>> deleteCloudData();
}

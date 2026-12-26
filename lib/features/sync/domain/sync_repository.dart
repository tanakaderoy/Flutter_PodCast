import 'package:flutter/foundation.dart' show immutable;
import 'package:podcast_core/podcast_core.dart';

enum SyncPhase {
  disabled,

  /// Signed in with another account than this device's library was last synced
  /// with. Nothing is sent or merged until [SyncRepository.confirmAccount].
  confirmAccount,
  idle,
  syncing,
  error,
}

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

  /// Combines this device's library with the account's, after
  /// [SyncPhase.confirmAccount]. To decline, sign out.
  Future<void> confirmAccount();

  /// Deletes the account's cloud data, then signs out. Local data is kept.
  Future<Result<void>> deleteCloudData();
}

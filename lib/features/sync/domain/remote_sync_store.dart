import 'package:pod_cast_app/features/sync/domain/sync_records.dart';

/// Some records from the cloud.
final class RemotePage {
  const RemotePage(this.records, {this.cursor});

  final List<SyncRecord> records;

  /// Server time (epoch ms) up to which everything has been delivered, or null
  /// if that is not known.
  final int? cursor;
}

/// The user's records in the cloud.
///
/// Methods throw a `Failure`: `NetworkFailure` when offline.
abstract interface class RemoteSyncStore {
  /// Records written at server time [cursor] (epoch ms) or later, all if null;
  /// oldest write first.
  Stream<RemotePage> fetch(String uid, SyncKind kind, {int? cursor});

  /// Like [fetch], then every later write as it happens.
  Stream<RemotePage> watch(String uid, SyncKind kind, {int? cursor});

  /// Writes the [records] that are newer than what the cloud holds. Returns
  /// the cloud's version of the others, which it leaves alone.
  Future<List<SyncRecord>> push(
    String uid,
    SyncKind kind,
    List<SyncRecord> records,
  );

  Future<int> count(String uid, SyncKind kind);

  /// Deletes everything stored for [uid].
  Future<void> deleteAll(String uid);
}

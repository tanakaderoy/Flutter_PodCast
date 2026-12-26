import 'package:pod_cast_app/core/utils/concurrency.dart';
import 'package:pod_cast_app/features/sync/data/sqflite_sync_store.dart';
import 'package:pod_cast_app/features/sync/domain/remote_sync_store.dart';
import 'package:pod_cast_app/features/sync/domain/sync_merge.dart';
import 'package:pod_cast_app/features/sync/domain/sync_records.dart';

/// Called with the records a merge changed on this device.
typedef OnMerged = void Function(SyncKind kind, List<SyncRecord> records);

/// Moves records between the local database and the cloud. Not reentrant: the
/// repository runs one operation at a time.
final class SyncEngine {
  SyncEngine(this._local, this._remote, {this.onMerged});

  final SqfliteSyncStore _local;
  final RemoteSyncStore _remote;
  final OnMerged? onMerged;

  /// Records per upload, and uploads at a time.
  static const _chunk = 25;
  static const _parallel = 4;

  /// Merges cloud changes, then uploads local ones. Pulling first means a
  /// device never overwrites what it has not seen. [active] is checked between
  /// steps, to stop early after a sign-out.
  Future<void> sync(String uid, {bool Function()? active}) async {
    for (final kind in SyncKind.values) {
      // Records are never removed one by one, so with fewer than this device
      // has seen, the backup was deleted: start over from what is here.
      final known = await _local.knownCount(uid, kind);
      if (known > 0 && await _remote.count(uid, kind) < known) {
        await _local.forget(uid, kind);
      }
      if (!await _pull(uid, kind, active)) return;
    }
    for (final kind in SyncKind.values) {
      if (!(active?.call() ?? true)) return;
      await push(uid, kind);
    }
  }

  /// Merges what is new in the cloud. False if stopped halfway.
  Future<bool> _pull(String uid, SyncKind kind, bool Function()? active) async {
    var cursor = await _local.cursor(uid, kind);
    final now = _local.now;
    if (cursor != null && now < cursor.reachedAt) {
      await _local.restartWait(uid, kind);
      cursor = await _local.cursor(uid, kind);
    }
    final verify = cursor != null && PullPolicy.isVerifyDue(cursor, now: now);
    final pages = _remote.fetch(
      uid,
      kind,
      cursor: verify ? cursor.verifyFrom : cursor?.pulledAt,
    );
    await for (final page in pages) {
      if (!(active?.call() ?? true)) return false;
      await mergePage(uid, kind, page);
    }
    // While a second read is still to come, its start stays as it is.
    if (cursor?.verifyFrom == null || verify) {
      await _local.pulledAll(uid, kind, before: cursor?.pulledAt);
    }
    return true;
  }

  /// Forgets what this device knows about the cloud data of [uid], so the next
  /// sync meets every record for the first time.
  Future<void> forget(String uid) async {
    for (final kind in SyncKind.values) {
      await _local.forget(uid, kind);
    }
  }

  /// Uploads local changes of [kind]. Returns whether there were any;
  /// [onStart] is called first if so.
  Future<bool> push(
    String uid,
    SyncKind kind, {
    void Function()? onStart,
  }) async {
    final records = await _local.pending(uid, kind);
    if (records.isEmpty) return false;
    onStart?.call();
    final chunks = [
      for (var i = 0; i < records.length; i += _chunk)
        records.skip(i).take(_chunk).toList(),
    ];
    Object? error;
    StackTrace? trace;
    await forEachLimited(chunks, _parallel, (chunk) async {
      if (error != null) return;
      try {
        final newer = await _remote.push(uid, kind, chunk);
        final refused = {for (final r in newer) r.id};
        await _local.markPushed(uid, kind, [
          for (final r in chunk)
            if (!refused.contains(r.id)) r,
        ]);
        await mergePage(uid, kind, RemotePage(newer));
      } on Object catch (e, s) {
        error ??= e;
        trace ??= s;
      }
    });
    if (error case final e?) Error.throwWithStackTrace(e, trace!);
    return true;
  }

  Future<void> mergePage(String uid, SyncKind kind, RemotePage page) async {
    if (page.records.isEmpty && page.cursor == null) return;
    final changed = await _local.merge(
      uid,
      kind,
      page.records,
      cursor: page.cursor,
    );
    if (changed.isNotEmpty) onMerged?.call(kind, changed);
  }

  /// Cloud changes as they happen, after [sync].
  Stream<RemotePage> watch(String uid, SyncKind kind) async* {
    yield* _remote.watch(
      uid,
      kind,
      cursor: (await _local.cursor(uid, kind))?.pulledAt,
    );
  }

  Future<void> deleteCloud(String uid) async {
    await _remote.deleteAll(uid);
    await forget(uid);
  }
}

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:pod_cast_app/features/sync/domain/remote_sync_store.dart';
import 'package:pod_cast_app/features/sync/domain/sync_records.dart';
import 'package:podcast_core/podcast_core.dart';

/// [RemoteSyncStore] over `users/{uid}/subscriptions` and
/// `users/{uid}/progress` (ARCHITECTURE 9.3).
final class FirestoreRemoteSyncStore implements RemoteSyncStore {
  FirestoreRemoteSyncStore({FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  /// Server time of the last write. Changes are read by it rather than by
  /// `updatedAt`, so one uploaded late by an offline device is not missed.
  static const _syncedAt = 'syncedAt';

  /// Writes can become visible slightly out of order, so reading starts a
  /// little before the cursor. Merging a record twice changes nothing.
  static const _overlapMs = 120000;

  static const _pageSize = 200;
  static const _deleteBatch = 400;
  static const _timeout = Duration(seconds: 30);

  CollectionReference<Map<String, Object?>> _records(
    String uid,
    SyncKind kind,
  ) => _db.collection('users').doc(uid).collection(switch (kind) {
    SyncKind.subscription => 'subscriptions',
    SyncKind.progress => 'progress',
  });

  Query<Map<String, Object?>> _since(String uid, SyncKind kind, int? cursor) {
    final query = _records(uid, kind).orderBy(_syncedAt);
    return cursor == null
        ? query
        : query.startAt([
            Timestamp.fromMillisecondsSinceEpoch(cursor - _overlapMs),
          ]);
  }

  @override
  Stream<RemotePage> fetch(String uid, SyncKind kind, {int? cursor}) async* {
    var query = _since(uid, kind, cursor).limit(_pageSize);
    while (true) {
      final page = await _guard(
        () => query
            .get(const GetOptions(source: Source.server))
            .timeout(_timeout),
      );
      if (page.docs.isEmpty) return;
      yield _page(kind, page.docs, complete: true);
      if (page.docs.length < _pageSize) return;
      query = _records(
        uid,
        kind,
      ).orderBy(_syncedAt).startAfterDocument(page.docs.last).limit(_pageSize);
    }
  }

  @override
  Stream<RemotePage> watch(String uid, SyncKind kind, {int? cursor}) =>
      _since(uid, kind, cursor)
          .snapshots()
          .map(
            (snapshot) => _page(
              kind,
              [
                for (final c in snapshot.docChanges)
                  // Removed: the backup was deleted. Local data stays.
                  if (c.type != DocumentChangeType.removed) c.doc,
              ],
              // The cache can hold only part of the changes.
              complete: !snapshot.metadata.isFromCache,
            ),
          )
          .handleError((Object e) => throw _failure(e));

  RemotePage _page(
    SyncKind kind,
    List<DocumentSnapshot<Map<String, Object?>>> docs, {
    required bool complete,
  }) {
    int? cursor;
    final records = <SyncRecord>[];
    for (final doc in docs) {
      final data = doc.data();
      if (data == null) continue;
      if (SyncRecord.fromJson(kind, data) case final record?) {
        records.add(record);
      }
      final at = data[_syncedAt];
      if (complete && at is Timestamp) {
        final ms = at.millisecondsSinceEpoch;
        if (cursor == null || ms > cursor) cursor = ms;
      }
    }
    return RemotePage(records, cursor: cursor);
  }

  /// Uses a transaction, so a version written by another device in the
  /// meantime is never overwritten by an older one. It also fails when
  /// offline, where a plain write would wait and overwrite later.
  @override
  Future<List<SyncRecord>> push(
    String uid,
    SyncKind kind,
    List<SyncRecord> records,
  ) => _guard(
    () => _db
        .runTransaction((txn) async {
          final newer = <SyncRecord>[];
          final writes =
              <DocumentReference<Map<String, Object?>>, SyncRecord>{};
          for (final record in records) {
            final ref = _records(uid, kind).doc(SyncRecord.docId(record.id));
            final data = (await txn.get(ref)).data();
            final stored = data == null
                ? null
                : SyncRecord.fromJson(kind, data);
            if (stored != null && stored.updatedAt >= record.updatedAt) {
              newer.add(stored);
            } else {
              writes[ref] = record;
            }
          }
          for (final MapEntry(key: ref, value: record) in writes.entries) {
            txn.set(ref, {
              ...record.toJson(),
              _syncedAt: FieldValue.serverTimestamp(),
            });
          }
          return newer;
        }, timeout: _timeout)
        .timeout(_timeout * 2),
  );

  @override
  Future<int> count(String uid, SyncKind kind) => _guard(() async {
    final result = await _records(uid, kind).count().get().timeout(_timeout);
    return result.count ?? 0;
  });

  @override
  Future<void> deleteAll(String uid) => _guard(() async {
    for (final kind in SyncKind.values) {
      while (true) {
        final page = await _records(uid, kind)
            .limit(_deleteBatch)
            .get(const GetOptions(source: Source.server))
            .timeout(_timeout);
        if (page.docs.isEmpty) break;
        final batch = _db.batch();
        for (final doc in page.docs) {
          batch.delete(doc.reference);
        }
        await batch.commit().timeout(_timeout);
      }
    }
  });

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on Object catch (e, s) {
      Error.throwWithStackTrace(_failure(e), s);
    }
  }

  static Failure _failure(Object e) => switch (e) {
    Failure() => e,
    TimeoutException() => NetworkFailure(e),
    FirebaseException(code: 'unavailable' || 'deadline-exceeded') =>
      NetworkFailure(e),
    FirebaseException(:final code) => UnexpectedFailure(code),
    _ => UnexpectedFailure(e),
  };
}

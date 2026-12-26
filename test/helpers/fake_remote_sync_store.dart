import 'dart:async';

import 'package:pod_cast_app/features/sync/domain/remote_sync_store.dart';
import 'package:pod_cast_app/features/sync/domain/sync_records.dart';
import 'package:podcast_core/podcast_core.dart';

/// The cloud, shared by the devices of a test.
class FakeRemoteSyncStore implements RemoteSyncStore {
  final _docs = <(String, SyncKind), Map<String, (SyncRecord, int)>>{};
  final _changes = StreamController<(String, SyncKind, SyncRecord)>.broadcast(
    sync: true,
  );
  int _serverTime = 1000000;
  bool offline = false;

  /// Thrown by every call when set.
  Failure? failure;

  /// Runs before an upload is applied.
  Future<void> Function()? beforePush;

  /// Ids of each upload, in order.
  final pushes = <List<String>>[];
  int fetches = 0;

  /// Documents read, which is what Firestore bills.
  int reads = 0;

  /// Requests of any kind.
  int calls = 0;
  int watchers = 0;

  Map<String, (SyncRecord, int)> _of(String uid, SyncKind kind) =>
      _docs[(uid, kind)] ??= {};

  SyncRecord? doc(String uid, SyncKind kind, String id) =>
      _of(uid, kind)[id]?.$1;

  ProgressRecord? progress(String uid, String id) =>
      doc(uid, SyncKind.progress, id) as ProgressRecord?;

  SubscriptionRecord? subscription(String uid, String id) =>
      doc(uid, SyncKind.subscription, id) as SubscriptionRecord?;

  /// Stores [record] as if another device wrote it.
  ///
  /// [at] is the server time, for a write that became visible late.
  void put(String uid, SyncRecord record, {int? at}) {
    final kind = switch (record) {
      SubscriptionRecord() => SyncKind.subscription,
      ProgressRecord() => SyncKind.progress,
    };
    // Through JSON, as the real store does.
    final stored = SyncRecord.fromJson(kind, record.toJson())!;
    _of(uid, kind)[record.id] = (stored, at ?? _serverTime++);
    _changes.add((uid, kind, stored));
  }

  void _check() {
    calls++;
    if (offline) throw const NetworkFailure('offline');
    if (failure case final f?) throw f;
  }

  RemotePage _since(String uid, SyncKind kind, int? cursor) {
    final rows =
        _of(uid, kind).values.where((r) => r.$2 >= (cursor ?? 0)).toList()
          ..sort((a, b) => a.$2.compareTo(b.$2));
    reads += rows.length;
    return RemotePage([
      for (final r in rows) r.$1,
    ], cursor: rows.isEmpty ? null : rows.last.$2);
  }

  @override
  Stream<RemotePage> fetch(String uid, SyncKind kind, {int? cursor}) async* {
    fetches++;
    _check();
    yield _since(uid, kind, cursor);
  }

  @override
  Stream<RemotePage> watch(String uid, SyncKind kind, {int? cursor}) {
    late final StreamController<RemotePage> out;
    StreamSubscription<void>? sub;
    out = StreamController(
      onListen: () {
        watchers++;
        out.add(_since(uid, kind, cursor));
        sub = _changes.stream.listen((c) {
          if (c.$1 == uid && c.$2 == kind) out.add(RemotePage([c.$3]));
        });
      },
      onCancel: () async {
        watchers--;
        await sub?.cancel();
        await out.close();
      },
    );
    return out.stream;
  }

  @override
  Future<List<SyncRecord>> push(
    String uid,
    SyncKind kind,
    List<SyncRecord> records,
  ) async {
    await beforePush?.call();
    _check();
    pushes.add([for (final r in records) r.id]);
    final newer = <SyncRecord>[];
    for (final r in records) {
      final stored = doc(uid, kind, r.id);
      if (stored != null && stored.updatedAt >= r.updatedAt) {
        newer.add(stored);
      } else {
        put(uid, r);
      }
    }
    return newer;
  }

  @override
  Future<int> count(String uid, SyncKind kind) async {
    _check();
    return _of(uid, kind).length;
  }

  @override
  Future<void> deleteAll(String uid) async {
    _check();
    _docs.removeWhere((key, _) => key.$1 == uid);
  }
}

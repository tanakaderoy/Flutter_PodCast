import 'dart:math' as math;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/sync/domain/sync_merge.dart';
import 'package:pod_cast_app/features/sync/domain/sync_records.dart';
import 'package:sqflite/sqflite.dart';

/// Reads and merges the synced columns of `podcasts` and `episode_state`.
///
/// `sync_base` remembers, per account, the version of each record last seen in
/// the cloud. A record whose `updated_at` differs from it still has to be
/// uploaded, however it was changed and however long ago.
final class SqfliteSyncStore {
  SqfliteSyncStore(this._db, this._bus, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final Database _db;
  final TableChangeBus _bus;
  final DateTime Function() _clock;

  static final _overlap = PullPolicy.overlap.inMilliseconds;

  /// This device's time, which cursors are aged by.
  int get now => _now;
  int get _now => _clock().millisecondsSinceEpoch;

  /// Everything of [kind] not yet in the cloud as it is here.
  Future<List<SyncRecord>> pending(String uid, SyncKind kind) async {
    final (records, stamped) = await _db.transaction((txn) async {
      final stamped = await _stampReverted(txn, uid, kind);
      final rows = await txn.rawQuery(
        'SELECT t.* FROM ${kind._table} t '
        'LEFT JOIN sync_base b '
        'ON b.uid = ? AND b.kind = ? AND b.record_id = t.${kind._key} '
        'WHERE ${kind._syncable} '
        'AND (b.updated_at IS NULL OR b.updated_at != ${kind._time}) '
        // An unfollow of a show the cloud never had is of no use there.
        'AND NOT (b.updated_at IS NULL AND ${kind._isTombstone})',
        [uid, kind.index],
      );
      return ([for (final r in rows) kind._read(r)], stamped);
    });
    if (stamped) _bus.notify({kind._table});
    return records;
  }

  /// Remembers that [records] are in the cloud as given.
  Future<void> markPushed(
    String uid,
    SyncKind kind,
    List<SyncRecord> records,
  ) async {
    final batch = _db.batch();
    for (final r in records) {
      batch.insert(
        'sync_base',
        _base(uid, kind, r.id, r.updatedAt),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  /// Merges [remote] into the local tables and returns the records that
  /// changed here. Moves the account's cursor to [cursor] in the same
  /// transaction, so nothing is skipped if the app dies halfway.
  Future<List<SyncRecord>> merge(
    String uid,
    SyncKind kind,
    List<SyncRecord> remote, {
    int? cursor,
  }) async {
    final (applied, changed) = await _db.transaction((txn) async {
      var changed = await _stampReverted(txn, uid, kind);
      final applied = <SyncRecord>[];
      for (final r in remote) {
        final local = await _local(txn, kind, r.id);
        final seen = await _seen(txn, uid, kind, r.id);
        if (local == null) {
          if (await _insert(txn, r)) applied.add(r);
        } else if (!_same(local, r, seen)) {
          switch (SyncMerge.resolve(
            local: local,
            remote: r,
            firstMeeting: seen == null,
          )) {
            case MergeOutcome.takeRemote:
              await _overwrite(txn, r);
              applied.add(r);
            case MergeOutcome.keepLocal:
              break;
            case MergeOutcome.keepLocalAsNewest:
              await _restamp(
                txn,
                kind,
                r.id,
                SyncMerge.stamp(now: _now, seen: r.updatedAt),
              );
              changed = true;
          }
        }
        // Also when the local version wins: if the cloud somehow went back to
        // an older version, this makes the newer one go up again.
        await txn.insert(
          'sync_base',
          _base(uid, kind, r.id, r.updatedAt),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      if (cursor != null) {
        await txn.rawInsert(
          'INSERT INTO sync_cursors '
          '(uid, kind, pulled_at, reached_at, verify_from) '
          'VALUES (?, ?, ?, ?, ?) '
          'ON CONFLICT(uid, kind) DO UPDATE SET '
          'pulled_at = excluded.pulled_at, reached_at = excluded.reached_at, '
          'verify_from = COALESCE(verify_from, excluded.verify_from) '
          'WHERE excluded.pulled_at > pulled_at',
          [uid, kind.index, cursor, _now, cursor - _overlap],
        );
      }
      return (applied, changed || applied.isNotEmpty);
    });
    if (changed) _bus.notify({kind._table});
    return applied;
  }

  /// Up to when cloud changes were merged; null before the first merge.
  Future<PullCursor?> cursor(String uid, SyncKind kind) async {
    final rows = await _db.query(
      'sync_cursors',
      where: 'uid = ? AND kind = ?',
      whereArgs: [uid, kind.index],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    return PullCursor(
      pulledAt: r['pulled_at']! as int,
      reachedAt: r['reached_at']! as int,
      verifyFrom: r['verify_from'] as int?,
    );
  }

  /// Records that everything from [before] (all if null) was read to the end,
  /// with nothing missing up to [before]. Only what is newer is read again.
  Future<void> pulledAll(String uid, SyncKind kind, {int? before}) async {
    final cursor = await this.cursor(uid, kind);
    if (cursor == null) return;
    final from = cursor.pulledAt - _overlap;
    await _db.update(
      'sync_cursors',
      {
        'verify_from': cursor.pulledAt == before
            ? null
            : before == null
            ? from
            : math.max(from, before),
      },
      where: 'uid = ? AND kind = ?',
      whereArgs: [uid, kind.index],
    );
  }

  /// Starts the wait before the second read anew, after the clock was set
  /// back.
  Future<void> restartWait(String uid, SyncKind kind) => _db.update(
    'sync_cursors',
    {'reached_at': _now},
    where: 'uid = ? AND kind = ?',
    whereArgs: [uid, kind.index],
  );

  /// How many records are known to be in the cloud.
  Future<int> knownCount(String uid, SyncKind kind) async {
    final rows = await _db.rawQuery(
      'SELECT COUNT(*) AS n FROM sync_base WHERE uid = ? AND kind = ?',
      [uid, kind.index],
    );
    return rows.first['n']! as int;
  }

  /// Forgets what is in the cloud, so the next sync merges everything anew.
  /// Subscriptions and progress are not touched.
  Future<void> forget(String uid, SyncKind kind) =>
      _db.transaction((txn) async {
        for (final table in ['sync_base', 'sync_cursors']) {
          await txn.delete(
            table,
            where: 'uid = ? AND kind = ?',
            whereArgs: [uid, kind.index],
          );
        }
      });

  // ---- internals ------------------------------------------------------------

  /// A record changed here after its cloud version was seen can carry an older
  /// time: undo puts the old row back, and clocks differ between devices. It
  /// is stamped as the newest version. Returns whether anything changed.
  Future<bool> _stampReverted(
    Transaction txn,
    String uid,
    SyncKind kind,
  ) async {
    final reverted = await txn.rawQuery(
      'SELECT t.${kind._key} AS id, b.updated_at AS seen '
      'FROM sync_base b JOIN ${kind._table} t ON t.${kind._key} = b.record_id '
      'WHERE b.uid = ? AND b.kind = ? AND ${kind._syncable} '
      'AND ${kind._time} < b.updated_at',
      [uid, kind.index],
    );
    for (final r in reverted) {
      await _restamp(
        txn,
        kind,
        r['id']! as String,
        SyncMerge.stamp(now: _now, seen: r['seen']! as int),
      );
    }
    if (kind != SyncKind.progress) return reverted.isNotEmpty;

    // Undoing the first mark of an episode removes its row.
    final removed = await txn.rawQuery(
      'SELECT b.record_id AS id, b.updated_at AS seen, e.feed_url AS feed_url '
      'FROM sync_base b JOIN episodes e ON e.id = b.record_id '
      'LEFT JOIN episode_state s ON s.episode_id = b.record_id '
      'WHERE b.uid = ? AND b.kind = ? AND s.episode_id IS NULL',
      [uid, kind.index],
    );
    for (final r in removed) {
      await txn.insert('episode_state', {
        'episode_id': r['id'],
        'feed_url': r['feed_url'],
        'updated_at': SyncMerge.stamp(now: _now, seen: r['seen']! as int),
      });
    }
    return reverted.isNotEmpty || removed.isNotEmpty;
  }

  Future<void> _restamp(Transaction txn, SyncKind kind, String id, int time) =>
      txn.update(
        kind._table,
        {kind._timeColumn: time},
        where: '${kind._key} = ?',
        whereArgs: [id],
      );

  Future<SyncRecord?> _local(Transaction txn, SyncKind kind, String id) async {
    final rows = await txn.rawQuery(
      'SELECT t.* FROM ${kind._table} t '
      'WHERE t.${kind._key} = ? AND ${kind._syncable}',
      [id],
    );
    return rows.isEmpty ? null : kind._read(rows.first);
  }

  Future<int?> _seen(
    Transaction txn,
    String uid,
    SyncKind kind,
    String id,
  ) async {
    final rows = await txn.query(
      'sync_base',
      where: 'uid = ? AND kind = ? AND record_id = ?',
      whereArgs: [uid, kind.index, id],
    );
    return rows.isEmpty ? null : rows.first['updated_at'] as int?;
  }

  /// Whether this device already has [remote], so there is nothing to do.
  static bool _same(SyncRecord local, SyncRecord remote, int? seen) =>
      local.updatedAt == remote.updatedAt &&
      (seen == remote.updatedAt || mapEquals(local.toJson(), remote.toJson()));

  /// Stores a record this device does not have. False if nothing changed.
  Future<bool> _insert(Transaction txn, SyncRecord record) async {
    if (record is SubscriptionRecord) {
      // Nothing to unfollow.
      if (!record.subscribed) return false;
      await txn.insert('podcasts', {
        'feed_url': record.feedUrl,
        'title': record.title,
        'artwork_url': record.artworkUrl,
        'itunes_id': record.itunesId,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await _overwrite(txn, record);
    return true;
  }

  Future<void> _overwrite(Transaction txn, SyncRecord record) async {
    switch (record) {
      case SubscriptionRecord():
        await txn.update(
          'podcasts',
          {
            'subscribed': record.subscribed ? 1 : 0,
            if (record.subscribed)
              'subscribed_at': record.subscribedAt ?? record.updatedAt,
            'subscription_updated_at': record.updatedAt,
          },
          where: 'feed_url = ?',
          whereArgs: [record.feedUrl],
        );
      case ProgressRecord():
        await txn.insert('episode_state', {
          'episode_id': record.episodeId,
          'feed_url': record.feedUrl,
          'position_ms': record.positionMs,
          'duration_ms': record.durationMs,
          'played': record.played ? 1 : 0,
          'last_played_at': record.lastPlayedAt,
          'updated_at': record.updatedAt,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Map<String, Object?> _base(String uid, SyncKind kind, String id, int time) =>
      {'uid': uid, 'kind': kind.index, 'record_id': id, 'updated_at': time};
}

/// Where each kind lives; `t` is its table in queries.
extension on SyncKind {
  String get _table => switch (this) {
    SyncKind.subscription => 'podcasts',
    SyncKind.progress => 'episode_state',
  };

  String get _key => switch (this) {
    SyncKind.subscription => 'feed_url',
    SyncKind.progress => 'episode_id',
  };

  String get _timeColumn => switch (this) {
    SyncKind.subscription => 'subscription_updated_at',
    SyncKind.progress => 'updated_at',
  };

  String get _time => switch (this) {
    SyncKind.subscription =>
      'COALESCE(t.subscription_updated_at, t.subscribed_at, 0)',
    SyncKind.progress => 't.updated_at',
  };

  String get _isTombstone => switch (this) {
    SyncKind.subscription => 't.subscribed = 0',
    SyncKind.progress => '0',
  };

  /// Shows that were only looked at are not synced.
  String get _syncable => switch (this) {
    SyncKind.subscription =>
      '(t.subscribed = 1 OR t.subscription_updated_at IS NOT NULL)',
    SyncKind.progress => '1',
  };

  SyncRecord _read(Map<String, Object?> r) => switch (this) {
    SyncKind.subscription => SubscriptionRecord(
      feedUrl: r['feed_url']! as String,
      title: r['title']! as String,
      subscribed: r['subscribed'] == 1,
      subscribedAt: r['subscribed_at'] as int?,
      artworkUrl: r['artwork_url'] as String?,
      itunesId: r['itunes_id'] as int?,
      updatedAt:
          r['subscription_updated_at'] as int? ??
          r['subscribed_at'] as int? ??
          0,
    ),
    SyncKind.progress => ProgressRecord(
      episodeId: r['episode_id']! as String,
      feedUrl: r['feed_url']! as String,
      positionMs: r['position_ms'] as int? ?? 0,
      durationMs: r['duration_ms'] as int?,
      played: r['played'] == 1,
      lastPlayedAt: r['last_played_at'] as int?,
      updatedAt: r['updated_at']! as int,
    ),
  };
}

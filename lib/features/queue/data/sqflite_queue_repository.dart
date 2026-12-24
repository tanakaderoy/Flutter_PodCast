import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_mappers.dart';
import 'package:pod_cast_app/features/queue/domain/queue_repository.dart';
import 'package:sqflite/sqflite.dart';

/// [QueueRepository] over the `queue_entries` table.
final class SqfliteQueueRepository implements QueueRepository {
  SqfliteQueueRepository(this._db, this._bus, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final Database _db;
  final TableChangeBus _bus;
  final DateTime Function() _clock;

  static const _table = 'queue_entries';
  static const _order = 'sort_key ASC, added_at ASC, episode_id ASC';

  @override
  Stream<List<QueuedEpisode>> watch() => _bus.watch(const {
    _table,
    'episodes',
    'episode_state',
    'podcasts',
  }, items);

  @override
  Future<List<QueuedEpisode>> items() async {
    final rows = await _db.rawQuery(
      'SELECT e.*, s.position_ms AS s_position_ms, '
      's.duration_ms AS s_duration_ms, s.played AS s_played, '
      's.last_played_at AS s_last_played_at, s.updated_at AS s_updated_at '
      'FROM $_table q '
      'JOIN episodes e ON e.id = q.episode_id '
      'LEFT JOIN episode_state s ON s.episode_id = e.id '
      'ORDER BY q.sort_key ASC, q.added_at ASC, q.episode_id ASC',
    );
    if (rows.isEmpty) return const [];
    final feeds = {for (final r in rows) r['feed_url']! as String}.toList();
    final podcasts = {
      for (final r in await _db.query(
        'podcasts',
        where: 'feed_url IN (${List.filled(feeds.length, '?').join(', ')})',
        whereArgs: feeds,
      ))
        r['feed_url']! as String: PodcastMappers.podcast(r),
    };
    return [
      for (final r in rows)
        QueuedEpisode(
          PodcastMappers.episode(r),
          podcast: podcasts[r['feed_url']],
          state: PodcastMappers.joinedState(r),
        ),
    ];
  }

  @override
  Future<void> playNext(String episodeId) => _insert(episodeId, first: true);

  @override
  Future<void> addLast(String episodeId) => _insert(episodeId, first: false);

  Future<void> _insert(String episodeId, {required bool first}) async {
    await _db.transaction((txn) async {
      final edge = await txn.rawQuery(
        'SELECT ${first ? 'MIN' : 'MAX'}(sort_key) AS k FROM $_table '
        'WHERE episode_id != ?',
        [episodeId],
      );
      final k = (edge.first['k'] as num?)?.toDouble();
      await txn.insert(_table, {
        'episode_id': episodeId,
        'sort_key': k == null ? 0.0 : k + (first ? -1 : 1),
        'added_at': _clock().millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
    _bus.notify({_table});
  }

  @override
  Future<QueueSlot?> remove(String episodeId) async {
    final slot = await _db.transaction((txn) async {
      final rows = await txn.query(_table, orderBy: _order);
      final order = _ids(rows);
      final at = order.indexOf(episodeId);
      if (at < 0) return null;
      await txn.delete(_table, where: 'episode_id = ?', whereArgs: [episodeId]);
      return _slot(rows[at], order);
    });
    if (slot != null) _bus.notify({_table});
    return slot;
  }

  @override
  Future<void> reorder(List<String> episodeIds) async {
    await _db.transaction((txn) async {
      final current = _ids(await txn.query(_table, orderBy: _order));
      final queued = current.toSet();
      final moved = [
        for (final id in episodeIds)
          if (queued.contains(id)) id,
      ];
      final listed = moved.toSet();
      // The listed episodes fill the places they had, in their new order.
      var next = 0;
      await _number(txn, [
        for (final id in current) listed.contains(id) ? moved[next++] : id,
      ]);
    });
    _bus.notify({_table});
  }

  @override
  Future<List<QueueSlot>> clear() async {
    final slots = await _db.transaction((txn) async {
      final rows = await txn.query(_table, orderBy: _order);
      await txn.delete(_table);
      final order = _ids(rows);
      return [for (final r in rows) _slot(r, order)];
    });
    if (slots.isNotEmpty) _bus.notify({_table});
    return slots;
  }

  @override
  Future<void> restore(List<QueueSlot> slots) async {
    if (slots.isEmpty) return;
    await _db.transaction((txn) async {
      final current = _ids(await txn.query(_table, orderBy: _order));
      for (final s in slots) {
        // Skips episodes queued again meanwhile, or gone from the library.
        await txn.rawInsert(
          'INSERT OR IGNORE INTO $_table (episode_id, sort_key, added_at) '
          'SELECT ?, 0, ? WHERE EXISTS '
          '(SELECT 1 FROM episodes WHERE id = ?)',
          [s.episodeId, s.addedAt, s.episodeId],
        );
      }
      await _number(txn, restoredOrder(current, slots));
    });
    _bus.notify({_table});
  }

  static Future<void> _number(Transaction txn, List<String> order) async {
    for (var i = 0; i < order.length; i++) {
      await txn.update(
        _table,
        {'sort_key': i.toDouble()},
        where: 'episode_id = ?',
        whereArgs: [order[i]],
      );
    }
  }

  static List<String> _ids(List<Map<String, Object?>> rows) => [
    for (final r in rows) r['episode_id']! as String,
  ];

  static QueueSlot _slot(Map<String, Object?> r, List<String> order) => (
    episodeId: r['episode_id']! as String,
    order: order,
    addedAt: r['added_at']! as int,
  );
}

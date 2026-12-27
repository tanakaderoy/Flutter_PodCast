import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/player/domain/playback_speed.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite/sqflite.dart';

/// [ShowSpeedStore] over the `podcast_speeds` table.
final class SqfliteShowSpeedStore implements ShowSpeedStore {
  SqfliteShowSpeedStore(this._db, this._bus);

  final Database _db;
  final TableChangeBus _bus;

  static const _table = 'podcast_speeds';

  @override
  Future<double?> load(String feedUrl) async {
    final rows = await _db.query(
      _table,
      columns: ['speed'],
      where: 'feed_url = ?',
      whereArgs: [SafeUrl.canonicalFeedUrl(feedUrl)],
    );
    return (rows.firstOrNull?['speed'] as num?)?.toDouble();
  }

  @override
  Stream<double?> watch(String feedUrl) =>
      _bus.watch(const {_table}, () => load(feedUrl));

  @override
  Future<void> save(String feedUrl, double? speed) async {
    final key = SafeUrl.canonicalFeedUrl(feedUrl);
    if (speed == null) {
      await _db.delete(_table, where: 'feed_url = ?', whereArgs: [key]);
    } else {
      await _db.insert(_table, {
        'feed_url': key,
        'speed': speed,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    _bus.notify(const {_table});
  }
}

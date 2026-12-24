import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/player/domain/progress_store.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_mappers.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite/sqflite.dart';

/// [ProgressStore] over the `episode_state` table.
final class SqfliteProgressStore implements ProgressStore {
  SqfliteProgressStore(this._db, this._bus);

  final Database _db;
  final TableChangeBus _bus;

  @override
  Future<EpisodeState?> load(String episodeId) async {
    final rows = await _db.query(
      'episode_state',
      where: 'episode_id = ?',
      whereArgs: [episodeId],
    );
    return rows.isEmpty ? null : PodcastMappers.state(rows.first);
  }

  @override
  Future<void> save(EpisodeState state) async {
    await _db.insert(
      'episode_state',
      PodcastMappers.stateRow(state),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    _bus.notify({'episode_state'});
  }

  @override
  Future<(Episode, Podcast?, EpisodeState)?> lastPlayed() async {
    final rows = await _db.rawQuery(
      'SELECT s.* FROM episode_state s '
      'JOIN episodes e ON e.id = s.episode_id '
      'WHERE s.last_played_at IS NOT NULL '
      'ORDER BY s.last_played_at DESC LIMIT 1',
    );
    if (rows.isEmpty) return null;
    final state = PodcastMappers.state(rows.first);
    final ep = await _db.query(
      'episodes',
      where: 'id = ?',
      whereArgs: [state.episodeId],
    );
    final pod = await _db.query(
      'podcasts',
      where: 'feed_url = ?',
      whereArgs: [state.feedUrl],
    );
    return (
      PodcastMappers.episode(ep.first),
      pod.isEmpty ? null : PodcastMappers.podcast(pod.first),
      state,
    );
  }
}

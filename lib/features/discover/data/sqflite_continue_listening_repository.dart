import 'package:flutter/foundation.dart' show listEquals;
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/discover/domain/continue_listening_repository.dart';
import 'package:pod_cast_app/features/player/domain/progress_policy.dart';
import 'package:sqflite/sqflite.dart';

/// [ContinueListeningRepository] over `episode_state`.
final class SqfliteContinueListeningRepository
    implements ContinueListeningRepository {
  SqfliteContinueListeningRepository(this._db, this._bus);

  final Database _db;
  final TableChangeBus _bus;

  @override
  Stream<List<InProgressEpisode>> watchInProgress({
    int limit = 10,
    String? loadedEpisodeId,
  }) => _bus
      .watch(const {'episode_state', 'episodes', 'podcasts'}, () async {
        // Positions under minResume start from the beginning when played, so
        // there is nothing to continue.
        final rows = await _db.rawQuery(
          '''
SELECT e.id, e.title, e.artwork_url, e.duration_ms,
       p.title AS show_title, p.artwork_url AS show_artwork_url,
       s.position_ms, s.duration_ms AS saved_duration_ms
FROM episode_state s
JOIN episodes e ON e.id = s.episode_id
LEFT JOIN podcasts p ON p.feed_url = e.feed_url
WHERE s.played = 0 AND (s.position_ms >= ? OR e.id = ?)
ORDER BY s.last_played_at DESC, s.updated_at DESC, e.id
LIMIT ?
''',
          [ProgressPolicy.minResume.inMilliseconds, loadedEpisodeId, limit],
        );
        return [for (final r in rows) _item(r)];
      })
      .distinct(listEquals);

  static InProgressEpisode _item(Map<String, Object?> r) {
    // The player's measured length beats the one the feed claims.
    final durationMs = (r['saved_duration_ms'] ?? r['duration_ms']) as int?;
    return (
      episodeId: r['id']! as String,
      title: r['title']! as String,
      showTitle: r['show_title'] as String? ?? '',
      artworkUrl: (r['artwork_url'] ?? r['show_artwork_url']) as String?,
      position: Duration(milliseconds: r['position_ms']! as int),
      duration: durationMs == null ? null : Duration(milliseconds: durationMs),
    );
  }
}

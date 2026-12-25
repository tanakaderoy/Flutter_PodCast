import 'package:flutter/foundation.dart' show listEquals;
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_mappers.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite/sqflite.dart';

/// [InboxRepository] over `episodes`, `podcasts` and `episode_state`.
final class SqfliteInboxRepository implements InboxRepository {
  SqfliteInboxRepository(this._db, this._bus, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final Database _db;
  final TableChangeBus _bus;
  final DateTime Function() _clock;

  @override
  Stream<List<InboxItem>> watch({required int limit}) => _bus
      .watch(const {'podcasts', 'episodes', 'episode_state'}, () async {
        // No content_html: show notes are large and the list has no use
        // for them.
        final rows = await _db.rawQuery(
          '''
SELECT e.id, e.feed_url, e.guid, e.title, e.description, e.audio_url,
       e.mime_type, e.length_bytes, e.duration_ms, e.published_at,
       e.artwork_url, e.season, e.episode_number, e.link, e.chapters_url,
       e.transcripts,
       p.title AS p_title, p.artwork_url AS p_artwork_url,
       s.position_ms AS s_position_ms, s.duration_ms AS s_duration_ms,
       s.played AS s_played, s.last_played_at AS s_last_played_at,
       s.updated_at AS s_updated_at
FROM episodes e
JOIN podcasts p ON p.feed_url = e.feed_url
LEFT JOIN episode_state s ON s.episode_id = e.id
WHERE p.subscribed = 1
ORDER BY e.published_at DESC, e.rowid ASC
LIMIT ?
''',
          [limit],
        );
        return [
          for (final r in rows)
            InboxItem(
              EpisodeWithState(
                PodcastMappers.episode(r),
                PodcastMappers.joinedState(r),
              ),
              podcastTitle: r['p_title']! as String,
              artworkUrl:
                  r['p_artwork_url'] as String? ?? r['artwork_url'] as String?,
            ),
        ];
      })
      // Progress of other shows re-runs the query without changing the list.
      .distinct(listEquals);

  @override
  Future<FeedMark> mark(String feedUrl) async {
    final rows = await _db.rawQuery(
      'SELECT p.last_refreshed_at AS refreshed, '
      '(SELECT MAX(published_at) FROM episodes e '
      'WHERE e.feed_url = p.feed_url) AS newest '
      'FROM podcasts p WHERE p.feed_url = ?',
      [SafeUrl.canonicalFeedUrl(feedUrl)],
    );
    final newest = rows.isEmpty ? null : rows.first['newest'] as int?;
    return (
      fetched: rows.isNotEmpty && rows.first['refreshed'] != null,
      newest: newest == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(newest, isUtc: true),
    );
  }

  @override
  Future<List<NewEpisode>> addedSince(
    String feedUrl, {
    required DateTime since,
    DateTime? publishedAfter,
  }) async {
    final rows = await _db.rawQuery(
      'SELECT e.id, e.title, p.title AS p_title '
      'FROM episodes e JOIN podcasts p ON p.feed_url = e.feed_url '
      'WHERE e.feed_url = ? AND e.first_seen_at >= ? AND e.published_at > ? '
      'ORDER BY e.published_at DESC',
      [
        SafeUrl.canonicalFeedUrl(feedUrl),
        since.millisecondsSinceEpoch,
        publishedAfter?.millisecondsSinceEpoch ?? 0,
      ],
    );
    return [
      for (final r in rows)
        NewEpisode(
          id: r['id']! as String,
          title: r['title']! as String,
          podcastTitle: r['p_title']! as String,
        ),
    ];
  }

  @override
  Future<EpisodeState?> markPlayed(Episode episode) async {
    final previous = await _db.transaction((txn) async {
      final rows = await txn.query(
        'episode_state',
        where: 'episode_id = ?',
        whereArgs: [episode.id],
      );
      final old = rows.isEmpty ? null : PodcastMappers.state(rows.first);
      await txn.insert(
        'episode_state',
        PodcastMappers.stateRow(
          EpisodeState(
            episodeId: episode.id,
            feedUrl: episode.feedUrl,
            position: Duration.zero,
            duration: old?.duration ?? episode.duration,
            played: true,
            // Kept as it was: marking is not listening.
            lastPlayedAt: old?.lastPlayedAt,
            updatedAt: _clock().toUtc(),
          ),
        ),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return old;
    });
    _bus.notify({'episode_state'});
    return previous;
  }

  @override
  Future<void> restoreState(String episodeId, EpisodeState? previous) async {
    if (previous == null) {
      await _db.delete(
        'episode_state',
        where: 'episode_id = ?',
        whereArgs: [episodeId],
      );
    } else {
      await _db.insert(
        'episode_state',
        PodcastMappers.stateRow(previous),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    _bus.notify({'episode_state'});
  }
}

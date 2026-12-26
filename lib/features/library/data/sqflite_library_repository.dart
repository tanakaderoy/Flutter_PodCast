import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/library/domain/library_repository.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_mappers.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite/sqflite.dart';

/// [LibraryRepository] over the `podcasts` table.
final class SqfliteLibraryRepository implements LibraryRepository {
  SqfliteLibraryRepository(this._db, this._bus, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final Database _db;
  final TableChangeBus _bus;
  final DateTime Function() _clock;

  @override
  Stream<List<Podcast>> watchSubscriptions() =>
      _bus.watch({'podcasts'}, subscriptions);

  @override
  Stream<List<Podcast>> watchLibraryShows(LibrarySort sort) => _bus
      .watch(const {'podcasts', 'episodes', 'episode_state'}, () async {
        final String sql;
        switch (sort) {
          case LibrarySort.recentlyUpdated:
            sql = '''
SELECT p.*
FROM podcasts p
LEFT JOIN (
  SELECT feed_url, MAX(published_at) AS latest_ep
  FROM episodes
  GROUP BY feed_url
) ep ON ep.feed_url = p.feed_url
WHERE p.subscribed = 1
ORDER BY MAX(COALESCE(ep.latest_ep, 0), COALESCE(p.subscribed_at, 0)) DESC,
         p.title COLLATE NOCASE ASC,
         p.feed_url ASC
''';
          case LibrarySort.titleAZ:
            sql = '''
SELECT * FROM podcasts
WHERE subscribed = 1
ORDER BY title COLLATE NOCASE ASC, feed_url ASC
''';
          case LibrarySort.recentlyPlayed:
            sql = '''
SELECT p.*
FROM podcasts p
LEFT JOIN (
  SELECT feed_url, MAX(last_played_at) AS last_played_at
  FROM episode_state
  GROUP BY feed_url
) es ON es.feed_url = p.feed_url
WHERE p.subscribed = 1
ORDER BY MAX(COALESCE(es.last_played_at, 0), COALESCE(p.subscribed_at, 0)) DESC,
         p.title COLLATE NOCASE ASC,
         p.feed_url ASC
''';
        }
        final rows = await _db.rawQuery(sql);
        return rows.map(PodcastMappers.podcast).toList();
      })
      .distinct(listEquals);

  @override
  Future<List<Podcast>> subscriptions() async {
    final rows = await _db.query(
      'podcasts',
      where: 'subscribed = 1',
      orderBy: 'subscribed_at DESC, title COLLATE NOCASE',
    );
    return rows.map(PodcastMappers.podcast).toList();
  }

  @override
  Stream<List<Podcast>> watchRecentShows({int limit = 12}) => _bus
      .watch(const {'podcasts', 'episode_state'}, () async {
        final rows = await _db.rawQuery(
          '''
SELECT p.*
FROM podcasts p
LEFT JOIN (
  SELECT feed_url, MAX(last_played_at) AS last_played_at
  FROM episode_state
  GROUP BY feed_url
) es ON es.feed_url = p.feed_url
WHERE p.subscribed = 1
ORDER BY MAX(COALESCE(p.subscribed_at, 0), COALESCE(es.last_played_at, 0)) DESC,
         p.title COLLATE NOCASE ASC,
         p.feed_url ASC
LIMIT ?
''',
          [limit],
        );
        return rows.map(PodcastMappers.podcast).toList();
      })
      .distinct(listEquals);

  @override
  Stream<Map<String, int>> watchUnplayedCounts() => _bus
      .watch(const {'podcasts', 'episodes', 'episode_state'}, () async {
        final rows = await _db.rawQuery('''
SELECT p.feed_url AS feed_url, COUNT(*) AS unplayed
FROM podcasts p
JOIN episodes e ON e.feed_url = p.feed_url
  AND e.published_at >= COALESCE(
    (SELECT MAX(latest.published_at)
     FROM episodes latest
     WHERE latest.feed_url = p.feed_url
       AND latest.published_at <= p.subscribed_at),
    p.subscribed_at
  )
LEFT JOIN episode_state s ON s.episode_id = e.id
WHERE p.subscribed = 1 AND COALESCE(s.played, 0) = 0
GROUP BY p.feed_url
''');
        return {
          for (final r in rows) r['feed_url']! as String: r['unplayed']! as int,
        };
      })
      // Progress ticks re-run the query without changing the counts.
      .distinct(mapEquals);

  @override
  Stream<bool> watchIsSubscribed(String feedUrl) {
    final key = SafeUrl.canonicalFeedUrl(feedUrl);
    return _bus.watch({'podcasts'}, () async {
      final rows = await _db.query(
        'podcasts',
        columns: ['subscribed'],
        where: 'feed_url = ?',
        whereArgs: [key],
      );
      return rows.isNotEmpty && rows.first['subscribed'] == 1;
    });
  }

  @override
  Future<void> subscribe(Podcast podcast) async {
    final key = SafeUrl.canonicalFeedUrl(podcast.feedUrl);
    final normalized = key == podcast.feedUrl
        ? podcast
        : podcast.copyWith(feedUrl: key);
    final now = _clock().millisecondsSinceEpoch;
    await _db.transaction((txn) async {
      await txn.insert(
        'podcasts',
        PodcastMappers.podcastRow(normalized),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      await txn.update(
        'podcasts',
        {'subscribed': 1, 'subscribed_at': now, 'subscription_updated_at': now},
        where: 'feed_url = ?',
        whereArgs: [key],
      );
    });
    _bus.notify({'podcasts'});
  }

  @override
  Future<void> unsubscribe(String feedUrl) async {
    final key = SafeUrl.canonicalFeedUrl(feedUrl);
    await _db.update(
      'podcasts',
      {
        'subscribed': 0,
        'subscription_updated_at': _clock().millisecondsSinceEpoch,
      },
      where: 'feed_url = ?',
      whereArgs: [key],
    );
    _bus.notify({'podcasts'});
  }

  @override
  Stream<List<HistoryEntry>> watchHistory({int limit = 200}) => _bus
      .watch(const {'podcasts', 'episodes', 'episode_state'}, () async {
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
FROM episode_state s
JOIN episodes e ON e.id = s.episode_id
LEFT JOIN podcasts p ON p.feed_url = e.feed_url
WHERE s.last_played_at IS NOT NULL
ORDER BY s.last_played_at DESC, e.id ASC
LIMIT ?
''',
          [limit],
        );
        return [
          for (final r in rows)
            HistoryEntry(
              entry: EpisodeWithState(
                PodcastMappers.episode(r),
                PodcastMappers.joinedState(r),
              ),
              podcastTitle: r['p_title'] as String? ?? '',
              artworkUrl:
                  r['artwork_url'] as String? ?? r['p_artwork_url'] as String?,
              playedAt: DateTime.fromMillisecondsSinceEpoch(
                r['s_last_played_at']! as int,
                isUtc: true,
              ),
            ),
        ];
      })
      .distinct(listEquals);

  @override
  Future<void> clearHistory({String? exceptEpisodeId}) async {
    final cleared = [
      'last_played_at IS NOT NULL',
      if (exceptEpisodeId != null) 'episode_id != ?',
    ].join(' AND ');
    final args = [?exceptEpisodeId];
    await _db.transaction((txn) async {
      // An episode with no last play counts as new in the Inbox, so the new
      // ones (inbox_state 1) become seen (0) before the times are removed.
      await txn.rawUpdate(
        'UPDATE episodes SET inbox_state = 0 WHERE inbox_state = 1 AND id IN '
        '(SELECT episode_id FROM episode_state WHERE $cleared)',
        args,
      );
      // One past the old version rather than now: the change is uploaded, but
      // newer listening on another device still wins.
      await txn.rawUpdate(
        'UPDATE episode_state '
        'SET last_played_at = NULL, updated_at = updated_at + 1 '
        'WHERE $cleared',
        args,
      );
    });
    _bus.notify({'episode_state', 'episodes'});
  }
}

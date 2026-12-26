import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_mappers.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite/sqflite.dart';

/// Values of `episodes.inbox_state`.
const _seen = 0, _new = 1, _archived = 2;

/// [InboxRepository] over `episodes`, `podcasts` and `episode_state`.
final class SqfliteInboxRepository implements InboxRepository {
  SqfliteInboxRepository(this._db, this._bus, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final Database _db;
  final TableChangeBus _bus;
  final DateTime Function() _clock;

  @override
  Stream<List<InboxItem>> watch({
    required int limit,
    InboxFilter filter = InboxFilter.all,
  }) {
    final downloaded = filter == InboxFilter.downloaded;
    final join = downloaded
        ? 'JOIN downloads d ON d.episode_id = e.id '
              'AND d.status = ${DownloadStatus.complete.index}'
        : '';
    final where = filter == InboxFilter.unplayed
        ? 'AND IFNULL(s.played, 0) = 0'
        : '';
    final tables = {
      'podcasts',
      'episodes',
      'episode_state',
      if (downloaded) 'downloads',
    };
    return _bus
        .watch(tables, () async {
          // No content_html: show notes are large and the list has no use
          // for them.
          final rows = await _db.rawQuery(
            '''
SELECT e.id, e.feed_url, e.guid, e.title, e.description, e.audio_url,
       e.mime_type, e.length_bytes, e.duration_ms, e.published_at,
       e.artwork_url, e.season, e.episode_number, e.link, e.chapters_url,
       e.transcripts, e.inbox_state,
       p.title AS p_title, p.artwork_url AS p_artwork_url,
       s.position_ms AS s_position_ms, s.duration_ms AS s_duration_ms,
       s.played AS s_played, s.last_played_at AS s_last_played_at,
       s.updated_at AS s_updated_at
FROM episodes e
JOIN podcasts p ON p.feed_url = e.feed_url
LEFT JOIN episode_state s ON s.episode_id = e.id
$join
WHERE p.subscribed = 1 AND e.inbox_state != $_archived $where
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
                    r['p_artwork_url'] as String? ??
                    r['artwork_url'] as String?,
                isNew:
                    r['inbox_state'] == _new &&
                    r['s_played'] != 1 &&
                    r['s_last_played_at'] == null,
              ),
          ];
        })
        // Progress of other shows re-runs the query without changing the list.
        .distinct(listEquals);
  }

  @override
  Stream<int> watchNewCount() =>
      _bus.watch(const {'podcasts', 'episodes', 'episode_state'}, () async {
        final rows = await _db.rawQuery('''
SELECT COUNT(*) AS n
FROM episodes e
JOIN podcasts p ON p.feed_url = e.feed_url
LEFT JOIN episode_state s ON s.episode_id = e.id
WHERE p.subscribed = 1 AND e.inbox_state = $_new
  AND IFNULL(s.played, 0) = 0 AND s.last_played_at IS NULL
''');
        return rows.first['n']! as int;
      }).distinct();

  @override
  Future<void> markNew(Iterable<String> episodeIds) async {
    final ids = episodeIds.toList();
    if (ids.isEmpty) return;
    final batch = _db.batch();
    for (final id in ids) {
      batch.update(
        'episodes',
        {'inbox_state': _new},
        where: 'id = ? AND inbox_state = ?',
        whereArgs: [id, _seen],
      );
    }
    await batch.commit(noResult: true);
    _bus.notify({'episodes'});
  }

  @override
  Future<List<String>> markAllSeen() async {
    final ids = await _db.transaction((txn) async {
      final rows = await txn.query(
        'episodes',
        columns: ['id'],
        where: 'inbox_state = ?',
        whereArgs: [_new],
      );
      await txn.update(
        'episodes',
        {'inbox_state': _seen},
        where: 'inbox_state = ?',
        whereArgs: [_new],
      );
      return [for (final r in rows) r['id']! as String];
    });
    _bus.notify({'episodes'});
    return ids;
  }

  @override
  Future<int> archive(String episodeId) async {
    final previous = await _db.transaction((txn) async {
      final rows = await txn.query(
        'episodes',
        columns: ['inbox_state'],
        where: 'id = ?',
        whereArgs: [episodeId],
      );
      await _setInboxState(txn, episodeId, _archived);
      return rows.isEmpty ? _seen : rows.first['inbox_state']! as int;
    });
    _bus.notify({'episodes'});
    return previous;
  }

  @override
  Future<void> unarchive(String episodeId, int previous) async {
    await _setInboxState(_db, episodeId, previous);
    _bus.notify({'episodes'});
  }

  Future<void> _setInboxState(DatabaseExecutor db, String id, int value) =>
      db.update(
        'episodes',
        {'inbox_state': value},
        where: 'id = ?',
        whereArgs: [id],
      );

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
  Future<MarkUndo> markPlayed(Episode episode) => _mark(episode, played: true);

  @override
  Future<MarkUndo> markUnplayed(Episode episode) =>
      _mark(episode, played: false);

  Future<MarkUndo> _mark(Episode episode, {required bool played}) async {
    final mark = await _db.transaction((txn) async {
      final old = await _state(txn, episode.id);
      final written = _marked(
        episode.id,
        episode.feedUrl,
        old,
        episode.duration,
        played,
      );
      await _putState(txn, written);
      return (previous: old, written: written);
    });
    _bus.notify({'episode_state'});
    return mark;
  }

  @override
  Future<Map<String, MarkUndo>> markOlderPlayed(
    Episode episode, {
    String? exceptId,
  }) async {
    final published = episode.publishedAt;
    if (published == null) return const {};
    final previous = await _db.transaction((txn) async {
      final rows = await txn.rawQuery(
        '''
SELECT e.id, e.feed_url, e.duration_ms,
       s.position_ms AS s_position_ms, s.duration_ms AS s_duration_ms,
       s.played AS s_played, s.last_played_at AS s_last_played_at,
       s.updated_at AS s_updated_at
FROM episodes e
LEFT JOIN episode_state s ON s.episode_id = e.id
WHERE e.feed_url = ? AND e.published_at < ? AND e.id != ?
  AND IFNULL(s.played, 0) = 0
''',
        [episode.feedUrl, published.millisecondsSinceEpoch, exceptId ?? ''],
      );
      final marks = <String, MarkUndo>{};
      for (final r in rows) {
        final id = r['id']! as String;
        final state = PodcastMappers.joinedState(r);
        final ms = r['duration_ms'] as int?;
        final written = _marked(
          id,
          episode.feedUrl,
          state,
          ms == null ? null : Duration(milliseconds: ms),
          true,
        );
        await _putState(txn, written);
        marks[id] = (previous: state, written: written);
      }
      return marks;
    });
    if (previous.isNotEmpty) _bus.notify({'episode_state'});
    return previous;
  }

  @override
  Future<Map<String, MarkUndo>> markAllPlayed(
    String feedUrl, {
    String? exceptId,
  }) async {
    final key = SafeUrl.canonicalFeedUrl(feedUrl);
    final previous = await _db.transaction((txn) async {
      final rows = await txn.rawQuery(
        '''
SELECT e.id, e.feed_url, e.duration_ms,
       s.position_ms AS s_position_ms, s.duration_ms AS s_duration_ms,
       s.played AS s_played, s.last_played_at AS s_last_played_at,
       s.updated_at AS s_updated_at
FROM episodes e
LEFT JOIN episode_state s ON s.episode_id = e.id
WHERE e.feed_url = ? AND e.id != ?
  AND IFNULL(s.played, 0) = 0
''',
        [key, exceptId ?? ''],
      );
      final marks = <String, MarkUndo>{};
      for (final r in rows) {
        final id = r['id']! as String;
        final state = PodcastMappers.joinedState(r);
        final ms = r['duration_ms'] as int?;
        final written = _marked(
          id,
          key,
          state,
          ms == null ? null : Duration(milliseconds: ms),
          true,
        );
        await _putState(txn, written);
        marks[id] = (previous: state, written: written);
      }
      return marks;
    });
    if (previous.isNotEmpty) _bus.notify({'episode_state'});
    return previous;
  }

  EpisodeState _marked(
    String id,
    String feedUrl,
    EpisodeState? old,
    Duration? duration,
    bool played,
  ) => EpisodeState(
    episodeId: id,
    feedUrl: feedUrl,
    position: Duration.zero,
    duration: old?.duration ?? duration,
    played: played,
    // Kept as it was: marking is not listening.
    lastPlayedAt: old?.lastPlayedAt,
    updatedAt: _clock().toUtc(),
  );

  @override
  Future<void> undoMarks(Map<String, MarkUndo> marks) async {
    await _db.transaction((txn) async {
      for (final MapEntry(key: id, value: mark) in marks.entries) {
        final current = await _state(txn, id);
        // Compared as stored: the database keeps milliseconds.
        if (current == null ||
            !mapEquals(
              PodcastMappers.stateRow(current),
              PodcastMappers.stateRow(mark.written),
            )) {
          continue;
        }
        if (mark.previous case final previous?) {
          await _putState(txn, previous);
        } else {
          await txn.delete(
            'episode_state',
            where: 'episode_id = ?',
            whereArgs: [id],
          );
        }
      }
    });
    _bus.notify({'episode_state'});
  }

  @override
  Future<EpisodeState?> state(String episodeId) => _state(_db, episodeId);

  @override
  Stream<EpisodeState?> watchState(String episodeId) =>
      _bus.watch(const {'episode_state'}, () => state(episodeId)).distinct();

  Future<EpisodeState?> _state(DatabaseExecutor db, String id) async {
    final rows = await db.query(
      'episode_state',
      where: 'episode_id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : PodcastMappers.state(rows.first);
  }

  Future<void> _putState(DatabaseExecutor db, EpisodeState state) => db.insert(
    'episode_state',
    PodcastMappers.stateRow(state),
    conflictAlgorithm: ConflictAlgorithm.replace,
  );
}

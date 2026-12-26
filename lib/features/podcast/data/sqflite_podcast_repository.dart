import 'dart:isolate';

import 'package:logging/logging.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/podcast/data/feed_fetcher.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_mappers.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite/sqflite.dart';

/// Parses a feed off the UI isolate.
typedef FeedParse = Future<Result<ParsedFeed>> Function(
  String xml,
  String feedUrl,
);

Future<Result<ParsedFeed>> parseInIsolate(String xml, String feedUrl) =>
    Isolate.run(() => const FeedParser().parse(xml, feedUrl: feedUrl));

/// [PodcastRepository] over sqflite (ARCHITECTURE 5.5 refresh rules).
final class SqflitePodcastRepository implements PodcastRepository {
  SqflitePodcastRepository(
    this._db,
    this._fetcher,
    this._bus, {
    DateTime Function()? clock,
    FeedParse? parse,
  }) : _clock = clock ?? DateTime.now,
       _parse = parse ?? parseInIsolate;

  final Database _db;
  final FeedFetcher _fetcher;
  final TableChangeBus _bus;
  final DateTime Function() _clock;
  final FeedParse _parse;

  static final _log = Logger('PodcastRepository');

  int get _now => _clock().millisecondsSinceEpoch;

  @override
  Future<Result<void>> refresh(String feedUrl) async {
    final key = SafeUrl.canonicalFeedUrl(feedUrl);
    final existing = await _db.query(
      'podcasts',
      columns: ['http_etag', 'http_last_modified'],
      where: 'feed_url = ?',
      whereArgs: [key],
    );
    final row = existing.isEmpty ? null : existing.first;
    final fetched = await _fetcher.fetch(
      key,
      etag: row?['http_etag'] as String?,
      lastModified: row?['http_last_modified'] as String?,
    );
    switch (fetched) {
      case Err(:final failure):
        _log.info('refresh failed: ${failure.runtimeType}');
        return Err(failure);
      case Ok(value: FeedNotModified()):
        await _db.update(
          'podcasts',
          {'last_refreshed_at': _now},
          where: 'feed_url = ?',
          whereArgs: [key],
        );
        _bus.notify({'podcasts'});
        return const Ok(null);
      case Ok(value: final FeedBody body):
        final parsed = await _parse(body.body, key);
        switch (parsed) {
          case Err(:final failure):
            return Err(failure);
          case Ok(value: final feed):
            await _store(feed, body);
            return const Ok(null);
        }
    }
  }

  Future<void> _store(ParsedFeed feed, FeedBody body) async {
    final now = _now;
    await _db.transaction((txn) async {
      final podcastRow = {
        ...PodcastMappers.podcastRow(feed.podcast),
        'last_refreshed_at': now,
        'http_etag': body.etag,
        'http_last_modified': body.lastModified,
      };
      // Keep an iTunes id learned from search if the feed has none.
      if (podcastRow['itunes_id'] == null) podcastRow.remove('itunes_id');
      final cols = podcastRow.keys.toList();
      final updates = cols
          .where((c) => c != 'feed_url')
          .map((c) => '$c = excluded.$c')
          .join(', ');
      await txn.rawInsert(
        'INSERT INTO podcasts (${cols.join(', ')}) '
        'VALUES (${List.filled(cols.length, '?').join(', ')}) '
        'ON CONFLICT(feed_url) DO UPDATE SET $updates',
        [for (final c in cols) podcastRow[c]],
      );

      final batch = txn.batch();
      for (final e in feed.episodes) {
        final row = PodcastMappers.episodeRow(e);
        final ecols = [...row.keys, 'first_seen_at'];
        final eupdates = row.keys
            .where((c) => c != 'id')
            .map((c) => '$c = excluded.$c')
            .join(', ');
        batch.rawInsert(
          'INSERT INTO episodes (${ecols.join(', ')}) '
          'VALUES (${List.filled(ecols.length, '?').join(', ')}) '
          'ON CONFLICT(id) DO UPDATE SET $eupdates',
          [...row.values, now],
        );
      }
      await batch.commit(noResult: true);
    });
    _bus.notify({'podcasts', 'episodes'});
  }

  @override
  Future<bool> isStale(
    String feedUrl, {
    Duration maxAge = const Duration(minutes: 30),
  }) async {
    final key = SafeUrl.canonicalFeedUrl(feedUrl);
    final rows = await _db.query(
      'podcasts',
      columns: ['last_refreshed_at'],
      where: 'feed_url = ?',
      whereArgs: [key],
    );
    final last = rows.isEmpty ? null : rows.first['last_refreshed_at'] as int?;
    return last == null || _now - last > maxAge.inMilliseconds;
  }

  @override
  Future<void> ensurePodcast(Podcast podcast) async {
    final key = SafeUrl.canonicalFeedUrl(podcast.feedUrl);
    final normalized = key == podcast.feedUrl
        ? podcast
        : podcast.copyWith(feedUrl: key);
    final id = await _db.insert(
      'podcasts',
      PodcastMappers.podcastRow(normalized),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    if (id != 0) _bus.notify({'podcasts'});
  }

  @override
  Future<void> ensureEpisode(Podcast podcast, Episode episode) async {
    final key = SafeUrl.canonicalFeedUrl(podcast.feedUrl);
    final normPodcast = key == podcast.feedUrl
        ? podcast
        : podcast.copyWith(feedUrl: key);
    final normEp = key == episode.feedUrl
        ? episode
        : episode.copyWith(feedUrl: key);
    var changedPodcast = false;
    var changedEpisode = false;
    await _db.transaction((txn) async {
      final pid = await txn.insert(
        'podcasts',
        PodcastMappers.podcastRow(normPodcast),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      changedPodcast = pid != 0;
      final eid = await txn.insert('episodes', {
        ...PodcastMappers.episodeRow(normEp),
        'first_seen_at': _now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      changedEpisode = eid != 0;
    });
    if (changedPodcast || changedEpisode) {
      _bus.notify({
        if (changedPodcast) 'podcasts',
        if (changedEpisode) 'episodes',
      });
    }
  }

  @override
  Future<Podcast?> podcast(String feedUrl) async {
    final key = SafeUrl.canonicalFeedUrl(feedUrl);
    final rows = await _db.query(
      'podcasts',
      where: 'feed_url = ?',
      whereArgs: [key],
    );
    return rows.isEmpty ? null : PodcastMappers.podcast(rows.first);
  }

  @override
  Stream<Podcast?> watchPodcast(String feedUrl) {
    final key = SafeUrl.canonicalFeedUrl(feedUrl);
    return _bus.watch({'podcasts'}, () => podcast(key));
  }

  @override
  Stream<List<EpisodeWithState>> watchEpisodes(String feedUrl) {
    final key = SafeUrl.canonicalFeedUrl(feedUrl);
    return _bus.watch({'episodes', 'episode_state'}, () async {
      final rows = await _db.rawQuery(
        'SELECT e.*, s.position_ms AS s_position_ms, '
        's.duration_ms AS s_duration_ms, s.played AS s_played, '
        's.last_played_at AS s_last_played_at, s.updated_at AS s_updated_at '
        'FROM episodes e LEFT JOIN episode_state s ON s.episode_id = e.id '
        'WHERE e.feed_url = ? '
        'ORDER BY e.published_at DESC, e.rowid ASC',
        [key],
      );
      return [
        for (final r in rows)
          EpisodeWithState(
            PodcastMappers.episode(r),
            PodcastMappers.joinedState(r),
          ),
      ];
    });
  }

  @override
  Future<Episode?> episode(String id) async {
    final rows = await _db.query('episodes', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : PodcastMappers.episode(rows.first);
  }
}

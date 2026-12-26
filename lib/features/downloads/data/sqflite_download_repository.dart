import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/downloads/domain/download_repository.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_mappers.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite/sqflite.dart';

/// [DownloadRepository] over the `downloads` table.
final class SqfliteDownloadRepository implements DownloadRepository {
  SqfliteDownloadRepository(this._db, this._bus);

  final Database _db;
  final TableChangeBus _bus;

  static const _tables = {'downloads', 'episodes', 'podcasts'};

  static DownloadInfo _info(Map<String, Object?> r) => DownloadInfo(
    episodeId: r['episode_id']! as String,
    taskId: r['task_id'] as String?,
    status:
        DownloadStatus.values[(r['status']! as int).clamp(
          0,
          DownloadStatus.values.length - 1,
        )],
    relativePath: r['file_path'] as String?,
    bytesTotal: r['bytes_total'] as int?,
    bytesDone: r['bytes_done'] as int? ?? 0,
    error: DownloadErrorKind.parse(r['error'] as String?),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(
      r['updated_at']! as int,
      isUtc: true,
    ),
  );

  static Map<String, Object?> _row(DownloadInfo i) => {
    'episode_id': i.episodeId,
    'task_id': i.taskId,
    'status': i.status.index,
    'file_path': i.relativePath,
    'bytes_total': i.bytesTotal,
    'bytes_done': i.bytesDone,
    'error': i.error?.name,
    'updated_at': i.updatedAt.millisecondsSinceEpoch,
  };

  @override
  Stream<Map<String, DownloadInfo>> watchAll() => _bus.watch({
    'downloads',
  }, () async => {for (final i in await all()) i.episodeId: i});

  @override
  Stream<List<DownloadEntry>> watchEntries() => _bus.watch(_tables, _entries);

  Future<List<DownloadEntry>> _entries() async {
    final rows = await _db.rawQuery(
      'SELECT d.episode_id, d.task_id, d.status, d.file_path, d.bytes_total, '
      'd.bytes_done, d.error, d.updated_at, e.* '
      'FROM downloads d JOIN episodes e ON e.id = d.episode_id '
      'ORDER BY d.updated_at DESC',
    );
    final feeds = {for (final r in rows) r['feed_url']! as String};
    final podcasts = <String, Podcast>{};
    if (feeds.isNotEmpty) {
      final marks = List.filled(feeds.length, '?').join(',');
      final pods = await _db.query(
        'podcasts',
        where: 'feed_url IN ($marks)',
        whereArgs: feeds.toList(),
      );
      for (final p in pods) {
        final podcast = PodcastMappers.podcast(p);
        podcasts[podcast.feedUrl] = podcast;
      }
    }
    return [
      for (final r in rows)
        DownloadEntry(
          info: _info(r),
          episode: PodcastMappers.episode(r),
          podcast: podcasts[r['feed_url']],
        ),
    ];
  }

  @override
  Stream<DownloadUsage> watchUsage() =>
      _bus.watch({'downloads', 'episode_state'}, () async {
        final rows = await _db.rawQuery(
          'SELECT COUNT(*) AS n, COALESCE(SUM(d.bytes_done), 0) AS bytes, '
          'COALESCE(SUM(s.played = 1), 0) AS played '
          'FROM downloads d '
          'LEFT JOIN episode_state s ON s.episode_id = d.episode_id '
          'WHERE d.status = ?',
          [DownloadStatus.complete.index],
        );
        return DownloadUsage(
          count: rows.first['n']! as int,
          bytes: rows.first['bytes']! as int,
          playedCount: rows.first['played']! as int,
        );
      });

  @override
  Stream<List<PodcastStorageUsage>> watchStorageByPodcast() =>
      _bus.watch(_tables, () async {
        final rows = await _db.rawQuery(
          'SELECT e.feed_url, '
          "COALESCE(p.title, '') AS p_title, "
          'p.artwork_url AS p_artwork_url, '
          'COUNT(*) AS n, '
          'COALESCE(SUM(d.bytes_done), 0) AS bytes '
          'FROM downloads d '
          'JOIN episodes e ON e.id = d.episode_id '
          'LEFT JOIN podcasts p ON p.feed_url = e.feed_url '
          'WHERE d.status = ? '
          'GROUP BY e.feed_url '
          'ORDER BY bytes DESC, n DESC, p_title COLLATE NOCASE ASC',
          [DownloadStatus.complete.index],
        );
        return [
          for (final r in rows)
            PodcastStorageUsage(
              feedUrl: r['feed_url']! as String,
              title: r['p_title'] as String? ?? '',
              artworkUrl: r['p_artwork_url'] as String?,
              episodeCount: r['n']! as int,
              bytes: r['bytes']! as int,
            ),
        ];
      });

  @override
  Future<List<DownloadedEpisodeSnapshot>> completeDownloadSnapshots() async {
    final rows = await _db.rawQuery(
      'SELECT d.episode_id, e.feed_url, d.updated_at AS downloaded_at, '
      'e.published_at, s.played, s.updated_at AS state_updated_at, '
      'p.subscribed '
      'FROM downloads d '
      'JOIN episodes e ON e.id = d.episode_id '
      'JOIN podcasts p ON p.feed_url = e.feed_url '
      'LEFT JOIN episode_state s ON s.episode_id = d.episode_id '
      'WHERE d.status = ?',
      [DownloadStatus.complete.index],
    );
    return [
      for (final r in rows)
        DownloadedEpisodeSnapshot(
          episodeId: r['episode_id']! as String,
          feedUrl: r['feed_url']! as String,
          downloadedAt: DateTime.fromMillisecondsSinceEpoch(
            r['downloaded_at']! as int,
            isUtc: true,
          ),
          publishedAt: switch (r['published_at']) {
            final int ms => DateTime.fromMillisecondsSinceEpoch(
              ms,
              isUtc: true,
            ),
            _ => null,
          },
          isPlayed: r['played'] == 1,
          playedAt: switch ((r['played'] == 1, r['state_updated_at'])) {
            (true, final int ms) => DateTime.fromMillisecondsSinceEpoch(
              ms,
              isUtc: true,
            ),
            _ => null,
          },
          isSubscribed: r['subscribed'] == 1,
        ),
    ];
  }

  @override
  Future<List<String>> playedEpisodeIds() async {
    final rows = await _db.rawQuery(
      'SELECT d.episode_id FROM downloads d '
      'JOIN episode_state s ON s.episode_id = d.episode_id '
      'WHERE d.status = ? AND s.played = 1',
      [DownloadStatus.complete.index],
    );
    return [for (final r in rows) r['episode_id']! as String];
  }

  @override
  Future<DownloadInfo?> get(String episodeId) async {
    final rows = await _db.query(
      'downloads',
      where: 'episode_id = ?',
      whereArgs: [episodeId],
    );
    return rows.isEmpty ? null : _info(rows.first);
  }

  @override
  Future<DownloadInfo?> byTaskId(String taskId) async {
    final rows = await _db.query(
      'downloads',
      where: 'task_id = ?',
      whereArgs: [taskId],
    );
    return rows.isEmpty ? null : _info(rows.first);
  }

  @override
  Future<List<DownloadInfo>> all() async => [
    for (final r in await _db.query('downloads')) _info(r),
  ];

  @override
  Future<List<String>> episodeIdsForFeed(String feedUrl) async {
    final rows = await _db.rawQuery(
      'SELECT d.episode_id FROM downloads d '
      'JOIN episodes e ON e.id = d.episode_id WHERE e.feed_url = ?',
      [SafeUrl.canonicalFeedUrl(feedUrl)],
    );
    return [for (final r in rows) r['episode_id']! as String];
  }

  @override
  Future<int> completeCountForFeed(String feedUrl) async {
    final rows = await _db.rawQuery(
      'SELECT COUNT(*) AS n FROM downloads d '
      'JOIN episodes e ON e.id = d.episode_id '
      'WHERE e.feed_url = ? AND d.status = ?',
      [SafeUrl.canonicalFeedUrl(feedUrl), DownloadStatus.complete.index],
    );
    return rows.first['n']! as int;
  }

  @override
  Future<int> downloadCountForFeed(String feedUrl) async {
    final rows = await _db.rawQuery(
      'SELECT COUNT(*) AS n FROM downloads d '
      'JOIN episodes e ON e.id = d.episode_id '
      'WHERE e.feed_url = ? AND d.status != ?',
      [SafeUrl.canonicalFeedUrl(feedUrl), DownloadStatus.failed.index],
    );
    return rows.first['n']! as int;
  }

  @override
  Future<void> upsert(DownloadInfo info) async {
    await _db.insert(
      'downloads',
      _row(info),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    _bus.notify({'downloads'});
  }

  @override
  Future<void> delete(String episodeId) async {
    await _db.delete(
      'downloads',
      where: 'episode_id = ?',
      whereArgs: [episodeId],
    );
    _bus.notify({'downloads'});
  }
}

import 'dart:math' as math;

import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite/sqflite.dart';

/// `DownloadStatus.complete.index` in `download_models.dart`.
const _downloadComplete = 3;

/// `DownloadStatus.queued/running/paused.index` in `download_models.dart`.
const _activeDownloadStatuses = {0, 1, 2};

/// Migrates existing rows to [SafeUrl.canonicalFeedUrl] and merges duplicates.
///
/// Runs inside the upgrade transaction with `PRAGMA foreign_keys = ON`, so new
/// parent rows (`podcasts`, then `episodes`) are written before moving child
/// rows, and superseded rows are deleted only after no foreign key references
/// them.
Future<void> canonicalizeFeedUrls(Transaction txn) async {
  final podcastRows = await txn.query('podcasts');
  final groups = <String, List<Map<String, Object?>>>{};
  for (final row in podcastRows) {
    final oldUrl = row['feed_url']! as String;
    final canonical = SafeUrl.canonicalFeedUrl(oldUrl);
    (groups[canonical] ??= []).add(row);
  }

  final episodeIdMap = <String, String>{};
  final oldPodcastUrls = <String>[];
  final oldEpisodeIds = <String>[];

  for (final entry in groups.entries) {
    final canonical = entry.key;
    final rows = entry.value;
    final needsWork =
        rows.length > 1 || (rows.single['feed_url']! as String) != canonical;
    if (!needsWork) continue;

    final mergedPodcast = _mergePodcasts(canonical, rows);
    final hasCanonical = rows.any((r) => r['feed_url'] == canonical);
    if (hasCanonical) {
      await txn.update(
        'podcasts',
        mergedPodcast,
        where: 'feed_url = ?',
        whereArgs: [canonical],
      );
    } else {
      await txn.insert('podcasts', mergedPodcast);
    }

    final feedRefreshedAt = <String, int?>{
      for (final r in rows)
        r['feed_url']! as String: r['last_refreshed_at'] as int?,
    };
    final episodeRefreshedAt = <String, int?>{};

    for (final oldPodcast in rows) {
      final oldUrl = oldPodcast['feed_url']! as String;
      if (oldUrl == canonical) continue;
      oldPodcastUrls.add(oldUrl);

      final episodes = await txn.query(
        'episodes',
        where: 'feed_url = ?',
        whereArgs: [oldUrl],
      );
      for (final oldEp in episodes) {
        final oldId = oldEp['id']! as String;
        final newId = _canonicalEpisodeId(oldId, oldUrl, canonical);
        if (newId == oldId) {
          // Episode ID lacks the feed URL prefix; just reparent it.
          await txn.update(
            'episodes',
            {'feed_url': canonical},
            where: 'id = ?',
            whereArgs: [oldId],
          );
          continue;
        }
        episodeIdMap[oldId] = newId;
        oldEpisodeIds.add(oldId);

        final oldRefreshed = feedRefreshedAt[oldUrl];
        final existing = await txn.query(
          'episodes',
          where: 'id = ?',
          whereArgs: [newId],
        );
        if (existing.isEmpty) {
          await txn.insert('episodes', {
            ...oldEp,
            'id': newId,
            'feed_url': canonical,
          });
          episodeRefreshedAt[newId] = oldRefreshed;
        } else {
          final existingRefreshed = episodeRefreshedAt.containsKey(newId)
              ? episodeRefreshedAt[newId]
              : feedRefreshedAt[existing.first['feed_url']! as String];
          final mergedEp = _mergeEpisodes(
            canonical,
            newId,
            existing.first,
            oldEp,
            existingRefreshedAt: existingRefreshed,
            oldRefreshedAt: oldRefreshed,
          );
          await txn.update(
            'episodes',
            mergedEp,
            where: 'id = ?',
            whereArgs: [newId],
          );
          episodeRefreshedAt[newId] = _maxInt(existingRefreshed, oldRefreshed);
        }
      }
    }
  }

  await _migrateQueueEntries(txn, episodeIdMap);
  await _migrateDownloads(txn, episodeIdMap);
  await _migrateEpisodeStates(txn, episodeIdMap);

  for (final oldId in oldEpisodeIds) {
    await txn.delete('episodes', where: 'id = ?', whereArgs: [oldId]);
  }
  for (final oldUrl in oldPodcastUrls) {
    await txn.delete('podcasts', where: 'feed_url = ?', whereArgs: [oldUrl]);
  }
}

Future<void> _migrateQueueEntries(
  Transaction txn,
  Map<String, String> episodeIdMap,
) async {
  for (final entry in episodeIdMap.entries) {
    final oldId = entry.key;
    final newId = entry.value;
    final oldRows = await txn.query(
      'queue_entries',
      where: 'episode_id = ?',
      whereArgs: [oldId],
    );
    if (oldRows.isEmpty) continue;
    final oldRow = oldRows.first;
    final existing = await txn.query(
      'queue_entries',
      where: 'episode_id = ?',
      whereArgs: [newId],
    );
    if (existing.isEmpty) {
      await txn.update(
        'queue_entries',
        {'episode_id': newId},
        where: 'episode_id = ?',
        whereArgs: [oldId],
      );
    } else {
      final keep = existing.first;
      await txn.update(
        'queue_entries',
        {
          'sort_key': math.min(
            (keep['sort_key']! as num).toDouble(),
            (oldRow['sort_key']! as num).toDouble(),
          ),
          'added_at': math.min(
            keep['added_at']! as int,
            oldRow['added_at']! as int,
          ),
        },
        where: 'episode_id = ?',
        whereArgs: [newId],
      );
      await txn.delete(
        'queue_entries',
        where: 'episode_id = ?',
        whereArgs: [oldId],
      );
    }
  }
}

Future<void> _migrateDownloads(
  Transaction txn,
  Map<String, String> episodeIdMap,
) async {
  for (final entry in episodeIdMap.entries) {
    final oldId = entry.key;
    final newId = entry.value;
    final oldRows = await txn.query(
      'downloads',
      where: 'episode_id = ?',
      whereArgs: [oldId],
    );
    if (oldRows.isEmpty) continue;
    final oldRow = oldRows.first;
    final existing = await txn.query(
      'downloads',
      where: 'episode_id = ?',
      whereArgs: [newId],
    );
    if (existing.isEmpty) {
      await txn.update(
        'downloads',
        {'episode_id': newId},
        where: 'episode_id = ?',
        whereArgs: [oldId],
      );
    } else {
      final winner = _pickDownload(existing.first, oldRow);
      await txn.update(
        'downloads',
        {...winner, 'episode_id': newId},
        where: 'episode_id = ?',
        whereArgs: [newId],
      );
      await txn.delete(
        'downloads',
        where: 'episode_id = ?',
        whereArgs: [oldId],
      );
    }
  }
}

Future<void> _migrateEpisodeStates(
  Transaction txn,
  Map<String, String> episodeIdMap,
) async {
  final allStates = await txn.query('episode_state');
  final groups = <String, List<Map<String, Object?>>>{};
  for (final row in allStates) {
    final oldFeed = row['feed_url']! as String;
    final canonicalFeed = SafeUrl.canonicalFeedUrl(oldFeed);
    final oldId = row['episode_id']! as String;
    final newId =
        episodeIdMap[oldId] ??
        _canonicalEpisodeId(oldId, oldFeed, canonicalFeed);
    (groups[newId] ??= []).add(row);
  }

  for (final entry in groups.entries) {
    final newId = entry.key;
    final rows = entry.value;
    final needsWork =
        rows.length > 1 ||
        rows.any((r) {
          final feed = r['feed_url']! as String;
          return r['episode_id'] != newId ||
              feed != SafeUrl.canonicalFeedUrl(feed);
        });
    if (!needsWork) continue;

    final merged = _mergeEpisodeStates(newId, rows);
    final hasNewId = rows.any((r) => r['episode_id'] == newId);
    if (hasNewId) {
      await txn.update(
        'episode_state',
        merged,
        where: 'episode_id = ?',
        whereArgs: [newId],
      );
    } else {
      await txn.insert('episode_state', merged);
    }
    for (final row in rows) {
      final oldId = row['episode_id']! as String;
      if (oldId != newId) {
        await txn.delete(
          'episode_state',
          where: 'episode_id = ?',
          whereArgs: [oldId],
        );
      }
    }
  }
}

Map<String, Object?> _mergePodcasts(
  String canonical,
  List<Map<String, Object?>> rows,
) {
  // Prefer the most recently refreshed row for feed metadata (so an unrefreshed
  // OPML stub doesn't clobber a refreshed copy); tie-break by canonical URL.
  final byFreshness = [...rows]
    ..sort((a, b) {
      final cmp = _compareNullableIntDesc(
        a['last_refreshed_at'] as int?,
        b['last_refreshed_at'] as int?,
      );
      if (cmp != 0) return cmp;
      final aCanon = a['feed_url'] == canonical ? 0 : 1;
      final bCanon = b['feed_url'] == canonical ? 0 : 1;
      return aCanon.compareTo(bCanon);
    });
  final meta = byFreshness.first;

  // Never lose a subscription: if any copy is subscribed, keep it subscribed.
  final subscribedRows = rows.where((r) => r['subscribed'] == 1).toList();
  final subscribed = subscribedRows.isNotEmpty ? 1 : 0;
  final subscribedAt = _minIntAll(
    (subscribedRows.isNotEmpty ? subscribedRows : rows).map(
      (r) => r['subscribed_at'] as int?,
    ),
  );
  final subscriptionUpdatedAt = _maxIntAll(
    rows.map((r) => r['subscription_updated_at'] as int?),
  );

  // Keep sort_order from the canonical row if present, else smallest non-null.
  int? sortOrder;
  for (final r in rows) {
    if (r['feed_url'] == canonical && r['sort_order'] is int) {
      sortOrder = r['sort_order']! as int;
      break;
    }
  }
  sortOrder ??= _minIntAll(rows.map((r) => r['sort_order'] as int?));

  return {
    'feed_url': canonical,
    'itunes_id': _firstNonNullInt(byFreshness, 'itunes_id'),
    'title': _firstNonEmpty(byFreshness, 'title') ?? meta['title']! as String,
    'author': _firstNonEmpty(byFreshness, 'author') ?? '',
    'description': _firstNonEmpty(byFreshness, 'description') ?? '',
    'artwork_url': _firstNonEmpty(byFreshness, 'artwork_url'),
    'website_url': _firstNonEmpty(byFreshness, 'website_url'),
    'categories': _firstNonEmptyJsonList(byFreshness, 'categories'),
    'explicit': meta['explicit'] ?? 0,
    'subscribed': subscribed,
    'subscribed_at': subscribedAt,
    'subscription_updated_at': subscriptionUpdatedAt,
    'last_refreshed_at': meta['last_refreshed_at'],
    'http_etag': meta['http_etag'],
    'http_last_modified': meta['http_last_modified'],
    'sort_order': sortOrder,
  };
}

Map<String, Object?> _mergeEpisodes(
  String canonicalFeed,
  String newId,
  Map<String, Object?> existing,
  Map<String, Object?> oldRow, {
  required int? existingRefreshedAt,
  required int? oldRefreshedAt,
}) {
  final oldIsNewer =
      _compareNullableIntDesc(oldRefreshedAt, existingRefreshedAt) < 0;
  final order = oldIsNewer ? [oldRow, existing] : [existing, oldRow];
  final primary = order.first;

  return {
    'id': newId,
    'feed_url': canonicalFeed,
    'guid': _firstNonEmpty(order, 'guid'),
    'title': _firstNonEmpty(order, 'title') ?? primary['title']! as String,
    'description': _firstNonEmpty(order, 'description') ?? '',
    'content_html': _firstNonEmpty(order, 'content_html'),
    'audio_url':
        _firstNonEmpty(order, 'audio_url') ?? primary['audio_url']! as String,
    'mime_type': _firstNonEmpty(order, 'mime_type'),
    'length_bytes': _firstNonNullInt(order, 'length_bytes'),
    'duration_ms': _firstNonNullInt(order, 'duration_ms'),
    'published_at': _firstNonNullInt(order, 'published_at'),
    'artwork_url': _firstNonEmpty(order, 'artwork_url'),
    'season': _firstNonNullInt(order, 'season'),
    'episode_number': _firstNonNullInt(order, 'episode_number'),
    'link': _firstNonEmpty(order, 'link'),
    'chapters_url': _firstNonEmpty(order, 'chapters_url'),
    'transcripts': _firstNonEmptyJsonList(order, 'transcripts'),
    'first_seen_at': math.min(
      existing['first_seen_at']! as int,
      oldRow['first_seen_at']! as int,
    ),
    'inbox_state': math.max(
      existing['inbox_state'] as int? ?? 0,
      oldRow['inbox_state'] as int? ?? 0,
    ),
  };
}

Map<String, Object?> _mergeEpisodeStates(
  String newId,
  List<Map<String, Object?>> rows,
) {
  int compareByRecency(Map<String, Object?> a, Map<String, Object?> b) {
    final byUpdated = (b['updated_at']! as int).compareTo(
      a['updated_at']! as int,
    );
    if (byUpdated != 0) return byUpdated;
    final byPlayed = (b['played'] as int? ?? 0).compareTo(
      a['played'] as int? ?? 0,
    );
    if (byPlayed != 0) return byPlayed;
    final byPos = (b['position_ms'] as int? ?? 0).compareTo(
      a['position_ms'] as int? ?? 0,
    );
    if (byPos != 0) return byPos;
    final aNew = a['episode_id'] == newId ? 0 : 1;
    final bNew = b['episode_id'] == newId ? 0 : 1;
    return aNew.compareTo(bNew);
  }

  // Rows that are played or part-way through say something about listening;
  // the latest of them decides both fields, so a replay of a finished episode
  // keeps its position. Untouched rows only count when there is nothing else.
  final listened = rows
      .where((r) => r['played'] == 1 || (r['position_ms'] as int? ?? 0) > 0)
      .toList();
  final candidates = listened.isNotEmpty ? listened : [...rows];
  candidates.sort(compareByRecency);
  final winner = candidates.first;

  final byUpdated = [...rows]..sort(compareByRecency);
  final durationMs =
      winner['duration_ms'] as int? ??
      _firstNonNullInt(byUpdated, 'duration_ms');

  return {
    'episode_id': newId,
    'feed_url': SafeUrl.canonicalFeedUrl(winner['feed_url']! as String),
    'position_ms': winner['position_ms'] as int? ?? 0,
    'duration_ms': durationMs,
    'played': winner['played'] as int? ?? 0,
    'last_played_at': _maxIntAll(rows.map((r) => r['last_played_at'] as int?)),
    'updated_at': _maxIntAll(rows.map((r) => r['updated_at'] as int?)) ?? 0,
  };
}

Map<String, Object?> _pickDownload(
  Map<String, Object?> existing,
  Map<String, Object?> oldRow,
) {
  int rank(Map<String, Object?> row) {
    final status = row['status']! as int;
    if (status == _downloadComplete) return 2;
    if (_activeDownloadStatuses.contains(status)) return 1;
    return 0;
  }

  final existingRank = rank(existing);
  final oldRank = rank(oldRow);
  if (oldRank != existingRank) {
    return oldRank > existingRank ? oldRow : existing;
  }

  final existingBytes = existing['bytes_done'] as int? ?? 0;
  final oldBytes = oldRow['bytes_done'] as int? ?? 0;
  if (oldBytes != existingBytes) {
    return oldBytes > existingBytes ? oldRow : existing;
  }

  final existingUpdated = existing['updated_at']! as int;
  final oldUpdated = oldRow['updated_at']! as int;
  if (oldUpdated != existingUpdated) {
    return oldUpdated > existingUpdated ? oldRow : existing;
  }
  return existing;
}

String _canonicalEpisodeId(
  String oldId,
  String oldFeedUrl,
  String canonicalFeedUrl,
) {
  if (oldFeedUrl == canonicalFeedUrl) return oldId;
  final prefix = '$oldFeedUrl|';
  if (oldId.startsWith(prefix)) {
    return '$canonicalFeedUrl|${oldId.substring(prefix.length)}';
  }
  return oldId;
}

String? _firstNonEmpty(List<Map<String, Object?>> rows, String key) {
  for (final r in rows) {
    final v = r[key];
    if (v is String && v.trim().isNotEmpty) return v;
  }
  return null;
}

String _firstNonEmptyJsonList(List<Map<String, Object?>> rows, String key) {
  for (final r in rows) {
    final v = r[key];
    if (v is String && v.trim().isNotEmpty && v.trim() != '[]') return v;
  }
  return '[]';
}

int? _firstNonNullInt(List<Map<String, Object?>> rows, String key) {
  for (final r in rows) {
    final v = r[key];
    if (v is int) return v;
  }
  return null;
}

int? _maxInt(int? a, int? b) {
  if (a == null) return b;
  if (b == null) return a;
  return math.max(a, b);
}

int? _maxIntAll(Iterable<int?> values) {
  int? result;
  for (final v in values) {
    if (v != null && (result == null || v > result)) result = v;
  }
  return result;
}

int? _minIntAll(Iterable<int?> values) {
  int? result;
  for (final v in values) {
    if (v != null && (result == null || v < result)) result = v;
  }
  return result;
}

int _compareNullableIntDesc(int? a, int? b) {
  if (a == b) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return b.compareTo(a);
}

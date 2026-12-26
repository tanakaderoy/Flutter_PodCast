import 'dart:convert';

import 'package:logging/logging.dart';
import 'package:pod_cast_app/features/chapters/domain/chapters_repository.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite/sqflite.dart';

/// [ChaptersRepository] caching parsed chapter files in `episode_chapters`.
final class SqfliteChaptersRepository implements ChaptersRepository {
  SqfliteChaptersRepository(this._db, this._api, {required this._clock});

  /// Publishers correct chapter files, so an older copy is fetched again.
  static const maxAge = Duration(days: 1);

  static const _table = 'episode_chapters';
  static final _log = Logger('ChaptersRepository');

  final Database _db;
  final ChaptersApi _api;
  final DateTime Function() _clock;

  @override
  Future<Result<ChapterList>> chapters(String episodeId, String url) async {
    final saved = await _read(episodeId, url);
    final now = _clock();
    if (saved != null) {
      final age = now.difference(saved.fetchedAt);
      if (!age.isNegative && age < maxAge) return Ok(saved.list);
    }
    final fetched = await _api.fetch(url);
    switch (fetched) {
      case Ok(:final value):
        await _write(episodeId, url, value, now);
        return fetched;
      case Err():
        return saved == null ? fetched : Ok(saved.list);
    }
  }

  Future<({ChapterList list, DateTime fetchedAt})?> _read(
    String episodeId,
    String url,
  ) async {
    try {
      final rows = await _db.query(
        _table,
        where: 'episode_id = ? AND url = ?',
        whereArgs: [episodeId, url],
      );
      if (rows.isEmpty) return null;
      final json = jsonDecode(rows.single['chapters']! as String) as List;
      return (
        list: ChapterList(
          chapters: [
            for (final c in json) Chapter.fromJson(c as Map<String, Object?>),
          ],
        ),
        fetchedAt: DateTime.fromMillisecondsSinceEpoch(
          rows.single['fetched_at']! as int,
          isUtc: true,
        ),
      );
    } on Object catch (e) {
      _log.warning('Reading saved chapters failed', e);
      return null;
    }
  }

  Future<void> _write(
    String episodeId,
    String url,
    ChapterList list,
    DateTime now,
  ) async {
    try {
      await _db.insert(_table, {
        'episode_id': episodeId,
        'url': url,
        'chapters': jsonEncode([for (final c in list.chapters) c.toJson()]),
        'fetched_at': now.millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    } on Object catch (e) {
      // The chapters are still shown; they are just not kept.
      _log.warning('Saving chapters failed', e);
    }
  }
}

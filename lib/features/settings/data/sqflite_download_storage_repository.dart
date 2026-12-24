import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/settings/domain/download_storage_repository.dart';
import 'package:sqflite/sqflite.dart';

/// [DownloadStorageRepository] backed by the `downloads` and `episode_state`
/// tables (schema v1 and compatible with PR #24 download status values).
final class SqfliteDownloadStorageRepository
    implements DownloadStorageRepository {
  SqfliteDownloadStorageRepository(
    this._db,
    this._bus, {
    Future<Directory> Function()? baseDirectory,
  }) : _baseDirectory = baseDirectory ?? getApplicationSupportDirectory;

  /// Numeric value of `DownloadStatus.complete` in the `downloads` table.
  static const completedStatus = 3;
  static const _deleteBatchSize = 500;
  static final _log = Logger('SqfliteDownloadStorageRepository');

  final Database _db;
  final TableChangeBus _bus;
  final Future<Directory> Function() _baseDirectory;

  @override
  Stream<DownloadStorageSummary> watchSummary() =>
      _bus.watch({'downloads', 'episode_state'}, () async {
        final rows = await _db.rawQuery(
          '''
          SELECT
            COALESCE(SUM(CASE
              WHEN d.bytes_done > 0 THEN d.bytes_done
              ELSE COALESCE(d.bytes_total, 0)
            END), 0) AS total_bytes,
            COUNT(*) AS downloaded_count,
            COALESCE(SUM(CASE
              WHEN COALESCE(s.played, 0) = 1 THEN 1
              ELSE 0
            END), 0) AS played_count
          FROM downloads d
          LEFT JOIN episode_state s ON s.episode_id = d.episode_id
          WHERE d.status = ?
          ''',
          [completedStatus],
        );
        if (rows.isEmpty) return DownloadStorageSummary.empty;
        final row = rows.first;
        return DownloadStorageSummary(
          totalBytes: (row['total_bytes'] as num?)?.toInt() ?? 0,
          downloadedCount: (row['downloaded_count'] as num?)?.toInt() ?? 0,
          playedDownloadedCount: (row['played_count'] as num?)?.toInt() ?? 0,
        );
      });

  @override
  Future<int> deletePlayedDownloads() async {
    final rows = await _db.rawQuery(
      '''
      SELECT d.episode_id, d.file_path
      FROM downloads d
      INNER JOIN episode_state s ON s.episode_id = d.episode_id
      WHERE d.status = ? AND s.played = 1
      ''',
      [completedStatus],
    );
    if (rows.isEmpty) return 0;

    Directory? baseDir;
    final ids = <String>[];
    for (final row in rows) {
      final id = row['episode_id'] as String?;
      if (id == null) continue;
      baseDir = await _deleteFileIfExists(row['file_path'] as String?, baseDir);
      ids.add(id);
    }
    if (ids.isEmpty) return 0;

    var deleted = 0;
    await _db.transaction((txn) async {
      for (var i = 0; i < ids.length; i += _deleteBatchSize) {
        final end = (i + _deleteBatchSize).clamp(0, ids.length);
        final chunk = ids.sublist(i, end);
        final placeholders = List.filled(chunk.length, '?').join(', ');
        deleted += await txn.delete(
          'downloads',
          where: 'episode_id IN ($placeholders)',
          whereArgs: chunk,
        );
      }
    });
    _bus.notify({'downloads'});
    return deleted;
  }

  @override
  Future<int> deleteAllDownloads() async {
    final rows = await _db.query(
      'downloads',
      columns: ['episode_id', 'file_path'],
    );
    if (rows.isEmpty) return 0;

    Directory? baseDir;
    for (final row in rows) {
      baseDir = await _deleteFileIfExists(row['file_path'] as String?, baseDir);
    }

    final deleted = await _db.delete('downloads');
    _bus.notify({'downloads'});
    return deleted;
  }

  Future<Directory?> _deleteFileIfExists(
    String? rawPath,
    Directory? cachedBaseDir,
  ) async {
    if (rawPath == null || rawPath.trim().isEmpty) return cachedBaseDir;
    var baseDir = cachedBaseDir;
    final String? resolvedPath;
    if (p.isAbsolute(rawPath)) {
      resolvedPath = rawPath;
    } else {
      baseDir ??= await _baseDirectory();
      resolvedPath = _resolveRelativePath(baseDir, rawPath);
    }
    if (resolvedPath == null) return baseDir;
    try {
      final file = File(resolvedPath);
      if (await file.exists()) await file.delete();
    } on FileSystemException catch (e) {
      _log.warning('Failed to delete download file', e);
    }
    return baseDir;
  }

  String? _resolveRelativePath(Directory baseDir, String relativePath) {
    final root = p.canonicalize(baseDir.path);
    final resolved = p.canonicalize(p.join(root, relativePath));
    // Reject path traversal outside the app support directory.
    if (!p.isWithin(root, resolved)) {
      _log.warning('Refusing download path outside app support directory');
      return null;
    }
    return resolved;
  }
}

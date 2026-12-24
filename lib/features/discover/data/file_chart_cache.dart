import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pod_cast_app/features/discover/domain/chart_cache.dart';
import 'package:podcast_core/podcast_core.dart';

final _log = Logger('chart_cache');

/// [ChartCache] as one small JSON file per storefront and genre.
final class FileChartCache implements ChartCache {
  FileChartCache({Future<Directory> Function()? directory})
    : _directory = directory ?? _defaultDirectory;

  final Future<Directory> Function() _directory;

  /// Writes run one at a time: two of the same chart share a temp file.
  Future<void> _lastWrite = Future.value();

  static Future<Directory> _defaultDirectory() async {
    final support = await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'chart_cache'));
  }

  Future<File> _file(String country, int? genreId) async {
    final dir = await _directory();
    return File(p.join(dir.path, '${country}_${genreId ?? 'all'}.json'));
  }

  @override
  Future<List<ChartEntry>?> read(String country, int? genreId) async {
    try {
      final file = await _file(country, genreId);
      if (!await file.exists()) return null;
      final rows = jsonDecode(await file.readAsString()) as List<Object?>;
      final entries = [
        for (final row in rows.cast<Map<String, Object?>>())
          ChartEntry(
            itunesId: row['id']! as int,
            title: row['title']! as String,
            author: row['author']! as String,
            artworkUrl: SafeUrl.httpsString(row['artworkUrl'] as String?),
            genres: (row['genres']! as List<Object?>).cast<String>().toList(),
          ),
      ];
      return entries.isEmpty ? null : entries;
    } on Object catch (e) {
      _log.warning('Unreadable chart cache: ${e.runtimeType}');
      return null;
    }
  }

  @override
  Future<void> write(String country, int? genreId, List<ChartEntry> entries) =>
      _lastWrite = _lastWrite.then((_) => _write(country, genreId, entries));

  Future<void> _write(
    String country,
    int? genreId,
    List<ChartEntry> entries,
  ) async {
    try {
      final file = await _file(country, genreId);
      await file.parent.create(recursive: true);
      // Rename over the old file, so a killed app can't leave half a chart.
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(
        jsonEncode([
          for (final e in entries)
            {
              'id': e.itunesId,
              'title': e.title,
              'author': e.author,
              'artworkUrl': e.artworkUrl,
              'genres': e.genres,
            },
        ]),
        flush: true,
      );
      await temp.rename(file.path);
    } on Object catch (e) {
      _log.warning('Chart cache not saved: ${e.runtimeType}');
    }
  }
}

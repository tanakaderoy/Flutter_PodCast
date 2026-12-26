import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/downloads/domain/podcast_download_settings.dart';
import 'package:pod_cast_app/features/downloads/domain/podcast_settings_repository.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite/sqflite.dart';

/// [PodcastSettingsRepository] over the `podcast_settings` table.
final class SqflitePodcastSettingsRepository
    implements PodcastSettingsRepository {
  SqflitePodcastSettingsRepository(this._db, this._bus);

  final Database _db;
  final TableChangeBus _bus;

  static const _table = 'podcast_settings';

  static PodcastDownloadSettings _fromRow(Map<String, Object?> r) {
    final rawAuto = r['auto_download'] as int?;
    final rawKeep = r['keep_latest'] as int?;
    return PodcastDownloadSettings(
      feedUrl: r['feed_url']! as String,
      autoDownload: rawAuto == null ? null : rawAuto == 1,
      keepLatest: switch (rawKeep) {
        null => null,
        <= 0 => const KeepLatestSetting.all(),
        final int n => KeepLatestSetting.count(n),
      },
    );
  }

  static int? _encodeKeepLatest(KeepLatestSetting? setting) =>
      switch (setting) {
        null => null,
        KeepLatestSetting(count: null) => 0,
        KeepLatestSetting(:final count?) => count,
      };

  @override
  Stream<Map<String, PodcastDownloadSettings>> watchAll() =>
      _bus.watch(const {_table}, all);

  @override
  Stream<PodcastDownloadSettings?> watchForPodcast(String feedUrl) {
    final key = SafeUrl.canonicalFeedUrl(feedUrl);
    return _bus.watch(const {_table}, () => getForPodcast(key));
  }

  @override
  Future<Map<String, PodcastDownloadSettings>> all() async {
    final rows = await _db.query(_table);
    return {for (final r in rows) r['feed_url']! as String: _fromRow(r)};
  }

  @override
  Future<PodcastDownloadSettings?> getForPodcast(String feedUrl) async {
    final key = SafeUrl.canonicalFeedUrl(feedUrl);
    final rows = await _db.query(
      _table,
      where: 'feed_url = ?',
      whereArgs: [key],
    );
    return rows.isEmpty ? null : _fromRow(rows.first);
  }

  @override
  Future<void> setAutoDownload(String feedUrl, bool? value) => _update(
    feedUrl,
    (current) => PodcastDownloadSettings(
      feedUrl: current.feedUrl,
      autoDownload: value,
      keepLatest: current.keepLatest,
    ),
  );

  @override
  Future<void> setKeepLatest(String feedUrl, KeepLatestSetting? value) =>
      _update(
        feedUrl,
        (current) => PodcastDownloadSettings(
          feedUrl: current.feedUrl,
          autoDownload: current.autoDownload,
          keepLatest: value,
        ),
      );

  Future<void> _update(
    String feedUrl,
    PodcastDownloadSettings Function(PodcastDownloadSettings current) transform,
  ) async {
    final key = SafeUrl.canonicalFeedUrl(feedUrl);
    await _db.transaction((txn) async {
      final rows = await txn.query(
        _table,
        where: 'feed_url = ?',
        whereArgs: [key],
      );
      final current = rows.isEmpty
          ? PodcastDownloadSettings(feedUrl: key)
          : _fromRow(rows.first);
      final next = transform(current);
      if (next.isDefault) {
        await txn.delete(_table, where: 'feed_url = ?', whereArgs: [key]);
      } else {
        await txn.insert(_table, {
          'feed_url': key,
          'auto_download': switch (next.autoDownload) {
            null => null,
            true => 1,
            false => 0,
          },
          'keep_latest': _encodeKeepLatest(next.keepLatest),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
    _bus.notify(const {_table});
  }
}

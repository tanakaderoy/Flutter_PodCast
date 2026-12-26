import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/downloads/data/sqflite_podcast_settings_repository.dart';
import 'package:pod_cast_app/features/downloads/domain/podcast_download_settings.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/test_database.dart';

void main() {
  const feed = 'https://feeds.test/a.xml';
  const httpFeed = 'http://feeds.test/a.xml';
  late Database db;
  late TableChangeBus bus;
  late SqflitePodcastSettingsRepository repo;

  setUp(() async {
    db = await openTestDatabase();
    bus = TableChangeBus();
    repo = SqflitePodcastSettingsRepository(db, bus);
    await db.insert('podcasts', {'feed_url': feed, 'title': 'Show'});
  });

  tearDown(() async {
    await db.close();
    await bus.dispose();
  });

  test(
    'round-trips autoDownload and keepLatest and removes row when default',
    () async {
      expect(await repo.getForPodcast(feed), isNull);

      await repo.setAutoDownload(feed, true);
      expect(
        await repo.getForPodcast(feed),
        const PodcastDownloadSettings(feedUrl: feed, autoDownload: true),
      );

      await repo.setKeepLatest(feed, const KeepLatestSetting.count(5));
      expect(
        await repo.getForPodcast(feed),
        const PodcastDownloadSettings(
          feedUrl: feed,
          autoDownload: true,
          keepLatest: KeepLatestSetting.count(5),
        ),
      );

      await repo.setAutoDownload(feed, null);
      await repo.setKeepLatest(feed, const KeepLatestSetting.all());
      expect(
        await repo.getForPodcast(feed),
        const PodcastDownloadSettings(
          feedUrl: feed,
          keepLatest: KeepLatestSetting.all(),
        ),
      );

      await repo.setKeepLatest(feed, null);
      expect(await repo.getForPodcast(feed), isNull);
      expect(await db.query('podcast_settings'), isEmpty);
    },
  );

  test('canonicalizes feed URLs and notifies watchers', () async {
    final seen = <PodcastDownloadSettings?>[];
    final sub = repo.watchForPodcast(feed).listen(seen.add);
    await pumpEventQueue();
    expect(seen.last, isNull);

    await repo.setAutoDownload(httpFeed, false);
    await pumpEventQueue();
    expect(
      seen.last,
      const PodcastDownloadSettings(feedUrl: feed, autoDownload: false),
    );
    expect(await repo.all(), {
      feed: const PodcastDownloadSettings(feedUrl: feed, autoDownload: false),
    });

    await sub.cancel();
  });
}

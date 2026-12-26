import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/library/data/sqflite_library_repository.dart';
import 'package:pod_cast_app/features/library/domain/opml_service.dart';
import 'package:pod_cast_app/features/podcast/data/feed_fetcher.dart';
import 'package:pod_cast_app/features/podcast/data/sqflite_podcast_repository.dart';
import 'package:pod_cast_app/features/sync/domain/sync_repository.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/test_database.dart';

class _NoopSync implements SyncRepository {
  @override
  Stream<SyncStatus> get status => const Stream.empty();

  @override
  Future<void> syncNow() async {}

  @override
  Future<void> confirmAccount() async {}

  @override
  Future<Result<void>> deleteCloudData() async => const Ok(null);

  @override
  void scheduleSync() {}
}

class _StubFetcher implements FeedFetcher {
  @override
  Future<Result<FeedResponse>> fetch(
    String feedUrl, {
    String? etag,
    String? lastModified,
  }) async => const Ok(
    FeedBody('''
<rss><channel><title>Example Show</title>
<item><guid>e1</guid><title>Ep 1</title><enclosure url="https://cdn.example.com/1.mp3"/></item>
</channel></rss>'''),
  );
}

void main() {
  late Database db;
  late TableChangeBus bus;
  late SqfliteLibraryRepository library;
  late SqflitePodcastRepository podcasts;

  setUp(() async {
    db = await openTestDatabase();
    bus = TableChangeBus();
    library = SqfliteLibraryRepository(db, bus);
    podcasts = SqflitePodcastRepository(
      db,
      _StubFetcher(),
      bus,
      parse: (xml, url) async => const FeedParser().parse(xml, feedUrl: url),
    );
  });

  tearDown(() async {
    await bus.dispose();
    await db.close();
  });

  test('OPML-imported show appears as followed when opened from http iTunes search', () async {
    // 1. Import from OPML (stored as canonical https:// URL).
    final opml = OpmlService(
      library,
      _NoopSync(),
      parse: (xml) async => const OpmlParser().parse(xml),
    );
    final importResult = await opml.importOpml(
      '<opml version="2.0"><body>'
      '<outline title="Example Show" xmlUrl="https://example.com/feed.xml"/>'
      '</body></opml>',
    );
    expect(importResult.valueOrNull!.added, 1);

    // 2. Apple Search returns http:// for the same show.
    final itunes = ItunesClient(
      MockClient(
        (_) async => http.Response('''
{"results":[{
  "collectionId": 99,
  "collectionName": "Example Show",
  "artistName": "Host",
  "feedUrl": "http://example.com/feed.xml",
  "artworkUrl600": "http://img.example.com/art.jpg"
}]}''', 200),
      ),
    );
    final hit = (await itunes.search('example')).valueOrNull!.single;
    expect(hit.feedUrl, 'https://example.com/feed.xml');

    // 3. Even a route built with the raw http URL resolves canonically.
    final route = Uri.parse(
      Routes.podcast('http://example.com/feed.xml', itunesId: hit.itunesId),
    );
    final routedFeedUrl = route.queryParameters['feedUrl']!;
    expect(routedFeedUrl, 'https://example.com/feed.xml');

    // 4. Opening / refreshing / checking subscription uses the same single row.
    await podcasts.ensurePodcast(
      Podcast(
        feedUrl: 'http://example.com/feed.xml',
        itunesId: hit.itunesId,
        title: hit.title,
      ),
    );
    expect(
      await library.watchIsSubscribed('http://example.com/feed.xml').first,
      isTrue,
    );
    expect(
      await podcasts.refresh('http://example.com/feed.xml'),
      isA<Ok<void>>(),
    );
    final rows = await db.query('podcasts');
    expect(rows, hasLength(1));
    expect(rows.single['feed_url'], 'https://example.com/feed.xml');
    expect(rows.single['subscribed'], 1);
  });
}

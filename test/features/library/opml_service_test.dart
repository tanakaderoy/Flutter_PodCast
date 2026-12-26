import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pod_cast_app/core/database/app_database.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/features/library/data/sqflite_library_repository.dart';
import 'package:pod_cast_app/features/library/domain/opml_service.dart';
import 'package:pod_cast_app/features/sync/domain/sync_repository.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/fakes.dart';

class _RecordingSyncRepository implements SyncRepository {
  int scheduleSyncCalls = 0;

  @override
  Stream<SyncStatus> get status => const Stream.empty();

  @override
  Future<void> syncNow() async {}

  @override
  Future<void> confirmAccount() async {}

  @override
  Future<Result<void>> deleteCloudData() async => const Ok(null);

  @override
  void scheduleSync() {
    scheduleSyncCalls++;
  }
}

class _FailingLibraryRepository extends FakeLibraryRepository {
  _FailingLibraryRepository(this.failingUrls);

  final Set<String> failingUrls;

  @override
  Future<void> subscribe(Podcast podcast) async {
    if (failingUrls.contains(podcast.feedUrl)) {
      throw StateError('disk full');
    }
    await super.subscribe(podcast);
  }
}

void main() {
  test(
    'reports added, duplicate, invalid, and failed counts and syncs once',
    () async {
      const existingUrl = 'https://example.com/existing.xml';
      const failUrl = 'https://example.com/fail.xml';
      const newUrl = 'https://example.com/new.xml';
      final library = _FailingLibraryRepository({failUrl})
        ..subscribed[existingUrl] = const Podcast(
          feedUrl: existingUrl,
          title: 'Already Followed',
        );
      final sync = _RecordingSyncRepository();
      final service = OpmlService(
        library,
        sync,
        parse: (xml) async => const OpmlParser().parse(xml),
      );

      const xml =
          '''
<opml version="2.0">
  <body>
    <outline title="Existing" xmlUrl="$existingUrl" />
    <outline title="New Show" xmlUrl="$newUrl" htmlUrl="https://example.com/new" />
    <outline title="Broken Save" xmlUrl="$failUrl" />
    <outline title="Unsafe" xmlUrl="javascript:alert(1)" />
  </body>
</opml>''';

      final progressEvents = <OpmlImportProgress>[];
      final result = await service.importOpml(
        xml,
        onProgress: progressEvents.add,
      );

      expect(result, isA<Ok<OpmlImportSummary>>());
      final summary = result.valueOrNull!;
      expect(summary.added, 1);
      expect(summary.alreadySubscribed, 1);
      expect(summary.failed, const [
        OpmlImportFailure(label: 'Unsafe', url: 'javascript:alert(1)'),
        OpmlImportFailure(label: 'Broken Save', url: failUrl),
      ]);
      expect(library.subscribed.keys, containsAll([existingUrl, newUrl]));
      expect(library.subscribed.containsKey(failUrl), isFalse);
      expect(library.subscribed[newUrl]?.websiteUrl, 'https://example.com/new');
      expect(sync.scheduleSyncCalls, 1);
      expect(
        progressEvents.first,
        const OpmlImportProgress(processed: 0, total: 3),
      );
      expect(
        progressEvents.last,
        const OpmlImportProgress(processed: 3, total: 3),
      );
    },
  );

  test('does not schedule sync when nothing new is added', () async {
    const existingUrl = 'https://example.com/existing.xml';
    final library = FakeLibraryRepository()
      ..subscribed[existingUrl] = const Podcast(
        feedUrl: existingUrl,
        title: 'Existing',
      );
    final sync = _RecordingSyncRepository();
    final service = OpmlService(
      library,
      sync,
      parse: (xml) async => const OpmlParser().parse(xml),
    );

    const xml =
        '<opml version="2.0"><body>'
        '<outline title="Existing" xmlUrl="$existingUrl" />'
        '</body></opml>';
    final result = await service.importOpml(xml);
    expect(
      result.valueOrNull,
      const OpmlImportSummary(added: 0, alreadySubscribed: 1, failed: []),
    );
    expect(sync.scheduleSyncCalls, 0);
  });

  test('imports 250 feeds with periodic event-loop yields and progress', () async {
    final library = FakeLibraryRepository();
    final sync = _RecordingSyncRepository();
    final service = OpmlService(
      library,
      sync,
      // Use real Isolate.run parsing to verify default path as well.
      yieldEvery: 10,
    );

    final outlines = List.generate(
      250,
      (i) =>
          '<outline title="Show $i" xmlUrl="https://feeds.example.com/$i.xml" />',
    ).join('\n');
    final xml = '<opml version="2.0"><body>$outlines</body></opml>';

    var timerTicks = 0;
    final progressEvents = <OpmlImportProgress>[];
    final future = service.importOpml(
      xml,
      onProgress: (p) {
        progressEvents.add(p);
        if (p.processed == 10) {
          // Schedule a zero-delay task; periodic yields let it run mid-import.
          Future<void>.delayed(Duration.zero, () => timerTicks++);
        }
      },
    );

    final result = await future;
    expect(result.valueOrNull?.added, 250);
    expect(result.valueOrNull?.alreadySubscribed, 0);
    expect(result.valueOrNull?.failed, isEmpty);
    expect(library.subscribed, hasLength(250));
    expect(sync.scheduleSyncCalls, 1);
    expect(progressEvents.length, 251);
    expect(timerTicks, 1);
  });

  test(
    'returns ParseFailure on invalid OPML without calling subscribe',
    () async {
      final library = FakeLibraryRepository();
      final sync = _RecordingSyncRepository();
      final service = OpmlService(library, sync);

      final result = await service.importOpml('<not-opml />');
      expect(result.failureOrNull, isA<ParseFailure>());
      expect(library.subscribed, isEmpty);
      expect(sync.scheduleSyncCalls, 0);
    },
  );

  test('export and re-import round-trip with FakeLibraryRepository', () async {
    final fixedNow = DateTime.utc(2026, 12, 24, 15, 0, 0);
    final source = FakeLibraryRepository()
      ..subscribed['https://example.com/a.xml'] = const Podcast(
        feedUrl: 'https://example.com/a.xml',
        title: 'Alpha & Omega',
        websiteUrl: 'https://example.com/a',
      )
      ..subscribed['https://example.com/b.xml'] = const Podcast(
        feedUrl: 'https://example.com/b.xml',
        title: 'Beta <Live>',
      );
    final syncA = _RecordingSyncRepository();
    final exportResult = await OpmlService(
      source,
      syncA,
      clock: () => fixedNow,
    ).exportOpml();
    final xml = exportResult.getOrThrow();
    expect(xml, contains('Thu, 24 Dec 2026 15:00:00 GMT'));

    final target = FakeLibraryRepository();
    final syncB = _RecordingSyncRepository();
    final importResult = await OpmlService(target, syncB).importOpml(xml);
    expect(
      importResult.valueOrNull,
      const OpmlImportSummary(added: 2, alreadySubscribed: 0, failed: []),
    );
    expect(target.subscribed.keys.toSet(), source.subscribed.keys.toSet());
    expect(
      target.subscribed['https://example.com/a.xml']?.title,
      'Alpha & Omega',
    );
    expect(
      target.subscribed['https://example.com/a.xml']?.websiteUrl,
      'https://example.com/a',
    );
    expect(
      target.subscribed['https://example.com/b.xml']?.title,
      'Beta <Live>',
    );
  });

  group('matching existing subscriptions', () {
    Future<OpmlImportSummary> importInto(
      FakeLibraryRepository library,
      String xml,
    ) async =>
        (await OpmlService(library, _RecordingSyncRepository()).importOpml(xml))
            .getOrThrow();

    test('re-importing an export of an http:// subscription adds 0', () async {
      const url = 'http://example.com/feed.xml';
      final library = FakeLibraryRepository()
        ..subscribed[url] = const Podcast(feedUrl: url, title: 'Plain');
      final xml = (await OpmlService(
        library,
        _RecordingSyncRepository(),
      ).exportOpml()).getOrThrow();

      final summary = await importInto(library, xml);

      expect(summary.added, 0);
      expect(summary.alreadySubscribed, 1);
      expect(library.subscribed.keys, [url]);
    });

    test('ignores percent-encoding and host case differences', () async {
      const stored = [
        'https://Example.com/%7eshow/a%2fb.xml',
        'http://example.com:80/my feed.xml',
      ];
      final library = FakeLibraryRepository();
      for (final url in stored) {
        library.subscribed[url] = Podcast(feedUrl: url, title: url);
      }

      final summary = await importInto(
        library,
        '<opml><body>'
        '<outline xmlUrl="https://example.com/~show/a%2Fb.xml"/>'
        '<outline xmlUrl="https://example.com/my%20feed.xml"/>'
        '</body></opml>',
      );

      expect(summary.added, 0);
      expect(summary.alreadySubscribed, 2);
      expect(library.subscribed.keys, stored);
    });
  });

  test('passes only the added feeds to onAdded, in file order', () async {
    const a = 'https://example.com/a.xml';
    const b = 'https://example.com/b.xml';
    const c = 'https://example.com/c.xml';
    const d = 'https://example.com/d.xml';
    final library = _FailingLibraryRepository({c})
      ..subscribed[b] = const Podcast(feedUrl: b, title: 'B');
    final calls = <List<String>>[];

    await OpmlService(library, _RecordingSyncRepository()).importOpml(
      '<opml><body>'
      '<outline xmlUrl="$a"/><outline xmlUrl="$b"/>'
      '<outline xmlUrl="$c"/><outline xmlUrl="$d"/>'
      '</body></opml>',
      onAdded: calls.add,
    );

    expect(calls, [
      [a, d],
    ]);
  });

  test('reports that the parser left entries out', () async {
    final xml =
        '<opml><body>${'<outline text="f">' * (OpmlLimits.maxDepth + 1)}'
        '<outline xmlUrl="https://example.com/deep.xml"/>'
        '${'</outline>' * (OpmlLimits.maxDepth + 1)}</body></opml>';

    final summary = (await OpmlService(
      FakeLibraryRepository(),
      _RecordingSyncRepository(),
    ).importOpml(xml)).getOrThrow();

    expect(summary.truncated, isTrue);
  });

  group('sqflite round-trip', () {
    late Directory tempDir;
    late Database sourceDb;
    late TableChangeBus sourceBus;
    late Database targetDb;
    late TableChangeBus targetBus;

    setUp(() async {
      sqfliteFfiInit();
      tempDir = await Directory.systemTemp.createTemp('opml_roundtrip_');
      sourceDb = await AppDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        path: p.join(tempDir.path, 'source.db'),
      );
      sourceBus = TableChangeBus();
      targetDb = await AppDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        path: p.join(tempDir.path, 'target.db'),
      );
      targetBus = TableChangeBus();
    });

    tearDown(() async {
      await sourceBus.dispose();
      await sourceDb.close();
      await targetBus.dispose();
      await targetDb.close();
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('lists imported shows in file order', () async {
      var now = DateTime.utc(2026, 12, 24);
      final repo = SqfliteLibraryRepository(
        targetDb,
        targetBus,
        clock: () => now = now.add(const Duration(milliseconds: 5)),
      );

      await OpmlService(repo, _RecordingSyncRepository()).importOpml(
        '<opml><body>'
        '<outline title="Zulu" xmlUrl="https://example.com/z.xml"/>'
        '<outline title="Mike" xmlUrl="https://example.com/m.xml"/>'
        '<outline title="Alpha" xmlUrl="https://example.com/a.xml"/>'
        '</body></opml>',
      );

      final stored = await repo.watchSubscriptions().first;
      expect(stored.map((p) => p.title), ['Zulu', 'Mike', 'Alpha']);
    });

    test('exports from SQLite and re-imports into a clean database', () async {
      final sourceRepo = SqfliteLibraryRepository(
        sourceDb,
        sourceBus,
        clock: () => DateTime.utc(2026, 12, 24, 10, 0),
      );
      await sourceRepo.subscribe(
        const Podcast(
          feedUrl: 'https://feeds.example.com/one.xml',
          title: 'Show One & Friends',
          websiteUrl: 'https://example.com/one',
        ),
      );
      await sourceRepo.subscribe(
        const Podcast(
          feedUrl: 'https://feeds.example.com/two.xml',
          title: 'Show "Two" 日本語',
        ),
      );

      final xml = (await OpmlService(
        sourceRepo,
        _RecordingSyncRepository(),
        clock: () => DateTime.utc(2026, 12, 24, 12, 0),
      ).exportOpml()).getOrThrow();

      final targetRepo = SqfliteLibraryRepository(
        targetDb,
        targetBus,
        clock: () => DateTime.utc(2026, 12, 24, 12, 5),
      );
      final targetSync = _RecordingSyncRepository();
      final service = OpmlService(targetRepo, targetSync);

      final firstImport = (await service.importOpml(xml)).getOrThrow();
      expect(firstImport.added, 2);
      expect(firstImport.alreadySubscribed, 0);
      expect(firstImport.failed, isEmpty);
      expect(targetSync.scheduleSyncCalls, 1);

      final stored = await targetRepo.watchSubscriptions().first;
      expect(stored.map((p) => p.feedUrl).toSet(), {
        'https://feeds.example.com/one.xml',
        'https://feeds.example.com/two.xml',
      });
      final one = stored.firstWhere(
        (p) => p.feedUrl == 'https://feeds.example.com/one.xml',
      );
      expect(one.title, 'Show One & Friends');
      expect(one.websiteUrl, 'https://example.com/one');

      // Re-importing the exact same OPML skips all rows and does not sync.
      final secondImport = (await service.importOpml(xml)).getOrThrow();
      expect(secondImport.added, 0);
      expect(secondImport.alreadySubscribed, 2);
      expect(secondImport.failed, isEmpty);
      expect(targetSync.scheduleSyncCalls, 1);
    });
  });
}

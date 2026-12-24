import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pod_cast_app/features/discover/data/charts_repository.dart';
import 'package:pod_cast_app/features/discover/data/file_chart_cache.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';

void main() {
  late Directory dir;
  late FileChartCache cache;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('chart_cache_test');
    cache = FileChartCache(directory: () async => dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  const entry = ChartEntry(
    itunesId: 7,
    title: 'Café ☕',
    author: 'Me',
    artworkUrl: 'https://art.test/7.jpg',
    genres: ['Comedy'],
  );

  group('FileChartCache', () {
    test('returns what was written, per storefront and genre', () async {
      await cache.write('GB', null, [entry]);
      await cache.write('GB', 1303, [chartEntry(2)]);
      expect(await cache.read('GB', null), [entry]);
      expect(await cache.read('GB', 1303), [chartEntry(2)]);
      expect(await cache.read('US', null), isNull);
      expect(await cache.read('GB', 1489), isNull);
    });

    test('replaces an older chart', () async {
      await cache.write('US', null, [entry]);
      await cache.write('US', null, [chartEntry(2)]);
      expect(await cache.read('US', null), [chartEntry(2)]);
    });

    test('concurrent writes of one chart do not corrupt it', () async {
      final charts = [
        for (var n = 1; n <= 20; n++)
          [for (var i = 0; i < (n.isOdd ? 200 : 2); i++) chartEntry(n)],
      ];
      await Future.wait([
        for (final chart in charts) cache.write('US', null, chart),
      ]);
      expect(await cache.read('US', null), charts.last);
    });

    test('ignores a corrupt file', () async {
      for (final junk in ['{', '{}', '[{"id":"x"}]', '[]']) {
        File(p.join(dir.path, 'US_all.json')).writeAsStringSync(junk);
        expect(await cache.read('US', null), isNull, reason: junk);
      }
    });

    test('does not throw when storage is unavailable', () async {
      final broken = FileChartCache(
        directory: () async => throw const FileSystemException('no disk'),
      );
      await broken.write('US', null, [entry]);
      expect(await broken.read('US', null), isNull);
    });
  });

  group('ChartsRepository', () {
    late FakeItunesApi api;
    late ChartsRepository repository;

    setUp(() {
      api = FakeItunesApi(charts: const Ok([entry]));
      repository = ChartsRepository(api, cache, country: 'GB');
    });

    /// The repository doesn't wait for the cache write.
    Future<void> saved() async {
      while (await cache.read('GB', null) == null) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    test('serves the saved chart when the network is gone', () async {
      final fresh = (await repository.load()).getOrThrow();
      expect(fresh.stale, isFalse);
      await saved();

      api.charts = const Err(NetworkFailure('offline'));
      final offline = (await repository.load()).getOrThrow();
      expect(offline.stale, isTrue);
      expect(offline.entries, [entry]);
    });

    test('keeps the saved chart over an empty answer', () async {
      await repository.load();
      await saved();
      api.charts = const Ok([]);
      final charts = (await repository.load()).getOrThrow();
      expect(charts.stale, isTrue);
      expect(charts.entries, [entry]);
    });

    test('reports the failure with nothing saved', () async {
      api.charts = const Err(NetworkFailure('offline'));
      final result = await repository.load(genreId: 1303);
      expect(result.failureOrNull, isA<NetworkFailure>());
    });
  });
}

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/features/library/domain/imported_feed_refresher.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';

class _GatedPodcastRepository extends FakePodcastRepository {
  final pending = <String, Completer<Result<void>>>{};
  final started = <String>[];

  @override
  Future<Result<void>> refresh(String feedUrl) {
    started.add(feedUrl);
    return (pending[feedUrl] = Completer()).future;
  }

  void finish(String url, [Result<void> result = const Ok(null)]) =>
      pending.remove(url)!.complete(result);
}

void main() {
  final urls = [for (var i = 0; i < 10; i++) 'https://example.com/$i.xml'];

  test('fetches at most `concurrency` feeds at once', () async {
    final repo = _GatedPodcastRepository();
    final done = ImportedFeedRefresher(repo, concurrency: 3).refresh(urls);

    expect(repo.started, urls.take(3));
    while (repo.pending.isNotEmpty) {
      expect(repo.pending.length, lessThanOrEqualTo(3));
      repo.finish(repo.pending.keys.first);
      await pumpEventQueue();
    }

    expect(await done, 0);
    expect(repo.started, urls);
  });

  test('counts failures, including throws, and carries on', () async {
    final repo = _GatedPodcastRepository();
    final done = ImportedFeedRefresher(
      repo,
      concurrency: 1,
    ).refresh([...urls.take(3)]);

    repo.finish(urls[0], const Err(NetworkFailure('offline')));
    await pumpEventQueue();
    repo.pending.remove(urls[1])!.completeError(StateError('disk full'));
    await pumpEventQueue();
    repo.finish(urls[2]);

    expect(await done, 2);
    expect(repo.started, urls.take(3));
  });

  test('does nothing for an empty list', () async {
    final repo = _GatedPodcastRepository();
    expect(await ImportedFeedRefresher(repo).refresh(const []), 0);
    expect(repo.started, isEmpty);
  });
}

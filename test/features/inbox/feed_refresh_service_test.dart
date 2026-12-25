import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/features/inbox/domain/feed_refresh_service.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';

String _feed(int n) => 'https://feeds.test/$n.xml';

/// Holds every refresh until released, counting how many run at once.
class _GatedPodcasts extends FakePodcastRepository {
  final gates = <String, Completer<Result<void>>>{};
  var running = 0;
  var peak = 0;

  @override
  Future<Result<void>> refresh(String feedUrl) async {
    running++;
    if (running > peak) peak = running;
    final result = await (gates[feedUrl] = Completer()).future;
    running--;
    return result;
  }

  Future<void> release(
    String feedUrl, [
    Result<void> result = const Ok(null),
  ]) async {
    gates[feedUrl]!.complete(result);
    await pumpEventQueue();
  }
}

/// Fails one feed with a [Failure] and throws for another.
class _FailingPodcasts extends FakePodcastRepository {
  final asked = <String>[];

  @override
  Future<Result<void>> refresh(String feedUrl) async {
    asked.add(feedUrl);
    if (feedUrl == _feed(1)) throw StateError('broken');
    if (feedUrl == _feed(2)) return const Err(NetworkFailure('offline'));
    return const Ok(null);
  }
}

FakeLibraryRepository _following(int count) {
  final library = FakeLibraryRepository();
  for (var i = 1; i <= count; i++) {
    unawaited(library.subscribe(Podcast(feedUrl: _feed(i), title: 'Show $i')));
  }
  return library;
}

void main() {
  final at = <DateTime>[];
  setUp(at.clear);

  FeedRefreshService service(
    FakeLibraryRepository library,
    FakePodcastRepository podcasts, [
    FakeInboxRepository? inbox,
  ]) => FeedRefreshService(
    library: library,
    podcasts: podcasts,
    inbox: inbox ?? FakeInboxRepository(),
    onRefreshed: (t) async => at.add(t),
    clock: () => DateTime.utc(2026, 1, 10),
  );

  test('refreshes at most four feeds at once and reports progress', () async {
    final podcasts = _GatedPodcasts();
    final progress = <(int, int)>[];
    final run = service(
      _following(10),
      podcasts,
    ).refreshAll(onProgress: (done, total) => progress.add((done, total)));
    await pumpEventQueue();
    expect(podcasts.running, 4);

    while (podcasts.gates.values.any((g) => !g.isCompleted)) {
      final next = podcasts.gates.entries.firstWhere(
        (e) => !e.value.isCompleted,
      );
      await podcasts.release(next.key);
    }
    final summary = await run;

    expect(podcasts.peak, 4);
    expect(summary.total, 10);
    expect(summary.failed, 0);
    expect(progress.first, (0, 10));
    expect(progress.last, (10, 10));
    expect(at, hasLength(1));
  });

  test('a failing feed does not stop the others', () async {
    final podcasts = _FailingPodcasts();
    final summary = await service(_following(6), podcasts).refreshAll();

    expect(podcasts.asked, hasLength(6));
    expect(summary.failed, 2);
    expect(summary.failure, isA<NetworkFailure>());
    expect(at, hasLength(1));
  });

  test('the refresh time is not recorded when every feed fails', () async {
    final podcasts = FakePodcastRepository()
      ..refreshResult = const Err(NetworkFailure('offline'));
    final summary = await service(_following(3), podcasts).refreshAll();

    expect(summary.failed, 3);
    expect(at, isEmpty);
  });

  test('a first fetch reports no new episodes', () async {
    const found = NewEpisode(id: 'a', title: 'A', podcastTitle: 'Show');
    final inbox = FakeInboxRepository()
      ..unfetched.add(_feed(1))
      ..added[_feed(1)] = [found]
      ..added[_feed(2)] = [found];
    final summary = await service(
      _following(2),
      FakePodcastRepository(),
      inbox,
    ).refreshAll();

    expect(summary.newEpisodes, [found]);
  });

  test('stops starting feeds when asked to', () async {
    final podcasts = FakePodcastRepository();
    final summary = await service(
      _following(8),
      podcasts,
    ).refreshAll(shouldStop: () => podcasts.refreshes >= 4);

    expect(podcasts.refreshes, 4);
    expect(summary.total, 8);
  });

  test('flags what it finds as new', () async {
    const found = NewEpisode(id: 'a', title: 'A', podcastTitle: 'Show');
    final inbox = FakeInboxRepository()..added[_feed(1)] = const [found];
    await service(_following(1), FakePodcastRepository(), inbox).refreshAll();

    expect(inbox.fresh, {'a'});
  });
}

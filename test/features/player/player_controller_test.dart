import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';

const feed = 'https://feeds.test/a.xml';

void main() {
  late FakePlaybackEngine engine;
  late FakeProgressStore store;
  late FakePodcastRepository repo;
  late ProviderContainer c;

  setUp(() {
    engine = FakePlaybackEngine();
    store = FakeProgressStore();
    repo = FakePodcastRepository()
      ..put(const Podcast(feedUrl: feed, title: 'Show'), [
        testEpisode(feed, 1),
        testEpisode(feed, 2),
      ]);
    c = ProviderContainer.test(
      overrides: [
        playbackEngineProvider.overrideWithValue(engine),
        progressStoreProvider.overrideWithValue(store),
        podcastRepositoryProvider.overrideWithValue(repo),
      ],
    );
  });

  EpisodeState saved(String id, int seconds, {bool played = false}) =>
      EpisodeState(
        episodeId: id,
        feedUrl: feed,
        position: Duration(seconds: seconds),
        played: played,
        updatedAt: DateTime.utc(2026),
        lastPlayedAt: DateTime.utc(2026),
      );

  test('playEpisode resumes from the saved position', () async {
    final id = testEpisode(feed, 1).id;
    store.states[id] = saved(id, 90);
    await c.read(playerControllerProvider.notifier).playEpisode(id);
    expect(engine.calls, ['playEpisode:$id']);
    expect(engine.lastStartAt, const Duration(seconds: 88));
    expect(engine.currentNowPlaying!.podcast!.title, 'Show');
  });

  test('played episodes start from the beginning', () async {
    final id = testEpisode(feed, 1).id;
    store.states[id] = saved(id, 90, played: true);
    await c.read(playerControllerProvider.notifier).playEpisode(id);
    expect(engine.lastStartAt, isNull);
  });

  test('toggleEpisode pauses the loaded episode, starts another', () async {
    final ctrl = c.read(playerControllerProvider.notifier);
    final one = testEpisode(feed, 1).id;
    final two = testEpisode(feed, 2).id;
    await ctrl.toggleEpisode(one);
    await ctrl.toggleEpisode(one);
    expect(engine.calls.last, 'pause');
    await ctrl.toggleEpisode(one);
    expect(engine.calls.last, 'play');
    await ctrl.toggleEpisode(two);
    expect(engine.calls.last, 'playEpisode:$two');
  });

  test('restores the last played episode paused on first use', () async {
    final ep = testEpisode(feed, 2);
    store.last = (ep, null, saved(ep.id, 42));
    c.read(playerControllerProvider);
    await c.read(playerControllerProvider.notifier).restored;
    // Restoring must not load audio: that needs the network.
    expect(engine.calls, ['restoreEpisode:${ep.id}']);
    expect(engine.currentNowPlaying?.episode.id, ep.id);
    expect(engine.currentSnapshot.playing, isFalse);
    expect(engine.currentSnapshot.position, const Duration(seconds: 40));
  });

  test('restores a played episode at the start', () async {
    final ep = testEpisode(feed, 2);
    store.last = (ep, null, saved(ep.id, 42, played: true));
    await c.read(playerControllerProvider.notifier).restored;
    expect(engine.currentSnapshot.position, Duration.zero);
  });

  test('episodePlayStatusProvider follows the engine', () async {
    final id = testEpisode(feed, 1).id;
    final sub = c.listen(episodePlayStatusProvider(id), (_, _) {});
    await c.read(playerControllerProvider.notifier).playEpisode(id);
    await pumpEventQueue();
    expect(sub.read(), EpisodePlayStatus.playing);
    await engine.pause();
    await pumpEventQueue();
    expect(sub.read(), EpisodePlayStatus.paused);
    expect(
      c.read(episodePlayStatusProvider(testEpisode(feed, 2).id)),
      EpisodePlayStatus.idle,
    );
  });

  test(
    'episodePlayStatusProvider shows a loading episode as loading',
    () async {
      final id = testEpisode(feed, 1).id;
      final sub = c.listen(episodePlayStatusProvider(id), (_, _) {});
      await c.read(playerControllerProvider.notifier).playEpisode(id);
      engine.emit(
        engine.currentSnapshot.copyWith(processing: PlayerProcessing.loading),
      );
      await pumpEventQueue();
      expect(sub.read(), EpisodePlayStatus.loading);
      await engine.pause();
      await pumpEventQueue();
      expect(sub.read(), EpisodePlayStatus.paused);
    },
  );

  test('seek and save commands reach the engine', () async {
    final ctrl = c.read(playerControllerProvider.notifier);
    await ctrl.seekBy(const Duration(seconds: 30));
    await ctrl.seekTo(const Duration(seconds: 5));
    await ctrl.saveProgressNow();
    expect(engine.calls, [
      'seekBy:0:00:30.000000',
      'seek:0:00:05.000000',
      'save',
    ]);
  });

  group('leaveDownloadedFile', () {
    test('reloads the loaded episode at the same position and state', () async {
      final ep = testEpisode(feed, 1);
      await engine.playEpisode(ep, autoplay: true);
      engine.emit(
        engine.currentSnapshot.copyWith(position: const Duration(seconds: 42)),
      );
      engine.calls.clear();
      await leaveDownloadedFile(engine, ep.id);
      expect(engine.calls, ['playEpisode:${ep.id}']);
      expect(engine.lastStartAt, const Duration(seconds: 42));
      expect(engine.lastAutoplay, isTrue);
    });

    test('stops playback when the stream cannot load', () async {
      final ep = testEpisode(feed, 1);
      await engine.playEpisode(ep, autoplay: true);
      engine.calls.clear();
      engine.playError = StateError('offline');
      await leaveDownloadedFile(engine, ep.id);
      expect(engine.calls, contains('stop'));
    });

    test('ignores other episodes', () async {
      await engine.playEpisode(testEpisode(feed, 1));
      engine.calls.clear();
      await leaveDownloadedFile(engine, testEpisode(feed, 2).id);
      expect(engine.calls, isEmpty);
    });
  });

  test(
    'playEpisodeAt throws for unknown episodes, tryPlayEpisodeAt is false',
    () async {
      final ctrl = c.read(playerControllerProvider.notifier);
      await expectLater(
        ctrl.playEpisodeAt('missing', const Duration(seconds: 5)),
        throwsA(isA<PlaybackUnavailable>()),
      );
      expect(
        await ctrl.tryPlayEpisodeAt('missing', const Duration(seconds: 5)),
        isFalse,
      );
      expect(engine.calls, isEmpty);
    },
  );
}

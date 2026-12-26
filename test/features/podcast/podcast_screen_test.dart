import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/features/player/presentation/mini_player.dart';
import 'package:pod_cast_app/features/player/presentation/now_playing_screen.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const feed = 'https://feeds.test/show.xml';

void main() {
  testWidgets('shows header and episodes; refreshes when stale', (
    tester,
  ) async {
    final repo = FakePodcastRepository()
      ..put(const Podcast(feedUrl: feed, title: 'My Show', author: 'Me'), [
        testEpisode(feed, 1),
        testEpisode(feed, 2),
      ]);
    final c = await pumpApp(tester, podcasts: repo);
    unawaited(routerOf(c).push(Routes.podcast(feed)));
    await settle(tester);
    expect(find.text('My Show'), findsWidgets);
    expect(find.text('Episode 1'), findsOneWidget);
    expect(find.text('Episode 2'), findsOneWidget);
    expect(repo.refreshes, 1);

    await tester.tap(find.text('Episode 2'));
    await settle(tester);
    expect(find.text('Play'), findsOneWidget);
  });

  testWidgets('time left uses the measured length, not the feed one', (
    tester,
  ) async {
    final e = testEpisode(feed, 1);
    final repo = FakePodcastRepository()
      ..put(const Podcast(feedUrl: feed, title: 'My Show'), [e]);
    repo.episodes[feed] = [
      EpisodeWithState(
        e,
        EpisodeState(
          episodeId: e.id,
          feedUrl: feed,
          position: const Duration(minutes: 10),
          duration: const Duration(minutes: 40),
          updatedAt: DateTime.utc(2026),
        ),
      ),
    ];
    final c = await pumpApp(tester, podcasts: repo);
    unawaited(routerOf(c).push(Routes.podcast(feed)));
    await settle(tester);

    expect(find.text('30 min left'), findsOneWidget);
  });

  testWidgets('shows an error with Retry when the first load fails', (
    tester,
  ) async {
    final repo = FakePodcastRepository()
      ..refreshResult = const Err(NetworkFailure('down'));
    final c = await pumpApp(tester, podcasts: repo);
    unawaited(routerOf(c).push(Routes.podcast(feed)));
    await settle(tester);
    expect(find.text("You're offline"), findsOneWidget);
    repo
      ..refreshResult = const Ok(null)
      ..put(const Podcast(feedUrl: feed, title: 'Back'), [
        testEpisode(feed, 1),
      ]);
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(find.text('Episode 1'), findsOneWidget);
    expect(repo.refreshes, 2);
  });

  FakePodcastRepository oneShow() => FakePodcastRepository()
    ..put(const Podcast(feedUrl: feed, title: 'My Show'), [
      testEpisode(feed, 1),
    ]);

  testWidgets('podcast detail keeps the nav bar and mini player visible', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    final c = await pumpApp(tester, podcasts: oneShow(), engine: engine);
    await engine.playEpisode(testEpisode(feed, 1), autoplay: false);
    unawaited(routerOf(c).push(Routes.podcast(feed)));
    await settle(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(MiniPlayer), findsOneWidget);
  });

  testWidgets('episode Play starts playback and opens Now Playing', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    final repo = oneShow();
    final c = await pumpApp(tester, podcasts: repo, engine: engine);
    final id = testEpisode(feed, 1).id;
    unawaited(routerOf(c).push(Routes.episode(id)));
    await settle(tester);
    expect(find.byType(NavigationBar), findsOneWidget);

    await tester.tap(find.text('Play'));
    await settle(tester);
    expect(engine.calls, contains('playEpisode:$id'));
    expect(find.byType(NowPlayingScreen), findsOneWidget);
  });

  testWidgets('a failing engine shows a snackbar and stays put', (
    tester,
  ) async {
    final engine = FakePlaybackEngine()..playError = Exception('no audio');
    final c = await pumpApp(tester, podcasts: oneShow(), engine: engine);
    unawaited(routerOf(c).push(Routes.episode(testEpisode(feed, 1).id)));
    await settle(tester);

    await tester.tap(find.text('Play'));
    await settle(tester);
    expect(find.text("Couldn't play this episode."), findsOneWidget);
    expect(find.byType(NowPlayingScreen), findsNothing);
  });
}

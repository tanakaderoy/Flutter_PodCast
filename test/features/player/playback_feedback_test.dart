import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/presentation/mini_player.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const _feed = 'https://feeds.test/a.xml';

void main() {
  final episode = testEpisode(_feed, 1);
  late FakePlaybackEngine engine;
  late FakePodcastRepository podcasts;

  setUp(() {
    engine = FakePlaybackEngine();
    podcasts = FakePodcastRepository()
      ..put(const Podcast(feedUrl: _feed, title: 'Show'), [episode]);
  });

  testWidgets('a loading episode says so, then says Playing', (tester) async {
    await pumpApp(
      tester,
      engine: engine,
      podcasts: podcasts,
      initialLocation: Routes.podcast(_feed),
    );
    await settle(tester);
    await engine.playEpisode(episode);
    engine.emit(
      engine.currentSnapshot.copyWith(processing: PlayerProcessing.loading),
    );
    await settle(tester);
    final row = find.byType(EpisodeRow);
    Finder inRow(Finder f) => find.descendant(of: row, matching: f);
    expect(inRow(find.text('Loading')), findsOneWidget);
    expect(inRow(find.byType(EpisodeLoadingIcon)), findsOneWidget);
    expect(inRow(find.text('Playing')), findsNothing);

    engine.emit(
      engine.currentSnapshot.copyWith(processing: PlayerProcessing.ready),
    );
    await settle(tester);
    expect(inRow(find.text('Playing')), findsOneWidget);
    expect(inRow(find.byType(EpisodeLoadingIcon)), findsNothing);
  });

  group('playback error', () {
    const message = 'Playback stopped. Check your connection and try again.';

    Future<void> fail(WidgetTester tester) async {
      engine.emit(
        engine.currentSnapshot.copyWith(playing: false, failed: true),
      );
      await settle(tester);
    }

    testWidgets('mini player says so, snackbar retries in one tap', (
      tester,
    ) async {
      await pumpApp(tester, engine: engine);
      await engine.playEpisode(
        episode,
        podcast: const Podcast(feedUrl: _feed, title: 'Show'),
      );
      await settle(tester);
      await fail(tester);
      expect(find.text(message), findsOneWidget);
      final mini = find.byType(MiniPlayer);
      expect(
        find.descendant(of: mini, matching: find.text('Playback stopped')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: mini, matching: find.byTooltip('Play')),
        findsOneWidget,
      );
      engine.calls.clear();
      await tester.tap(find.text('Retry'));
      expect(engine.calls, ['play']);
      engine.emit(engine.currentSnapshot.copyWith(failed: false));
      await settle(tester);
      expect(find.text('Playback stopped'), findsNothing);
      expect(find.text('Show'), findsOneWidget);
    });

    Future<void> start(WidgetTester tester) async {
      await pumpApp(tester, engine: engine);
      await engine.playEpisode(episode);
      await settle(tester);
    }

    Future<void> recover(WidgetTester tester) async {
      engine.emit(
        engine.currentSnapshot.copyWith(playing: true, failed: false),
      );
      await settle(tester);
      // The exit animation starts a frame later.
      await settle(tester);
    }

    testWidgets('the snackbar goes away when playback recovers', (
      tester,
    ) async {
      await start(tester);
      await fail(tester);
      expect(find.byType(SnackBar), findsOneWidget);
      await recover(tester);
      expect(find.byType(SnackBar), findsNothing);
      // And comes back for the next error.
      await fail(tester);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('dismissing the snackbar, then recovering is fine', (
      tester,
    ) async {
      await start(tester);
      await fail(tester);
      await tester.drag(find.byType(SnackBar), const Offset(0, 200));
      await settle(tester);
      expect(find.byType(SnackBar), findsNothing);
      await recover(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('recovering keeps another snackbar and drops the queued one', (
      tester,
    ) async {
      await start(tester);
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
          .showSnackBar(const SnackBar(content: Text('Something else')));
      await settle(tester);
      await fail(tester);
      await recover(tester);
      expect(find.text('Something else'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await settle(tester);
      await settle(tester);
      await settle(tester);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
    });

    for (final size in [const Size(412, 892), const Size(892, 412)]) {
      testWidgets('Now Playing swaps the scrubber for a card at $size', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpApp(
          tester,
          engine: engine,
          initialLocation: Routes.player,
          size: size,
        );
        await engine.playEpisode(episode);
        await settle(tester);
        await fail(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(Slider), findsNothing);
        // The card only, not a snackbar as well.
        expect(find.text(message), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        engine.calls.clear();
        await tester.ensureVisible(find.text('Retry'));
        await tester.pump();
        await tester.tap(find.text('Retry'));
        expect(engine.calls, ['play']);
        engine.emit(engine.currentSnapshot.copyWith(failed: false));
        await settle(tester);
        expect(find.byType(Slider), findsOneWidget);
      });
    }
  });
}

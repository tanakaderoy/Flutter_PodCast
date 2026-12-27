import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/downloads/domain/download_engine.dart';
import 'package:pod_cast_app/features/downloads/domain/download_manager.dart';
import 'package:pod_cast_app/features/player/presentation/mini_player.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:pod_cast_app/ui/components/subscribe_button.dart';
import 'package:podcast_core/podcast_core.dart';

import '../helpers/fakes.dart';
import '../helpers/haptics.dart';
import '../helpers/pump_app.dart';

const _feed = 'https://feeds.test/show.xml';
const _show = Podcast(feedUrl: _feed, title: 'My Show');

void main() {
  late FakeDownloadEngine downloadEngine;
  late FakeDownloadFiles files;
  late Episode episode;

  setUp(() {
    downloadEngine = FakeDownloadEngine();
    files = FakeDownloadFiles();
    episode = testEpisode(_feed, 1);
  });

  Future<void> openShow(WidgetTester tester, {bool haptics = true}) async {
    final podcasts = FakePodcastRepository()
      ..stale = false
      ..put(_show, [episode]);
    final c = await pumpApp(
      tester,
      podcasts: podcasts,
      downloads: FakeDownloadRepository()..feeds[episode.id] = _feed,
      downloadEngine: downloadEngine,
      downloadFiles: files,
      store: InMemoryKeyValueStore(
        onboardingDone: true,
        values: {
          'haptic_feedback': haptics,
          'last_feed_refresh_at': DateTime.now().millisecondsSinceEpoch,
        },
      ),
    );
    await c.read(downloadManagerProvider).start();
    unawaited(routerOf(c).push(Routes.podcast(_feed)));
    await settle(tester);
  }

  Future<void> completeDownload(WidgetTester tester) async {
    files.sizes['/files/${DownloadManager.relativePathFor(episode)}'] = 2000;
    downloadEngine.emit(
      EngineStatus(downloadEngine.requests.single.taskId, EngineState.complete),
    );
    await settle(tester);
  }

  testWidgets('download start and completion are felt', (tester) async {
    await openShow(tester);
    final log = recordHaptics(tester);
    await tester.tap(find.byTooltip('Download episode'));
    await settle(tester);
    expect(log, [clickHaptic]);

    await completeDownload(tester);
    expect(log, [clickHaptic, heavyHaptic]);
  });

  testWidgets('follow, unfollow and row long press', (tester) async {
    await openShow(tester);
    final log = recordHaptics(tester);

    await tester.tap(find.byType(SubscribeButton));
    await settle(tester);
    expect(log, [heavyHaptic]);

    await tester.tap(find.byType(SubscribeButton));
    await settle(tester);
    expect(log, [heavyHaptic, clickHaptic]);

    log.clear();
    await tester.longPress(find.byType(EpisodeRow));
    await settle(tester);
    expect(log, [heavyHaptic]);
  });

  testWidgets('download and cancel from the actions sheet', (tester) async {
    await openShow(tester);
    final log = recordHaptics(tester);
    for (final action in ['Download', 'Cancel download']) {
      await tester.longPress(find.byType(EpisodeRow));
      await settle(tester);
      log.clear();
      await tester.tap(find.widgetWithText(ListTile, action));
      await settle(tester);
      expect(log, [clickHaptic], reason: action);
    }
  });

  testWidgets('play chip and tabs', (tester) async {
    await openShow(tester);
    final log = recordHaptics(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(EpisodeRow),
        matching: find.byIcon(Icons.play_arrow_rounded),
      ),
    );
    await settle(tester);
    expect(log, [clickHaptic]);

    log.clear();
    await tester.tap(find.text('Library').last);
    await settle(tester);
    expect(log, [tickHaptic]);
  });

  testWidgets('mini-player skip and play/pause', (tester) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine);
    await engine.playEpisode(testEpisode('f', 1));
    await settle(tester);
    final log = recordHaptics(tester);
    final mini = find.byType(MiniPlayer);

    await tester.tap(
      find.descendant(
        of: mini,
        matching: find.byTooltip('Skip forward 30 seconds'),
      ),
    );
    await tester.tap(
      find.descendant(of: mini, matching: find.byTooltip('Pause')),
    );
    await settle(tester);
    expect(log, [clickHaptic, clickHaptic]);
  });

  testWidgets('switched off, nothing vibrates, long presses included', (
    tester,
  ) async {
    await openShow(tester, haptics: false);
    final log = recordHaptics(tester);

    await tester.tap(find.byType(SubscribeButton));
    await settle(tester);
    await tester.tap(find.byTooltip('Download episode'));
    await settle(tester);
    await completeDownload(tester);
    await tester.longPress(find.byType(EpisodeRow));
    await settle(tester);
    await tester.tapAt(const Offset(10, 10));
    await settle(tester);
    // The framework vibrates for tooltips unless the theme turns it off.
    await tester.longPress(find.byTooltip('Downloaded, tap to delete'));
    await settle(tester);

    expect(log, isEmpty);
  });
}

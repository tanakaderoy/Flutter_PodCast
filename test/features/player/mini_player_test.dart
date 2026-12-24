import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/features/player/presentation/mini_player.dart';
import 'package:pod_cast_app/features/player/presentation/now_playing_screen.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  testWidgets('appears when something is loaded and toggles playback', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine);
    expect(find.byType(Card), findsNothing);
    expect(find.text('Episode 1'), findsNothing);

    await engine.playEpisode(
      testEpisode('f', 1),
      podcast: const Podcast(feedUrl: 'f', title: 'My Show'),
    );
    await settle(tester);
    final mini = find.byType(MiniPlayer);
    expect(
      find.descendant(of: mini, matching: find.text('Episode 1')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: mini, matching: find.text('My Show')),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(of: mini, matching: find.byTooltip('Pause')),
    );
    await settle(tester);
    expect(engine.calls.last, 'pause');
    expect(
      find.descendant(of: mini, matching: find.byTooltip('Play')),
      findsOneWidget,
    );
  });

  testWidgets('tapping the mini-player opens Now Playing', (tester) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine);
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.text('Episode 1'),
      ),
    );
    await settle(tester);
    expect(find.byTooltip('Close player'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
  });

  testWidgets('dragging the mini-player far enough up opens Now Playing', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine);
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);

    await tester.drag(find.byType(MiniPlayer), const Offset(0, -450));
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsOneWidget);
  });

  testWidgets('a short drag springs back without opening', (tester) async {
    final engine = FakePlaybackEngine();
    await pumpApp(tester, engine: engine);
    await engine.playEpisode(testEpisode('f', 1), autoplay: false);
    await settle(tester);

    await tester.drag(find.byType(MiniPlayer), const Offset(0, -60));
    await settle(tester);
    expect(find.byType(NowPlayingScreen), findsNothing);
    expect(find.byType(MiniPlayer), findsOneWidget);
  });
}

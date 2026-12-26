import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/features/player/presentation/mini_player.dart';
import 'package:pod_cast_app/features/player/presentation/now_playing_screen.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';
import 'package:pod_cast_app/features/podcast/presentation/podcast_screen.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const _show = Podcast(feedUrl: 'f', title: 'The Show');

/// Portrait and landscape, below and above 600dp.
const _sizes = {
  'portrait': Size(412, 915),
  'wide portrait': Size(800, 1200),
  'narrow landscape': Size(560, 360),
  'wide landscape': Size(915, 412),
};

/// The full app on the Library tab, playing an episode of [_show] with Now
/// Playing expanded.
Future<(ProviderContainer, FakePlaybackEngine)> _expanded(
  WidgetTester tester, {
  Size size = const Size(412, 915),
  String location = Routes.library,
}) async {
  final engine = FakePlaybackEngine();
  final episode = testEpisode('f', 1);
  final c = await pumpApp(
    tester,
    engine: engine,
    podcasts: FakePodcastRepository()..put(_show, [episode]),
    size: size,
  );
  routerOf(c).go(location);
  await settle(tester);
  await engine.playEpisode(episode, podcast: _show);
  await settle(tester);
  await _expand(tester, c);
  return (c, engine);
}

Future<void> _expand(WidgetTester tester, ProviderContainer c) async {
  c.read(playerPanelProvider.notifier).expand();
  await settle(tester);
  expect(find.byType(NowPlayingScreen), findsOneWidget);
}

Finder _inPlayer(String text) => find.descendant(
  of: find.byType(NowPlayingScreen),
  matching: find.text(text),
);

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(_inPlayer(text));
  await settle(tester);
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await settle(tester);
}

void main() {
  for (final MapEntry(key: name, value: size) in _sizes.entries) {
    for (final text in ['Episode 1', 'The Show']) {
      testWidgets('$name: tapping "$text" opens the show; back returns', (
        tester,
      ) async {
        final (_, engine) = await _expanded(tester, size: size);
        final calls = [...engine.calls];
        final target = find.ancestor(
          of: _inPlayer(text),
          matching: find.byType(InkWell),
        );
        expect(tester.getSize(target).height, greaterThanOrEqualTo(48));

        await _tap(tester, text);

        expect(find.byType(NowPlayingScreen), findsNothing);
        expect(find.byType(MiniPlayer), findsOneWidget);
        expect(find.byType(PodcastScreen), findsOneWidget);
        expect(engine.calls, calls);
        expect(engine.currentSnapshot.playing, isTrue);

        await _back(tester);
        expect(find.byType(PodcastScreen), findsNothing);
        expect(find.byType(NowPlayingScreen), findsNothing);
      });
    }
  }

  testWidgets('a show already on top is not pushed again', (tester) async {
    final (c, _) = await _expanded(tester);
    await _tap(tester, 'The Show');
    await _expand(tester, c);

    await _tap(tester, 'Episode 1');

    expect(find.byType(NowPlayingScreen), findsNothing);
    expect(find.byType(PodcastScreen), findsOneWidget);
    await _back(tester);
    expect(find.byType(PodcastScreen), findsNothing);
  });

  testWidgets('opens on the current tab, over its pages', (tester) async {
    final (c, _) = await _expanded(tester);
    c.read(playerPanelProvider.notifier).collapse();
    await settle(tester);
    final episodePage = Routes.episode(
      testEpisode('f', 1).id,
      base: Routes.library,
    );
    unawaited(routerOf(c).push(episodePage));
    await settle(tester);
    await _expand(tester, c);

    await _tap(tester, 'The Show');

    final top = routerOf(c).state.uri;
    expect(top.path, '${Routes.library}${Routes.podcastPath}');
    await _back(tester);
    expect(routerOf(c).state.uri.toString(), episodePage);
  });

  testWidgets('a pull that starts on the title only closes the player', (
    tester,
  ) async {
    for (final size in [_sizes['portrait']!, _sizes['wide landscape']!]) {
      await _expanded(tester, size: size);

      await tester.drag(_inPlayer('Episode 1'), Offset(0, size.height * 0.8));
      await settle(tester);

      expect(find.byType(NowPlayingScreen), findsNothing);
      expect(find.byType(PodcastScreen), findsNothing);
      expect(find.byKey(playerPanelKey), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('the title is a button that opens the show', (tester) async {
    final handle = tester.ensureSemantics();
    await _expanded(tester);

    expect(
      tester.getSemantics(_inPlayer('Episode 1')),
      isSemantics(
        label: 'Episode 1\nThe Show',
        isButton: true,
        hasTapAction: true,
        onTapHint: 'open show',
      ),
    );
    handle.dispose();
  });
}

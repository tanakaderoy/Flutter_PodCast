import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/core/theme/app_theme.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/features/podcast/presentation/episode_actions.dart';
import 'package:pod_cast_app/features/podcast/presentation/episode_screen.dart';
import 'package:pod_cast_app/l10n/gen/app_localizations.dart';
import 'package:pod_cast_app/ui/components/timestamp_text.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';

const feed = 'https://feeds.test/show.xml';

void main() {
  Future<(FakePlaybackEngine, Episode)> pump(
    WidgetTester tester, {
    bool current = false,
    String? html,
    List<Uri>? opened,
  }) async {
    final base = testEpisode(feed, 1);
    final episode = base.copyWith(
      contentHtml:
          html ??
          '<p>0:00 Intro<br>12:34 Main topic<br>Call at 10:30 AM<br>'
              '99:00 beyond the end</p>',
    );
    final repo = FakePodcastRepository()
      ..put(const Podcast(feedUrl: feed, title: 'Show'), [episode]);
    final engine = FakePlaybackEngine();
    if (current) await engine.playEpisode(episode, autoplay: false);
    engine.calls.clear();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          podcastRepositoryProvider.overrideWithValue(repo),
          playbackEngineProvider.overrideWithValue(engine),
          progressStoreProvider.overrideWithValue(FakeProgressStore()),
          if (opened != null)
            linkOpenerProvider.overrideWithValue((_, uri) async {
              opened.add(uri);
            }),
          appPreferencesProvider.overrideWithValue(
            AppPreferences(InMemoryKeyValueStore(onboardingDone: true)),
          ),
          downloadRepositoryProvider.overrideWithValue(
            FakeDownloadRepository(),
          ),
          downloadEngineProvider.overrideWithValue(FakeDownloadEngine()),
          downloadFilesProvider.overrideWithValue(FakeDownloadFiles()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.light(),
          home: EpisodeScreen(episodeId: episode.id),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    return (engine, episode);
  }

  List<TextSpan> tappable(WidgetTester tester) {
    final rich = tester.widget<Text>(
      find.descendant(
        of: find.byType(TimestampText),
        matching: find.byType(Text),
      ),
    );
    final out = <TextSpan>[];
    rich.textSpan!.visitChildren((s) {
      if (s is TextSpan && s.recognizer != null) out.add(s);
      return true;
    });
    return out;
  }

  testWidgets('only real timestamps within the episode are tappable', (
    tester,
  ) async {
    await pump(tester);
    expect(tappable(tester).map((s) => s.text), ['0:00', '12:34']);
    expect(tappable(tester).last.semanticsLabel, 'Play from 12:34');
  });

  testWidgets('tap starts a non-current episode at that position', (
    tester,
  ) async {
    final (engine, episode) = await pump(tester);
    (tappable(tester).last.recognizer! as TapGestureRecognizer).onTap!();
    await tester.pump();
    await tester.pump();
    expect(engine.calls, ['playEpisode:${episode.id}']);
    expect(engine.lastStartAt, const Duration(minutes: 12, seconds: 34));
  });

  testWidgets('tap seeks and plays when the episode is loaded', (tester) async {
    final (engine, _) = await pump(tester, current: true);
    (tappable(tester).last.recognizer! as TapGestureRecognizer).onTap!();
    await tester.pump();
    expect(engine.calls, ['seek:0:12:34.000000', 'play']);
  });

  testWidgets('tapping an anchor opens its target; timestamps still seek', (
    tester,
  ) async {
    final opened = <Uri>[];
    final (engine, _) = await pump(
      tester,
      current: true,
      opened: opened,
      html:
          '<p>Thanks <a href="https://sponsor.example/x">our sponsor</a>, '
          'see https://b.example/y. Jump to 5:00 or '
          '<a href="javascript:alert(1)">bad</a>.</p>',
    );
    expect(tappable(tester).map((s) => s.text), [
      'our sponsor',
      'https://b.example/y',
      '5:00',
    ]);
    expect(tappable(tester).first.semanticsLabel, 'Open link sponsor.example');
    (tappable(tester)[0].recognizer! as TapGestureRecognizer).onTap!();
    (tappable(tester)[1].recognizer! as TapGestureRecognizer).onTap!();
    expect(opened, [
      Uri.parse('https://sponsor.example/x'),
      Uri.parse('https://b.example/y'),
    ]);
    (tappable(tester)[2].recognizer! as TapGestureRecognizer).onTap!();
    await tester.pump();
    expect(engine.calls, ['seek:0:05:00.000000', 'play']);
  });
}

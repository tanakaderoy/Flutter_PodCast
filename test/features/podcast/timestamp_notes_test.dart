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
  }) async {
    final base = testEpisode(feed, 1);
    final episode = base.copyWith(
      contentHtml:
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
}

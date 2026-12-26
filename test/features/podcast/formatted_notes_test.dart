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

void main() {
  testWidgets(
    'EpisodeScreen renders bold, italic, headings, lists, links and timestamps',
    (tester) async {
      const feed = 'https://feeds.test/notes.xml';
      final ep = testEpisode(feed, 1).copyWith(
        contentHtml: '''
<h1>Episode Outline</h1>
<p>Welcome <b>bold</b> and <i>italic</i> listeners.</p>
<ul><li>First point</li><li>Second point</li></ul>
<p>Jump to 12:34 or visit <a href="https://example.org">site</a>.</p>
<img src="https://evil.example/pixel.png" />
''',
      );
      final repo = FakePodcastRepository()
        ..put(const Podcast(feedUrl: feed, title: 'Notes Show'), [ep]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            podcastRepositoryProvider.overrideWithValue(repo),
            playbackEngineProvider.overrideWithValue(FakePlaybackEngine()),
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
            home: EpisodeScreen(episodeId: ep.id),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final notesWidget = tester.widget<TimestampText>(
        find.byType(TimestampText),
      );
      expect(notesWidget.text, contains('• First point\n• Second point'));
      expect(notesWidget.formats, isNotEmpty);

      final rich = tester.widget<Text>(
        find.descendant(
          of: find.byType(TimestampText),
          matching: find.byType(Text),
        ),
      );
      final styledSpans = <TextSpan>[];
      var widgetSpans = 0;
      rich.textSpan!.visitChildren((s) {
        if (s is TextSpan && s.text != null) styledSpans.add(s);
        if (s is WidgetSpan) widgetSpans++;
        return true;
      });

      final headingSpan = styledSpans.firstWhere(
        (s) => s.text == 'Episode Outline',
      );
      expect(headingSpan.style?.fontWeight, FontWeight.w700);

      final boldSpan = styledSpans.firstWhere((s) => s.text == 'bold');
      expect(boldSpan.style?.fontWeight, FontWeight.w700);

      final italicSpan = styledSpans.firstWhere((s) => s.text == 'italic');
      expect(italicSpan.style?.fontStyle, FontStyle.italic);

      final linkSpan = styledSpans.firstWhere((s) => s.text == 'site');
      expect(linkSpan.style?.decoration, TextDecoration.underline);
      expect(linkSpan.recognizer, isNotNull);

      final tsSpan = styledSpans.firstWhere((s) => s.text == '12:34');
      expect(tsSpan.style?.fontWeight, FontWeight.w600);
      expect(tsSpan.recognizer, isNotNull);
      expect(widgetSpans, 1); // play_circle icon prefix
    },
  );
}

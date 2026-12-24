import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/theme/app_theme.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/presentation/share_button.dart';
import 'package:pod_cast_app/features/podcast/presentation/share_providers.dart';
import 'package:pod_cast_app/l10n/gen/app_localizations.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';

const feed = 'https://feeds.test/show.xml';

class _FakeShare implements ShareService {
  final shared = <String>[];

  @override
  Future<void> share(String text, {String? subject}) async => shared.add(text);
}

void main() {
  const podcast = Podcast(feedUrl: feed, title: 'Show');
  final episode = testEpisode(feed, 1).copyWith(link: 'https://show.test/1');
  const at = Duration(minutes: 12, seconds: 34);

  late FakePlaybackEngine engine;
  late _FakeShare share;

  setUp(() {
    engine = FakePlaybackEngine();
    share = _FakeShare();
  });

  Future<void> pump(
    WidgetTester tester, {
    bool alwaysAtCurrentTime = false,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackEngineProvider.overrideWithValue(engine),
          shareServiceProvider.overrideWithValue(share),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.light(),
          home: Scaffold(
            appBar: AppBar(
              actions: [
                ShareButton(
                  episode: episode,
                  podcast: podcast,
                  alwaysAtCurrentTime: alwaysAtCurrentTime,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> load(WidgetTester tester, {Duration? startAt}) async {
    await engine.playEpisode(
      episode,
      podcast: podcast,
      startAt: startAt,
      autoplay: false,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('not loaded: plain share button shares the episode', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Share'));
    await tester.pump();
    expect(share.shared, ['${episode.title} - Show\nhttps://show.test/1']);
  });

  testWidgets('loaded: menu offers both and shares the right text', (
    tester,
  ) async {
    await pump(tester);
    await load(tester, startAt: at);
    await tester.tap(find.byTooltip('Share'));
    await tester.pumpAndSettle();
    expect(find.text('Share episode'), findsOneWidget);
    expect(find.text('Share at 12:34'), findsOneWidget);

    await tester.tap(find.text('Share at 12:34'));
    await tester.pumpAndSettle();
    expect(share.shared.single, contains('(at 12:34)'));

    await tester.tap(find.byTooltip('Share'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share episode'));
    await tester.pumpAndSettle();
    expect(share.shared.last, '${episode.title} - Show\nhttps://show.test/1');
  });

  testWidgets('Now Playing mode always shares at the current time', (
    tester,
  ) async {
    await pump(tester, alwaysAtCurrentTime: true);
    await load(tester, startAt: at);
    await tester.tap(find.byTooltip('Share'));
    await tester.pump();
    expect(share.shared.single, contains('(at 12:34)'));
  });

  testWidgets('position zero shares without a time', (tester) async {
    await pump(tester, alwaysAtCurrentTime: true);
    await load(tester);
    await tester.tap(find.byTooltip('Share'));
    await tester.pump();
    expect(share.shared.single, isNot(contains('(at')));
  });
}

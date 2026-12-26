import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/settings/data/settings_providers.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  const feedA = 'https://feeds.test/a.xml';
  const showA = Podcast(feedUrl: feedA, title: 'Show A', author: 'Host A');

  testWidgets(
    'Settings downloads section configures auto-download, keep-latest, and auto-delete played',
    (tester) async {
      final store = InMemoryKeyValueStore(onboardingDone: true);
      final c = await pumpApp(
        tester,
        initialLocation: Routes.settings,
        store: store,
        overrides: [
          wallpaperColorsSupportedProvider.overrideWith((_) async => false),
        ],
      );
      await settle(tester);

      await tester.scrollUntilVisible(
        find.text('Auto-delete played downloads'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);

      expect(find.text('Auto-download new episodes'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      expect(find.text('Keep latest downloads'), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
      expect(c.read(autoDeletePlayedDownloadsProvider), isTrue);

      await tester.ensureVisible(find.text('Keep latest downloads'));
      await settle(tester);
      await tester.tap(find.text('Keep latest downloads'));
      await settle(tester);
      await tester.tap(find.text('Latest 3 episodes'));
      await settle(tester);
      expect(
        c.read(keepLatestDownloadsProvider),
        const KeepLatestSetting.count(3),
      );
      expect(store.getInt('keep_latest_downloads'), 3);
      expect(find.text('3 episodes'), findsOneWidget);

      await tester.ensureVisible(find.text('Auto-delete played downloads'));
      await settle(tester);
      await tester.tap(find.text('Auto-delete played downloads'));
      await settle(tester);
      expect(c.read(autoDeletePlayedDownloadsProvider), isFalse);
      expect(store.getBool('auto_delete_played_downloads'), isFalse);
    },
  );

  testWidgets(
    'AutoDownloadSettingsScreen shows empty state, global toggle, and per-show overrides',
    (tester) async {
      final library = FakeLibraryRepository();
      final settings = FakePodcastSettingsRepository();
      final store = InMemoryKeyValueStore(onboardingDone: true);

      final c = await pumpApp(
        tester,
        initialLocation: Routes.settings,
        library: library,
        podcastSettings: settings,
        store: store,
        overrides: [
          wallpaperColorsSupportedProvider.overrideWith((_) async => false),
        ],
      );
      await settle(tester);

      await tester.scrollUntilVisible(
        find.text('Auto-download new episodes'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Auto-download new episodes'));
      await settle(tester);
      await tester.tap(find.text('Auto-download new episodes'));
      await settle(tester);

      expect(find.text('No followed shows'), findsOneWidget);

      await library.subscribe(showA);
      await settle(tester);
      expect(find.text('Show A'), findsOneWidget);
      expect(find.text('Default (Off) · All'), findsOneWidget);

      await tester.tap(find.text('Default for followed shows'));
      await settle(tester);
      expect(c.read(autoDownloadDefaultProvider), isTrue);
      expect(find.text('Default (On) · All'), findsOneWidget);

      await tester.tap(find.text('Show A'));
      await settle(tester);
      await tester.tap(find.text('Always off'));
      await settle(tester);
      await tester.tap(find.text('Latest 5 episodes'));
      await settle(tester);
      await tester.tap(find.text('Done'));
      await settle(tester);

      expect(find.text('Off · 5 episodes'), findsOneWidget);
      expect(settings.settings[feedA]?.autoDownload, isFalse);
      expect(
        settings.settings[feedA]?.keepLatest,
        const KeepLatestSetting.count(5),
      );
    },
  );

  testWidgets('PodcastScreen opens per-show settings sheet from AppBar', (
    tester,
  ) async {
    final podcasts = FakePodcastRepository()
      ..stale = false
      ..put(showA, [testEpisode(feedA, 1)]);
    final settings = FakePodcastSettingsRepository();

    final c = await pumpApp(
      tester,
      podcasts: podcasts,
      podcastSettings: settings,
    );
    unawaited(routerOf(c).push(Routes.podcast(feedA)));
    await settle(tester);

    await tester.tap(find.byTooltip('Show settings'));
    await settle(tester);
    expect(find.text('Always on'), findsOneWidget);

    await tester.tap(find.text('Always on'));
    await settle(tester);
    await tester.tap(find.text('Latest 10 episodes'));
    await settle(tester);
    await tester.tap(find.text('Done'));
    await settle(tester);

    expect(settings.settings[feedA]?.autoDownload, isTrue);
    expect(
      settings.settings[feedA]?.keepLatest,
      const KeepLatestSetting.count(10),
    );
  });
}

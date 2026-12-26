import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/podcast/presentation/podcast_screen.dart';
import 'package:pod_cast_app/features/queue/domain/queue_repository.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:pod_cast_app/ui/components/podcast_card.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  testWidgets(
    'PodcastCard exposes Hero tag art-<collectionId> and disables Hero under reduceMotion',
    (tester) async {
      final api = FakeItunesApi(
        charts: Ok([for (var i = 1; i <= 10; i++) chartEntry(i)]),
      );
      await pumpApp(tester, itunes: api);
      await settle(tester);

      final hero = tester.widget<Hero>(
        find.byWidgetPredicate((w) => w is Hero && w.tag == 'art-9'),
      );
      expect(hero.tag, 'art-9');
      expect(
        tester
            .widget<HeroMode>(
              find
                  .ancestor(
                    of: find.byWidget(hero),
                    matching: find.byType(HeroMode),
                  )
                  .first,
            )
            .enabled,
        isTrue,
      );

      // With reduce_animations enabled, HeroMode disables Hero flights.
      await pumpApp(
        tester,
        itunes: api,
        store: InMemoryKeyValueStore(
          onboardingDone: true,
          values: {'reduce_animations': true},
        ),
      );
      await settle(tester);
      final reducedHeroMode = tester.widget<HeroMode>(
        find
            .ancestor(
              of: find.byWidgetPredicate((w) => w is Hero && w.tag == 'art-9'),
              matching: find.byType(HeroMode),
            )
            .first,
      );
      expect(reducedHeroMode.enabled, isFalse);
    },
  );

  testWidgets(
    'Long-press on PodcastCard opens actions sheet (Follow, Share, Mark all played)',
    (tester) async {
      const feed = 'https://feeds.test/lp.xml';
      final library = FakeLibraryRepository()
        ..subscribed[feed] = const Podcast(
          feedUrl: feed,
          itunesId: 42,
          title: 'Long Press Show',
          author: 'Host',
        );
      final ep = testEpisode(feed, 1);
      final inbox = FakeInboxRepository()..catalogue.add(ep);
      await pumpApp(
        tester,
        library: library,
        inbox: inbox,
        initialLocation: Routes.library,
      );
      await settle(tester);

      await tester.longPress(find.byType(PodcastCard));
      await settle(tester);

      expect(find.text('Unfollow'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
      expect(find.text('Mark all played'), findsOneWidget);

      await tester.tap(find.text('Mark all played'));
      await settle(tester);
      expect(inbox.states[ep.id]?.played, isTrue);
      expect(find.text('Marked 1 episode as played'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(inbox.states, isEmpty);
    },
  );

  testWidgets('Long-press on EpisodeRow opens episode actions sheet', (
    tester,
  ) async {
    const feed = 'https://feeds.test/ep-lp.xml';
    final ep = testEpisode(feed, 1);
    final podcasts = FakePodcastRepository()
      ..stale = false
      ..put(const Podcast(feedUrl: feed, title: 'Episode Sheet Show'), [ep]);
    final queue = FakeQueueRepository()..known[ep.id] = QueuedEpisode(ep);
    final inbox = FakeInboxRepository();

    final c = await pumpApp(
      tester,
      podcasts: podcasts,
      queue: queue,
      inbox: inbox,
    );
    unawaited(routerOf(c).push(Routes.podcast(feed)));
    await settle(tester);

    await tester.longPress(find.byType(EpisodeRow));
    await settle(tester);

    expect(find.text('Play next'), findsOneWidget);
    expect(find.text('Add to end of queue'), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);
    expect(find.text('Mark played'), findsOneWidget);
    expect(find.text('Share episode'), findsOneWidget);

    await tester.tap(find.text('Play next'));
    await settle(tester);
    expect(queue.ids, [ep.id]);
    expect(find.text('Playing next'), findsOneWidget);
  });

  testWidgets(
    'PodcastScreen has collapsing SliverAppBar and fits 2x text scale',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      const feed = 'https://feeds.test/collapse.xml';
      final podcasts = FakePodcastRepository()
        ..stale = false
        ..put(
          const Podcast(
            feedUrl: feed,
            itunesId: 77,
            title: 'Collapsing Show Title',
            author: 'Show Author',
          ),
          [for (var i = 10; i >= 1; i--) testEpisode(feed, i)],
        );

      final c = await pumpApp(
        tester,
        podcasts: podcasts,
        size: const Size(360, 700),
      );
      unawaited(routerOf(c).push(Routes.podcast(feed)));
      await settle(tester);

      expect(find.byType(SliverAppBar), findsOneWidget);
      final sliverBar = tester.widget<SliverAppBar>(find.byType(SliverAppBar));
      expect(sliverBar.pinned, isTrue);
      expect(
        find.byWidgetPredicate((w) => w is Hero && w.tag == 'art-77'),
        findsOneWidget,
      );

      // Scroll to collapse header; must not overflow.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(PodcastScreen), findsOneWidget);
    },
  );
}

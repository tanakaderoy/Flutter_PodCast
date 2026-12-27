import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:pod_cast_app/ui/components/skeleton.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const _feed = 'https://feeds.test/a.xml';
const _show = Podcast(feedUrl: _feed, title: 'My Show');
final _now = DateTime(2026, 6, 15, 14, 0);

Episode _datedEpisode(int n, DateTime? publishedAt) => Episode(
  id: Episode.idOf(_feed, 'g$n'),
  feedUrl: _feed,
  guid: 'g$n',
  title: 'Episode $n',
  description: 'About episode $n',
  audioUrl: 'https://cdn.test/$n.mp3',
  duration: const Duration(minutes: 30),
  publishedAt: publishedAt,
);

InboxItem _item(Episode e) =>
    InboxItem(EpisodeWithState(e), podcastTitle: _show.title);

Future<FakeLibraryRepository> _following() async {
  final library = FakeLibraryRepository();
  await library.subscribe(_show);
  return library;
}

Future<void> _open(
  WidgetTester tester, {
  FakeInboxRepository? inbox,
  FakeDownloadRepository? downloads,
  FakeLibraryRepository? library,
  DateTime? now,
  Size size = const Size(412, 892),
}) async {
  await pumpApp(
    tester,
    initialLocation: '/inbox',
    size: size,
    inbox: inbox,
    downloads: downloads,
    library: library ?? await _following(),
    overrides: [clockProvider.overrideWithValue(() => now ?? _now)],
    store: InMemoryKeyValueStore(
      onboardingDone: true,
      values: {'last_feed_refresh_at': (now ?? _now).millisecondsSinceEpoch},
    ),
  );
  await settle(tester);
}

void main() {
  group('Inbox filter chips', () {
    testWidgets('filters All, Unplayed, and Downloaded with empty states', (
      tester,
    ) async {
      final todayEp = _datedEpisode(1, DateTime(2026, 6, 15, 10));
      final playedEp = _datedEpisode(2, DateTime(2026, 6, 14, 10));
      final downloadedEp = _datedEpisode(3, DateTime(2026, 6, 10, 10));
      final activeDownloadEp = _datedEpisode(4, DateTime(2026, 6, 1, 10));

      final inbox = FakeInboxRepository()
        ..items = [
          _item(todayEp),
          _item(playedEp),
          _item(downloadedEp),
          _item(activeDownloadEp),
        ]
        ..states[playedEp.id] = EpisodeState(
          episodeId: playedEp.id,
          feedUrl: _feed,
          position: const Duration(minutes: 30),
          played: true,
          updatedAt: _now,
        );

      final downloads = FakeDownloadRepository()
        ..rows[downloadedEp.id] = DownloadInfo(
          episodeId: downloadedEp.id,
          status: DownloadStatus.complete,
          updatedAt: _now,
        )
        ..rows[activeDownloadEp.id] = DownloadInfo(
          episodeId: activeDownloadEp.id,
          status: DownloadStatus.running,
          updatedAt: _now,
        );

      await _open(tester, inbox: inbox, downloads: downloads);

      // All is selected by default and shows all 4 episodes.
      expect(
        tester
            .widget<FilterChip>(find.widgetWithText(FilterChip, 'All'))
            .selected,
        isTrue,
      );
      expect(find.text('Episode 1'), findsOneWidget);
      expect(find.text('Episode 2'), findsOneWidget);
      expect(find.text('Episode 3'), findsOneWidget);
      expect(find.text('Episode 4'), findsOneWidget);

      // Unplayed hides Episode 2 (played), keeps Episode 1, 3, 4.
      await tester.tap(find.widgetWithText(FilterChip, 'Unplayed'));
      await settle(tester);
      expect(find.text('Episode 1'), findsOneWidget);
      expect(find.text('Episode 2'), findsNothing);
      expect(find.text('Episode 3'), findsOneWidget);
      expect(find.text('Episode 4'), findsOneWidget);

      // Downloaded shows only Episode 3 (complete), not Episode 4 (running).
      await tester.tap(find.widgetWithText(FilterChip, 'Downloaded'));
      await settle(tester);
      expect(find.text('Episode 1'), findsNothing);
      expect(find.text('Episode 2'), findsNothing);
      expect(find.text('Episode 3'), findsOneWidget);
      expect(find.text('Episode 4'), findsNothing);

      // Removing the completed download shows the Downloaded empty state.
      await downloads.delete(downloadedEp.id);
      await settle(tester);
      expect(find.text('No downloaded episodes'), findsOneWidget);

      // "Show all" switches back to All.
      await tester.tap(find.text('Show all'));
      await settle(tester);
      expect(
        tester
            .widget<FilterChip>(find.widgetWithText(FilterChip, 'All'))
            .selected,
        isTrue,
      );
      expect(find.text('Episode 1'), findsOneWidget);
    });

    testWidgets('Unplayed empty state offers Show all when all are played', (
      tester,
    ) async {
      final ep = _datedEpisode(1, DateTime(2026, 6, 15, 10));
      final inbox = FakeInboxRepository()
        ..items = [_item(ep)]
        ..states[ep.id] = EpisodeState(
          episodeId: ep.id,
          feedUrl: _feed,
          position: Duration.zero,
          played: true,
          updatedAt: _now,
        );

      await _open(tester, inbox: inbox);

      await tester.tap(find.widgetWithText(FilterChip, 'Unplayed'));
      await settle(tester);
      expect(find.text('No unplayed episodes'), findsOneWidget);

      await tester.tap(find.text('Show all'));
      await settle(tester);
      expect(find.text('Episode 1'), findsOneWidget);
    });

    testWidgets('picking a filter does not move the chips', (tester) async {
      final ep = _datedEpisode(1, DateTime(2026, 6, 15, 10));
      await _open(tester, inbox: FakeInboxRepository()..items = [_item(ep)]);
      List<Rect> chips() => [
        for (final label in ['All', 'Unplayed', 'Downloaded'])
          tester.getRect(find.widgetWithText(FilterChip, label)),
      ];
      final before = chips();

      for (final label in ['Unplayed', 'Downloaded', 'All']) {
        await tester.tap(find.widgetWithText(FilterChip, label));
        await settle(tester);
        expect(chips(), before, reason: label);
      }
    });

    testWidgets('chips have 48dp targets and expose semantics', (tester) async {
      final handle = tester.ensureSemantics();
      final ep = _datedEpisode(1, DateTime(2026, 6, 15, 10));
      await _open(tester, inbox: FakeInboxRepository()..items = [_item(ep)]);

      for (final label in ['All', 'Unplayed', 'Downloaded']) {
        final chip = find.widgetWithText(FilterChip, label);
        expect(tester.getSize(chip).height, greaterThanOrEqualTo(48));
        final semantics = tester.getSemantics(chip).getSemanticsData();
        expect(semantics.label, contains(label));
        expect(
          semantics.flagsCollection.isSelected == Tristate.isTrue,
          label == 'All',
        );
      }
      handle.dispose();
    });
  });

  group('Inbox filters beyond the first page', () {
    const count = kInboxPageSize * 3;
    // Newest first, all from today.
    List<Episode> many() => [
      for (var i = 1; i <= count; i++)
        _datedEpisode(
          i,
          DateTime(2026, 6, 15, 13).subtract(Duration(seconds: i)),
        ),
    ];

    testWidgets('a match older than the first page appears, without paging', (
      tester,
    ) async {
      final episodes = many();
      const old = kInboxPageSize + 50;
      final inbox = FakeInboxRepository()
        ..items = [for (final e in episodes) _item(e)];
      final downloads = FakeDownloadRepository()
        ..rows[episodes[old - 1].id] = DownloadInfo(
          episodeId: episodes[old - 1].id,
          status: DownloadStatus.complete,
          updatedAt: _now,
        );

      await _open(tester, inbox: inbox, downloads: downloads);
      await tester.tap(find.widgetWithText(FilterChip, 'Downloaded'));
      await settle(tester);

      expect(find.text('Episode $old'), findsOneWidget);
      expect(find.text('No downloaded episodes'), findsNothing);
      expect(inbox.watchCalls.where((c) => c.$1 == InboxFilter.downloaded), [
        (InboxFilter.downloaded, kInboxPageSize),
      ]);
    });

    testWidgets('a new filter starts again at the first page', (tester) async {
      final inbox = FakeInboxRepository()
        ..items = [for (final e in many()) _item(e)];
      final container = await pumpApp(
        tester,
        initialLocation: '/inbox',
        inbox: inbox,
        library: await _following(),
        overrides: [clockProvider.overrideWithValue(() => _now)],
      );
      await settle(tester);
      container.read(inboxLimitProvider.notifier).more();
      await settle(tester);
      expect(inbox.watchCalls.last, (InboxFilter.all, kInboxPageSize * 2));

      for (final label in ['Unplayed', 'All']) {
        await tester.tap(find.widgetWithText(FilterChip, label));
        await settle(tester);
        expect(container.read(inboxLimitProvider), kInboxPageSize);
        expect(inbox.watchCalls.last.$2, kInboxPageSize);
      }
    });
  });

  group('Inbox date grouping and sticky headers', () {
    testWidgets('groups episodes under Today, This week, and Earlier', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final todayEp = _datedEpisode(1, DateTime(2026, 6, 15, 9));
      final weekEp = _datedEpisode(2, DateTime(2026, 6, 12, 9));
      final earlierEp = _datedEpisode(3, DateTime(2026, 6, 1, 9));
      final undatedEp = _datedEpisode(4, null);

      final inbox = FakeInboxRepository()
        ..items = [
          _item(todayEp),
          _item(weekEp),
          _item(earlierEp),
          _item(undatedEp),
        ];

      await _open(tester, inbox: inbox);

      expect(find.text('TODAY'), findsOneWidget);
      expect(find.text('THIS WEEK'), findsOneWidget);
      expect(find.text('EARLIER'), findsOneWidget);

      expect(
        tester.getTopLeft(find.text('TODAY')).dy,
        lessThan(tester.getTopLeft(find.text('Episode 1')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Episode 1')).dy,
        lessThan(tester.getTopLeft(find.text('THIS WEEK')).dy),
      );
      expect(
        tester.getTopLeft(find.text('THIS WEEK')).dy,
        lessThan(tester.getTopLeft(find.text('Episode 2')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Episode 2')).dy,
        lessThan(tester.getTopLeft(find.text('EARLIER')).dy),
      );

      // Headers are exposed to screen readers as semantic headers.
      for (final label in ['Today', 'This week', 'Earlier']) {
        final node = tester.getSemantics(find.bySemanticsLabel(label));
        expect(node.getSemanticsData().flagsCollection.isHeader, isTrue);
      }
      handle.dispose();
    });

    testWidgets('date headers stick at the top while scrolling', (
      tester,
    ) async {
      final todayEps = [
        for (var i = 1; i <= 6; i++)
          _datedEpisode(i, DateTime(2026, 6, 15, 13 - i)),
      ];
      final earlierEps = [
        for (var i = 7; i <= 16; i++)
          _datedEpisode(i, DateTime(2026, 5, 20 - i)),
      ];
      final inbox = FakeInboxRepository()
        ..items = [
          for (final e in [...todayEps, ...earlierEps]) _item(e),
        ];

      await _open(tester, inbox: inbox, size: const Size(412, 700));

      final initialTodayY = tester.getTopLeft(find.text('TODAY')).dy;
      final appBarBottom = tester.getBottomLeft(find.byType(AppBar)).dy;

      // Scroll partially into TODAY: TODAY pins right under the AppBar.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
      await tester.pump();
      final pinnedTodayY = tester.getTopLeft(find.text('TODAY')).dy;
      expect(pinnedTodayY, lessThan(initialTodayY));
      expect(pinnedTodayY, greaterThanOrEqualTo(appBarBottom));

      // Scroll further until EARLIER reaches the top and replaces TODAY.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
      await tester.pump();
      expect(find.text('EARLIER'), findsOneWidget);
      final pinnedEarlierY = tester.getTopLeft(find.text('EARLIER')).dy;
      expect(pinnedEarlierY, greaterThanOrEqualTo(appBarBottom));
      expect(pinnedEarlierY, closeTo(pinnedTodayY, 1.0));
    });

    testWidgets('headers adapt at 200% text scale and dark mode', (
      tester,
    ) async {
      tester.platformDispatcher
        ..textScaleFactorTestValue = 2
        ..platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearAllTestValues);

      final inbox = FakeInboxRepository()
        ..items = [
          _item(_datedEpisode(1, DateTime(2026, 6, 15, 9))),
          _item(_datedEpisode(2, DateTime(2026, 6, 12, 9))),
        ];

      for (final size in const [Size(320, 700), Size(1000, 700)]) {
        await _open(tester, inbox: inbox, size: size);
        await tester.tap(find.widgetWithText(FilterChip, 'Unplayed'));
        await settle(tester);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('Inbox staggered entrance animation', () {
    Finder listFadeForEpisode(String title) => find.descendant(
      of: find.byType(CustomScrollView),
      matching: find.ancestor(
        of: find.text(title),
        matching: find.byType(FadeTransition),
      ),
    );

    FadeTransition fadeForEpisode(WidgetTester tester, String title) =>
        tester.widget<FadeTransition>(listFadeForEpisode(title).first);

    testWidgets('staggers first items when content replaces skeleton', (
      tester,
    ) async {
      final controller = StreamController<List<InboxItem>>(sync: true);
      addTearDown(controller.close);
      final items = [
        for (var i = 1; i <= 10; i++)
          _item(_datedEpisode(i, DateTime(2026, 6, 15, 20 - i))),
      ];

      await pumpApp(
        tester,
        initialLocation: '/inbox',
        size: const Size(412, 2000),
        library: await _following(),
        overrides: [
          clockProvider.overrideWithValue(() => _now),
          inboxProvider.overrideWith(
            (_, filter) => filter == InboxFilter.all
                ? controller.stream
                : Stream.value(items),
          ),
        ],
        store: InMemoryKeyValueStore(
          onboardingDone: true,
          values: {'last_feed_refresh_at': _now.millisecondsSinceEpoch},
        ),
      );
      await tester.pump();

      expect(find.byType(LoadingSkeleton), findsOneWidget);

      controller.add(items);
      await tester.pump();

      // At t = 0, items 1..8 start hidden while items 9..10 appear immediately.
      expect(fadeForEpisode(tester, 'Episode 1').opacity.value, 0.0);
      expect(fadeForEpisode(tester, 'Episode 5').opacity.value, 0.0);
      expect(fadeForEpisode(tester, 'Episode 9').opacity.value, 1.0);

      // Mid-entrance: earlier items are further along than later staggered items.
      await tester.pump(const Duration(milliseconds: 220));
      final op1 = fadeForEpisode(tester, 'Episode 1').opacity.value;
      final op5 = fadeForEpisode(tester, 'Episode 5').opacity.value;
      expect(op1, greaterThan(op5));
      expect(op1, greaterThan(0.0));

      // After 600ms total, all staggered items reach full opacity.
      await tester.pump(const Duration(milliseconds: 450));
      expect(fadeForEpisode(tester, 'Episode 1').opacity.value, 1.0);
      expect(fadeForEpisode(tester, 'Episode 5').opacity.value, 1.0);

      // Switching filters does not replay the entrance animation.
      await tester.tap(find.widgetWithText(FilterChip, 'Unplayed'));
      await tester.pump();
      await tester.pump();
      expect(fadeForEpisode(tester, 'Episode 1').opacity.value, 1.0);
    });

    testWidgets('reduced motion skips staggered entrance', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAllTestValues);

      final controller = StreamController<List<InboxItem>>(sync: true);
      addTearDown(controller.close);
      final items = [
        _item(_datedEpisode(1, DateTime(2026, 6, 15, 12))),
        _item(_datedEpisode(2, DateTime(2026, 6, 15, 11))),
      ];

      await pumpApp(
        tester,
        initialLocation: '/inbox',
        library: await _following(),
        overrides: [
          clockProvider.overrideWithValue(() => _now),
          inboxProvider.overrideWith((_, _) => controller.stream),
        ],
        store: InMemoryKeyValueStore(
          onboardingDone: true,
          values: {'last_feed_refresh_at': _now.millisecondsSinceEpoch},
        ),
      );
      await tester.pump();
      expect(find.byType(LoadingSkeleton), findsOneWidget);

      controller.add(items);
      await tester.pump();

      // Appears immediately, fully opaque.
      expect(find.text('Episode 1'), findsOneWidget);
      expect(fadeForEpisode(tester, 'Episode 1').opacity.value, 1.0);
    });
  });
}

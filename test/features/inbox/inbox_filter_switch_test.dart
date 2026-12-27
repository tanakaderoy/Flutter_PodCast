import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:pod_cast_app/features/inbox/presentation/inbox_episode_row.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/skeleton.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const _feed = 'https://feeds.test/a.xml';
const _show = Podcast(feedUrl: _feed, title: 'My Show');
final _now = DateTime(2026, 6, 15, 14);

InboxItem _item(int n, DateTime publishedAt) => InboxItem(
  EpisodeWithState(
    Episode(
      id: Episode.idOf(_feed, 'g$n'),
      feedUrl: _feed,
      guid: 'g$n',
      title: 'Episode $n',
      description: 'About episode $n',
      audioUrl: 'https://cdn.test/$n.mp3',
      publishedAt: publishedAt,
    ),
  ),
  podcastTitle: _show.title,
);

/// The Inbox with every filter's result under the test's control.
class _Inbox {
  final results = <InboxFilter, StreamController<List<InboxItem>>>{};
  late final ProviderContainer container;

  void emit(InboxFilter filter, List<InboxItem> items) =>
      results[filter]!.add(items);

  Future<void> open(WidgetTester tester, List<InboxItem> all) async {
    final library = FakeLibraryRepository();
    await library.subscribe(_show);
    container = await pumpApp(
      tester,
      initialLocation: '/inbox',
      library: library,
      overrides: [
        clockProvider.overrideWithValue(() => _now),
        inboxProvider.overrideWith((ref, filter) {
          ref.watch(inboxLimitProvider);
          final controller = StreamController<List<InboxItem>>(sync: true);
          ref.onDispose(() => unawaited(controller.close()));
          results[filter] = controller;
          return controller.stream;
        }),
      ],
      store: InMemoryKeyValueStore(
        onboardingDone: true,
        values: {'last_feed_refresh_at': _now.millisecondsSinceEpoch},
      ),
    );
    await tester.pump();
    emit(InboxFilter.all, all);
    await settle(tester);
  }
}

Finder _chip(String label) => find.widgetWithText(FilterChip, label);

Finder _row(String title) => find.widgetWithText(InboxEpisodeRow, title);

Element _artwork(WidgetTester tester, String title) => tester.element(
  find.descendant(of: _row(title), matching: find.byType(ArtworkImage)),
);

void main() {
  // One row in each date section.
  final today = _item(1, DateTime(2026, 6, 15, 10));
  final week = _item(2, DateTime(2026, 6, 12, 10));
  final earlier = _item(3, DateTime(2026, 6, 1, 10));
  final earlierStill = _item(4, DateTime(2026, 5, 1, 10));

  testWidgets('rows and chips stay until the new filter answers', (
    tester,
  ) async {
    final inbox = _Inbox();
    await inbox.open(tester, [today, week, earlier, earlierStill]);
    final states = {
      for (final n in [2, 4]) n: tester.state(_row('Episode $n')),
    };
    final artwork = {
      for (final n in [2, 4]) n: _artwork(tester, 'Episode $n'),
    };
    final rowTop = tester.getTopLeft(_row('Episode 1'));
    final chipTop = tester.getTopLeft(_chip('All'));

    await tester.tap(_chip('Unplayed'));
    // Every frame up to the first result has the old rows, where they were.
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InboxEpisodeRow), findsNWidgets(4));
      expect(find.byType(LoadingSkeleton), findsNothing);
      expect(tester.getTopLeft(_row('Episode 1')), rowTop);
      expect(tester.getTopLeft(_chip('All')), chipTop);
    }

    // Today's section goes, and the rows after it move up.
    inbox.emit(InboxFilter.unplayed, [week, earlierStill]);
    await tester.pump();
    expect(find.text('TODAY'), findsNothing);
    expect(find.byType(InboxEpisodeRow), findsNWidgets(2));
    for (final n in [2, 4]) {
      expect(tester.state(_row('Episode $n')), same(states[n]));
      expect(_artwork(tester, 'Episode $n'), same(artwork[n]));
    }
    expect(tester.getTopLeft(_chip('All')), chipTop);
  });

  testWidgets('a filter with no results shows its own empty state', (
    tester,
  ) async {
    final inbox = _Inbox();
    await inbox.open(tester, [today, week]);

    await tester.tap(_chip('Downloaded'));
    await tester.pump();
    expect(find.text('No downloaded episodes'), findsNothing);
    inbox.emit(InboxFilter.downloaded, []);
    await settle(tester);
    expect(find.text('No downloaded episodes'), findsOneWidget);
    expect(find.byType(InboxEpisodeRow), findsNothing);

    // Leaving it, that empty state is not shown as the next filter's.
    await tester.tap(_chip('Unplayed'));
    await tester.pump();
    expect(find.text('No downloaded episodes'), findsNothing);
    expect(find.text('No unplayed episodes'), findsNothing);
    expect(find.byType(InboxEpisodeRow), findsNothing);
  });

  testWidgets("a filter that fails replaces the previous filter's rows", (
    tester,
  ) async {
    final inbox = _Inbox();
    await inbox.open(tester, [today]);

    await tester.tap(_chip('Unplayed'));
    await tester.pump();
    inbox.results[InboxFilter.unplayed]!.addError(StateError('boom'));
    await settle(tester);
    expect(find.byType(InboxEpisodeRow), findsNothing);
    expect(find.text('Retry'), findsOneWidget);

    // Nor do they come back while the next filter loads.
    await tester.tap(_chip('Downloaded'));
    await tester.pump();
    expect(find.byType(InboxEpisodeRow), findsNothing);
  });

  testWidgets('a second pick before the first answers keeps the rows', (
    tester,
  ) async {
    final inbox = _Inbox();
    await inbox.open(tester, [today, week]);

    await tester.tap(_chip('Unplayed'));
    await tester.pump();
    await tester.tap(_chip('Downloaded'));
    await tester.pump();
    expect(find.byType(InboxEpisodeRow), findsNWidgets(2));
    inbox.emit(InboxFilter.downloaded, [week]);
    await settle(tester);
    expect(find.byType(InboxEpisodeRow), findsOneWidget);
    expect(_row('Episode 2'), findsOneWidget);
  });

  testWidgets('rows kept from the previous filter do not load more', (
    tester,
  ) async {
    final inbox = _Inbox();
    final page = [
      for (var i = 1; i <= kInboxPageSize; i++)
        _item(i, DateTime(2026, 6, 15, 13).subtract(Duration(seconds: i))),
    ];
    await inbox.open(tester, page);

    await tester.tap(_chip('Unplayed'));
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('Episode $kInboxPageSize'),
      800,
      scrollable: find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      ),
      maxScrolls: 100,
    );
    await tester.pump();
    expect(inbox.container.read(inboxLimitProvider), kInboxPageSize);

    // Its own full page does.
    inbox.emit(InboxFilter.unplayed, page);
    await tester.pump();
    await tester.pump();
    expect(inbox.container.read(inboxLimitProvider), kInboxPageSize * 2);
  });
}

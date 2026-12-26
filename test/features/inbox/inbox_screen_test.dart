import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:pod_cast_app/features/queue/domain/queue_repository.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const _feed = 'https://feeds.test/a.xml';
const _show = Podcast(feedUrl: _feed, title: 'My Show');

final _episodes = [for (var i = 2; i >= 1; i--) testEpisode(_feed, i)];

FakeInboxRepository _inbox([List<Episode>? episodes]) =>
    FakeInboxRepository()
      ..items = [
        for (final e in episodes ?? _episodes)
          InboxItem(EpisodeWithState(e), podcastTitle: _show.title),
      ];

Future<FakeLibraryRepository> _following() async {
  final library = FakeLibraryRepository();
  await library.subscribe(_show);
  return library;
}

/// Opens the Inbox with a recent refresh, so none starts by itself.
Future<void> _open(
  WidgetTester tester, {
  FakeInboxRepository? inbox,
  FakeLibraryRepository? library,
  FakeQueueRepository? queue,
  FakeDownloadEngine? downloads,
  FakePodcastRepository? podcasts,
  Size size = const Size(412, 892),
}) async {
  await pumpApp(
    tester,
    initialLocation: '/inbox',
    size: size,
    inbox: inbox,
    library: library ?? await _following(),
    queue: queue,
    downloadEngine: downloads,
    podcasts: podcasts,
    store: InMemoryKeyValueStore(
      onboardingDone: true,
      values: {'last_feed_refresh_at': DateTime.now().millisecondsSinceEpoch},
    ),
  );
  await settle(tester);
}

Future<void> _swipe(WidgetTester tester, String title, double dx) async {
  await tester.drag(find.text(title), Offset(dx, 0));
  await settle(tester);
}

void main() {
  testWidgets('lists episodes newest first with date and length', (
    tester,
  ) async {
    await _open(tester, inbox: _inbox());

    expect(
      tester.getTopLeft(find.text('Episode 2')).dy,
      lessThan(tester.getTopLeft(find.text('Episode 1')).dy),
    );
    expect(find.textContaining(' · 30 MIN'), findsNWidgets(2));
    expect(find.textContaining('Updated '), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Episode 2, My Show, ')), findsOne);
  });

  testWidgets('time left uses the measured length, not the feed one', (
    tester,
  ) async {
    final e = _episodes.first;
    final state = EpisodeState(
      episodeId: e.id,
      feedUrl: _feed,
      position: const Duration(minutes: 10),
      duration: const Duration(minutes: 40),
      updatedAt: DateTime.utc(2026),
    );
    final inbox = _inbox()..states[e.id] = state;
    await _open(tester, inbox: inbox);

    expect(find.text('30 min left'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, 0.25);
  });

  testWidgets('swiping right adds to Up next, with undo', (tester) async {
    final queue = FakeQueueRepository()
      ..known[_episodes.first.id] = QueuedEpisode(_episodes.first);
    await _open(tester, inbox: _inbox(), queue: queue);

    await _swipe(tester, 'Episode 2', 200);
    expect(queue.ids, [_episodes.first.id]);
    expect(find.text('Added to Up next'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(queue.ids, isEmpty);
  });

  testWidgets('a short swipe does nothing', (tester) async {
    final queue = FakeQueueRepository();
    await _open(tester, inbox: _inbox(), queue: queue);

    await _swipe(tester, 'Episode 2', 50);
    expect(queue.ids, isEmpty);
  });

  testWidgets('swiping left offers mark played and download', (tester) async {
    final inbox = _inbox();
    final engine = FakeDownloadEngine();
    await _open(tester, inbox: inbox, downloads: engine);

    await _swipe(tester, 'Episode 2', -200);
    await tester.tap(find.text('Mark played'));
    await settle(tester);
    expect(inbox.states[_episodes.first.id]?.played, isTrue);
    expect(find.text('Played'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(inbox.states, isEmpty);

    await _swipe(tester, 'Episode 1', -200);
    await tester.tap(find.text('Download'));
    await settle(tester);
    expect(engine.requests.single.url.toString(), 'https://cdn.test/1.mp3');
  });

  testWidgets('the More menu offers the same actions without swiping', (
    tester,
  ) async {
    final inbox = _inbox();
    await _open(tester, inbox: inbox);

    await tester.tap(find.byTooltip('More options').first);
    await settle(tester);
    expect(find.text('Add to Up next'), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);
    await tester.tap(find.text('Mark played'));
    await settle(tester);
    expect(inbox.states[_episodes.first.id]?.played, isTrue);
  });

  testWidgets('screen readers get the actions on the row', (tester) async {
    final handle = tester.ensureSemantics();
    await _open(tester, inbox: _inbox());

    final node = tester.getSemantics(
      find.bySemanticsLabel(RegExp('Episode 2, My Show')),
    );
    final labels = [
      for (final id in node.getSemanticsData().customSemanticsActionIds!)
        CustomSemanticsAction.getAction(id)!.label,
    ];
    expect(
      labels,
      containsAll(['Play', 'Add to Up next', 'Mark played', 'Download']),
    );
    handle.dispose();
  });

  testWidgets('without followed shows it points to Home', (tester) async {
    await _open(tester, library: FakeLibraryRepository());

    expect(find.text('Your new episodes land here'), findsOneWidget);
    await tester.tap(find.text('Discover shows'));
    await settle(tester);
    expect(find.text('Your new episodes land here'), findsNothing);
  });

  testWidgets('pull to refresh refreshes the followed feeds', (tester) async {
    final podcasts = FakePodcastRepository();
    await _open(tester, podcasts: podcasts);
    expect(find.text("You're all caught up"), findsOneWidget);
    expect(podcasts.refreshes, 0);

    await tester.fling(
      find.text("You're all caught up"),
      const Offset(0, 500),
      1000,
    );
    await settle(tester);
    await settle(tester);
    expect(podcasts.refreshes, 1);
  });

  testWidgets('a failed refresh keeps the list and offers retry', (
    tester,
  ) async {
    final podcasts = FakePodcastRepository()
      ..refreshResult = const Err(NetworkFailure('offline'));
    // Never refreshed, so opening the app refreshes.
    await pumpApp(
      tester,
      initialLocation: '/inbox',
      inbox: _inbox(),
      library: await _following(),
      podcasts: podcasts,
      store: InMemoryKeyValueStore(onboardingDone: true),
    );
    await settle(tester);

    expect(find.text('Episode 2'), findsOneWidget);
    expect(find.text('Not refreshed yet'), findsOneWidget);
    expect(
      find.text("Couldn't refresh 1 show. Showing saved episodes."),
      findsOneWidget,
    );

    podcasts.refreshResult = const Ok(null);
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(find.textContaining("Couldn't refresh"), findsNothing);
    expect(find.textContaining('Updated '), findsOneWidget);
  });

  testWidgets('fits large text, wide screens and dark mode', (tester) async {
    tester.platformDispatcher
      ..textScaleFactorTestValue = 2
      ..platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    for (final size in const [Size(320, 700), Size(1000, 700)]) {
      await _open(tester, inbox: _inbox(), size: size);
      await _swipe(tester, 'Episode 2', -200);
      expect(tester.takeException(), isNull);
    }
  });
}

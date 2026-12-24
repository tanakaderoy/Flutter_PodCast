import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/queue/domain/queue_repository.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_button.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const _feed = 'https://feeds.test/a.xml';

final _episodes = [for (var i = 1; i <= 3; i++) testEpisode(_feed, i)];
final _ids = [for (final e in _episodes) e.id];

FakeQueueRepository _seeded() => FakeQueueRepository()..seed(_episodes);

Future<FakeQueueRepository> _openQueue(
  WidgetTester tester, {
  FakePlaybackEngine? engine,
  FakePodcastRepository? podcasts,
  FakeQueueRepository? queue,
}) async {
  final repo = queue ?? _seeded();
  final c = await pumpApp(
    tester,
    queue: repo,
    engine: engine,
    podcasts: podcasts,
  );
  await settle(tester);
  unawaited(routerOf(c).push<void>('/queue'));
  // The page transition, then the queue's first answer.
  await settle(tester);
  await settle(tester);
  return repo;
}

double _y(WidgetTester tester, String title) =>
    tester.getTopLeft(find.text(title)).dy;

void main() {
  testWidgets('dragging a handle reorders the queue', (tester) async {
    final queue = await _openQueue(tester);
    expect(find.text('Next · 3 episodes · 1 hr 30 min'), findsOneWidget);

    final handle = find.byIcon(Icons.drag_indicator_rounded).at(2);
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, -25));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await settle(tester);

    expect(queue.ids, [_ids[2], _ids[0], _ids[1]]);
    expect(_y(tester, 'Episode 3'), lessThan(_y(tester, 'Episode 1')));
  });

  testWidgets('the row menu moves episodes without dragging', (tester) async {
    final queue = await _openQueue(tester);
    await tester.tap(find.byTooltip('More options').last);
    await settle(tester);
    await tester.tap(find.text('Move to top'));
    await settle(tester);
    expect(queue.ids, [_ids[2], _ids[0], _ids[1]]);
  });

  testWidgets('swiping removes an episode, and Undo restores it', (
    tester,
  ) async {
    final queue = await _openQueue(tester);
    await tester.drag(find.text('Episode 2'), const Offset(-500, 0));
    await settle(tester);
    expect(queue.ids, [_ids[0], _ids[2]]);
    expect(find.text('Episode 2'), findsNothing);
    expect(find.text('Removed from Up next'), findsWidgets);
    await settle(tester);

    await tester.tap(find.text('Undo').last);
    await settle(tester);
    expect(queue.ids, _ids);
    expect(find.text('Episode 2'), findsOneWidget);
  });

  testWidgets('Clear empties the queue and can be undone', (tester) async {
    final queue = await _openQueue(tester);
    await tester.tap(find.text('Clear'));
    await settle(tester);
    expect(queue.ids, isEmpty);
    expect(find.text('Nothing up next'), findsOneWidget);
    expect(find.text('Clear'), findsNothing);
    await settle(tester);

    await tester.tap(find.text('Undo').last);
    await settle(tester);
    expect(queue.ids, _ids);
  });

  testWidgets('the loaded episode shows as now playing, not up next', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    await engine.playEpisode(_episodes[0]);
    await _openQueue(tester, engine: engine);
    expect(find.text('Now playing'), findsOneWidget);
    expect(find.text('Next · 2 episodes · 1 hr'), findsOneWidget);
  });

  testWidgets('an empty queue explains how to fill it', (tester) async {
    await _openQueue(tester, queue: FakeQueueRepository());
    expect(find.text('Nothing up next'), findsOneWidget);
    await tester.tap(find.text('Go to Library'));
    await settle(tester);
    expect(find.text('No shows yet'), findsOneWidget);
  });

  testWidgets('Now Playing opens Up next with a count', (tester) async {
    final engine = FakePlaybackEngine();
    await engine.playEpisode(_episodes[0]);
    await pumpApp(tester, engine: engine, queue: _seeded());
    await settle(tester);
    await tester.tap(find.text('Episode 1'));
    await settle(tester);

    expect(
      find.descendant(of: find.byType(UpNextButton), matching: find.text('2')),
      findsOneWidget,
    );
    await tester.tap(find.byType(UpNextButton));
    await settle(tester);
    expect(find.text('Episode 3'), findsOneWidget);
  });

  testWidgets('Go to Library from Now Playing closes the player', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    await engine.playEpisode(_episodes[0]);
    await pumpApp(tester, engine: engine);
    await settle(tester);
    await tester.tap(find.text('Episode 1'));
    await settle(tester);
    await tester.tap(find.byType(UpNextButton));
    await settle(tester);
    await settle(tester);

    await tester.tap(find.text('Go to Library'));
    await settle(tester);
    await settle(tester);

    expect(find.text('No shows yet').hitTestable(), findsOneWidget);
    expect(find.byType(UpNextButton).hitTestable(), findsNothing);
  });

  testWidgets('episode actions add to the queue', (tester) async {
    final podcasts = FakePodcastRepository()
      ..put(const Podcast(feedUrl: _feed, title: 'Show'), _episodes);
    final queue = FakeQueueRepository();
    for (final e in _episodes) {
      queue.known[e.id] = QueuedEpisode(e);
    }
    final c = await pumpApp(tester, podcasts: podcasts, queue: queue);
    routerOf(c).go('/home/podcast?feedUrl=${Uri.encodeComponent(_feed)}');
    await settle(tester);

    Future<void> choose(int row, String action) async {
      final button = find.byType(QueueButton).at(row);
      await tester.ensureVisible(button);
      await settle(tester);
      await tester.tap(button);
      await settle(tester);
      await tester.tap(find.text(action));
      await settle(tester);
    }

    await choose(0, 'Add to end of queue');
    expect(find.text('Added to Up next'), findsOneWidget);
    await choose(1, 'Play next');
    expect(queue.ids, [_ids[1], _ids[0]]);
    await choose(0, 'Remove from Up next');
    expect(queue.ids, [_ids[1]]);
  });

  testWidgets('search results offer the queue actions', (tester) async {
    final podcasts = FakePodcastRepository()
      ..put(const Podcast(feedUrl: _feed, title: 'Show'), _episodes);
    final queue = FakeQueueRepository();
    for (final e in _episodes) {
      queue.known[e.id] = QueuedEpisode(e);
    }
    final c = await pumpApp(
      tester,
      podcasts: podcasts,
      queue: queue,
      size: const Size(412, 1600),
    );
    routerOf(c).go('/home/podcast?feedUrl=${Uri.encodeComponent(_feed)}');
    await settle(tester);
    await tester.tap(find.byTooltip('Search episodes'));
    await settle(tester);
    await tester.enterText(find.byType(SearchBar), 'episode 2');
    await settle(tester);
    await settle(tester);

    expect(find.byType(QueueButton), findsOneWidget);
    await tester.tap(find.byType(QueueButton));
    await settle(tester);
    await tester.tap(find.text('Play next'));
    await settle(tester);
    expect(queue.ids, [_ids[1]]);
  });

  testWidgets('continuous playback can be switched off', (tester) async {
    final store = InMemoryKeyValueStore(onboardingDone: true);
    await pumpApp(tester, store: store, initialLocation: '/settings');
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Continuous playback'), 200);
    await tester.tap(find.text('Continuous playback'));
    await settle(tester);
    expect(store.getBool('continuous_playback'), isFalse);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:pod_cast_app/ui/components/particle_burst.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const _feed = 'https://feeds.test/a.xml';
const _show = Podcast(feedUrl: _feed, title: 'My Show');

final _episodes = [for (var i = 2; i >= 1; i--) testEpisode(_feed, i)];

FakeInboxRepository _inbox() => FakeInboxRepository()
  ..items = [
    for (final e in _episodes)
      InboxItem(EpisodeWithState(e), podcastTitle: _show.title),
  ];

Future<void> _open(
  WidgetTester tester,
  FakeInboxRepository inbox, {
  Size size = const Size(412, 892),
  FakePodcastRepository? podcasts,
}) async {
  final library = FakeLibraryRepository();
  await library.subscribe(_show);
  await pumpApp(
    tester,
    initialLocation: '/inbox',
    size: size,
    inbox: inbox,
    library: library,
    podcasts: podcasts,
    store: InMemoryKeyValueStore(
      onboardingDone: true,
      values: {'last_feed_refresh_at': DateTime.now().millisecondsSinceEpoch},
    ),
  );
  await settle(tester);
}

void _reduceMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
}

/// How opaque the highlight behind the first row is.
double _highlight(WidgetTester tester) => tester
    .widget<ColoredBox>(find.byKey(const ValueKey('inbox-highlight')).first)
    .color
    .a;

Future<void> _pull(WidgetTester tester) async {
  await tester.fling(find.text('Episode 1'), const Offset(0, 500), 1000);
  // The indicator's own animation, then the refresh.
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  for (final size in const [Size(412, 892), Size(1000, 800)]) {
    testWidgets('the Inbox badge counts new episodes at ${size.width}', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final inbox = _inbox()..fresh.add(_episodes.first.id);
      await _open(tester, inbox, size: size);

      expect(find.widgetWithText(Badge, '1'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('1 new episode')), findsOne);

      await inbox.markNew([for (var i = 0; i < 120; i++) 'x$i']);
      await settle(tester);
      expect(find.widgetWithText(Badge, '99+'), findsOneWidget);
      handle.dispose();
    });
  }

  testWidgets('new rows have a dot; mark all seen clears it, with undo', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final inbox = _inbox()..fresh.add(_episodes.first.id);
    await _open(tester, inbox);

    expect(find.byType(NewDot), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Episode 2, My Show, New')), findsOne);

    final button = find.byTooltip('Mark all as seen');
    expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(48));
    await tester.tap(button);
    await settle(tester);
    expect(find.byType(NewDot), findsNothing);
    expect(find.widgetWithText(Badge, '1'), findsNothing);

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(find.byType(NewDot), findsOneWidget);
    handle.dispose();
  });

  testWidgets('archive by swiping removes the row, with undo', (tester) async {
    final inbox = _inbox();
    await _open(tester, inbox);

    await tester.drag(find.text('Episode 2'), const Offset(-200, 0));
    await settle(tester);
    await tester.tap(find.text('Archive'));
    await settle(tester);
    await settle(tester);
    expect(inbox.archived, {_episodes.first.id});
    expect(find.text('Episode 2'), findsNothing);
    expect(find.text('Episode 1'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(find.text('Episode 2'), findsOneWidget);
  });

  testWidgets('archive from the menu, then caught up with a burst', (
    tester,
  ) async {
    final inbox = _inbox();
    await _open(tester, inbox);

    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('More options').first);
      await settle(tester);
      await tester.tap(find.text('Archive'));
      // In small steps, to catch the burst while it plays.
      for (var step = 0; step < 8; step++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    expect(find.text("You're all caught up"), findsOneWidget);
    expect(find.byKey(const ValueKey('caught-up-burst')), findsOneWidget);
  });

  testWidgets('reduced motion: no burst', (tester) async {
    _reduceMotion(tester);
    await _open(tester, FakeInboxRepository());

    expect(find.text("You're all caught up"), findsOneWidget);
    expect(find.byKey(const ValueKey('caught-up-burst')), findsNothing);
  });

  testWidgets('rows found by a refresh flash once', (tester) async {
    final inbox = _inbox();
    final id = _episodes.first.id;
    inbox.added[_feed] = [
      NewEpisode(id: id, title: 'Episode 2', podcastTitle: _show.title),
    ];
    await _open(tester, inbox);
    expect(_highlight(tester), 0);

    await _pull(tester);
    expect(_highlight(tester), greaterThan(0));
    expect(find.text('1 new episode'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(_highlight(tester), 0);
  });

  testWidgets('reduced motion: no flash', (tester) async {
    _reduceMotion(tester);
    final inbox = _inbox();
    inbox.added[_feed] = [
      NewEpisode(
        id: _episodes.first.id,
        title: 'Episode 2',
        podcastTitle: _show.title,
      ),
    ];
    await _open(tester, inbox);

    await _pull(tester);
    expect(find.text('1 new episode'), findsOneWidget);
    expect(_highlight(tester), 0);
  });

  testWidgets('archiving twice during the slide-out can still be undone', (
    tester,
  ) async {
    final inbox = _inbox();
    await _open(tester, inbox);

    final actions = tester
        .widget<EpisodeRow>(find.byType(EpisodeRow).first)
        .semanticActions;
    final archive = actions.entries
        .firstWhere((a) => a.key.label == 'Archive')
        .value;
    archive();
    await tester.pump(const Duration(milliseconds: 100));
    archive();
    await settle(tester);
    await settle(tester);
    expect(find.text('Episode 2'), findsNothing);

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(find.text('Episode 2'), findsOneWidget);
  });

  test('the caught-up burst clears the icon it comes from', () {
    final canvas = TestRecordingCanvas();
    ParticleBurstPainter(
      progress: 0.5,
      count: 6,
      startRadius: 72,
      colors: const [Color(0xff000000)],
    ).paint(canvas, const Size(160, 160));

    final dots = [
      for (final call in canvas.invocations)
        if (call.invocation.memberName == #drawCircle)
          call.invocation.positionalArguments.first as Offset,
    ];
    expect(dots, isNotEmpty);
    for (final dot in dots) {
      // Past the 160dp circle's edge.
      expect((dot - const Offset(80, 80)).distance, greaterThan(80));
    }
  });
}

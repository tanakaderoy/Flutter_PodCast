import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const _feed = 'https://feeds.test/a.xml';
const _show = Podcast(feedUrl: _feed, title: 'My Show');

final _episodes = [for (var i = 2; i >= 1; i--) testEpisode(_feed, i)];

FakePodcastRepository _repo() => FakePodcastRepository()..put(_show, _episodes);

Future<void> _open(
  WidgetTester tester, {
  required String route,
  required FakeInboxRepository inbox,
  FakePlaybackEngine? engine,
  FakePodcastRepository? podcasts,
}) async {
  final c = await pumpApp(
    tester,
    podcasts: podcasts ?? _repo(),
    inbox: inbox,
    engine: engine,
  );
  await settle(tester);
  unawaited(routerOf(c).push<void>(route));
  await settle(tester);
  await settle(tester);
}

List<String> _actions(WidgetTester tester, String title) {
  final node = tester.getSemantics(find.bySemanticsLabel(RegExp('^$title, ')));
  return [
    for (final id in node.getSemanticsData().customSemanticsActionIds!)
      CustomSemanticsAction.getAction(id)!.label!,
  ];
}

void main() {
  testWidgets('a row menu marks played, with undo, then unplayed', (
    tester,
  ) async {
    final inbox = FakeInboxRepository();
    await _open(tester, route: Routes.podcast(_feed), inbox: inbox);
    final id = _episodes.first.id;

    await tester.tap(find.byTooltip('Add to Up next').first);
    await settle(tester);
    await tester.tap(find.text('Mark played'));
    await settle(tester);
    expect(inbox.states[id]?.played, isTrue);
    expect(find.text('Marked as played'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(inbox.states, isEmpty);

    await inbox.markPlayed(_episodes.first);
    await tester.tap(find.byTooltip('Add to Up next').first);
    await settle(tester);
    await tester.tap(find.text('Mark unplayed'));
    await settle(tester);
    expect(inbox.states[id]?.played, isFalse);
  });

  testWidgets('the older action leaves out the loaded episode', (tester) async {
    final inbox = FakeInboxRepository();
    final engine = FakePlaybackEngine();
    await engine.playEpisode(_episodes.last, autoplay: false);
    await _open(
      tester,
      route: Routes.podcast(_feed),
      inbox: inbox,
      engine: engine,
    );

    await tester.tap(find.byTooltip('Add to Up next').first);
    await settle(tester);
    await tester.tap(find.text('Mark all older as played'));
    await settle(tester);
    expect(inbox.olderCalls, [(_episodes.first.id, _episodes.last.id)]);
    expect(find.text('No older unplayed episodes'), findsOneWidget);
  });

  testWidgets('screen readers can mark a row', (tester) async {
    final handle = tester.ensureSemantics();
    final engine = FakePlaybackEngine();
    await engine.playEpisode(_episodes.last, autoplay: false);
    await _open(
      tester,
      route: Routes.podcast(_feed),
      inbox: FakeInboxRepository(),
      engine: engine,
    );

    expect(
      _actions(tester, 'Episode 2'),
      containsAll(['Mark played', 'Mark all older as played']),
    );
    // The loaded episode cannot be marked: the player writes its progress.
    expect(_actions(tester, 'Episode 1'), isNot(contains('Mark played')));
    handle.dispose();
  });

  testWidgets('the episode screen toggles played', (tester) async {
    final inbox = FakeInboxRepository();
    final id = _episodes.first.id;
    await _open(tester, route: Routes.episode(id), inbox: inbox);

    await tester.tap(find.text('Mark played'));
    await settle(tester);
    expect(inbox.states[id]?.played, isTrue);
    await tester.tap(find.text('Mark unplayed'));
    await settle(tester);
    expect(inbox.states[id]?.played, isFalse);
    expect(find.text('Mark played'), findsOneWidget);
  });

  testWidgets('marking older says how many, and undoes them', (tester) async {
    final inbox = FakeInboxRepository()..catalogue.addAll(_episodes);
    await _open(tester, route: Routes.podcast(_feed), inbox: inbox);

    await tester.tap(find.byTooltip('Add to Up next').first);
    await settle(tester);
    await tester.tap(find.text('Mark all older as played'));
    await settle(tester);
    expect(inbox.states.keys, [_episodes.last.id]);
    expect(find.text('Marked 1 older episode as played'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(inbox.states, isEmpty);
  });

  testWidgets('an episode loaded while the sheet is open is not marked', (
    tester,
  ) async {
    final inbox = FakeInboxRepository();
    final engine = FakePlaybackEngine();
    await _open(
      tester,
      route: Routes.podcast(_feed),
      inbox: inbox,
      engine: engine,
    );

    await tester.tap(find.byTooltip('Add to Up next').first);
    await settle(tester);
    await engine.playEpisode(_episodes.first);
    await settle(tester);
    await tester.tap(find.text('Mark played'));
    await settle(tester);
    expect(inbox.states, isEmpty);
    expect(
      find.text('Not marked: this episode is in the player'),
      findsOneWidget,
    );
  });

  testWidgets('a mark still happens if the row goes while the sheet is open', (
    tester,
  ) async {
    final inbox = FakeInboxRepository();
    final podcasts = _repo();
    await _open(
      tester,
      route: Routes.podcast(_feed),
      inbox: inbox,
      podcasts: podcasts,
    );

    await tester.tap(find.byTooltip('Add to Up next').first);
    await settle(tester);
    podcasts.put(_show, [_episodes.last]);
    await settle(tester);
    expect(find.text('Episode 2'), findsNothing);
    await tester.tap(find.text('Mark played'));
    await settle(tester);
    expect(inbox.states[_episodes.first.id]?.played, isTrue);
    expect(find.text('Marked as played'), findsOneWidget);
  });

  testWidgets('a double tap opens one sheet', (tester) async {
    await _open(
      tester,
      route: Routes.podcast(_feed),
      inbox: FakeInboxRepository(),
    );

    // Pressed twice before the sheet is up; a second tap() would miss it.
    final button = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.playlist_add_rounded).first,
    );
    button.onPressed!();
    button.onPressed!();
    await settle(tester);
    expect(find.text('Mark played'), findsOneWidget);
  });
}

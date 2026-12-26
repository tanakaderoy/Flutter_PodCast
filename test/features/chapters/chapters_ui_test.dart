import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/features/chapters/data/chapters_providers.dart';
import 'package:pod_cast_app/features/chapters/domain/chapters_repository.dart';
import 'package:pod_cast_app/features/chapters/presentation/chapter_providers.dart';
import 'package:pod_cast_app/features/player/presentation/now_playing_screen.dart';
import 'package:pod_cast_app/features/player/presentation/play_pause_button.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

final _list = ChapterList(
  chapters: const [
    Chapter(start: Duration.zero, title: 'Intro'),
    Chapter(start: Duration(minutes: 5), title: 'Interview'),
    Chapter(start: Duration(minutes: 8), title: 'Sponsor', toc: false),
    Chapter(start: Duration(minutes: 10), title: ''),
  ],
);

class _Repository implements ChaptersRepository {
  _Repository(this.result);

  Result<ChapterList> result;
  int calls = 0;

  @override
  Stream<Result<ChapterList>> chapters(String episodeId, String url) {
    calls++;
    return Stream.value(result);
  }
}

Future<FakePlaybackEngine> _open(
  WidgetTester tester,
  _Repository repository, {
  String? chaptersUrl = 'https://feeds.test/1.json',
  Size size = const Size(412, 892),
}) async {
  final engine = FakePlaybackEngine();
  await pumpApp(
    tester,
    engine: engine,
    initialLocation: Routes.player,
    size: size,
    overrides: [chaptersRepositoryProvider.overrideWithValue(repository)],
  );
  await engine.playEpisode(
    testEpisode('f', 1).copyWith(chaptersUrl: chaptersUrl),
    autoplay: false,
  );
  await settle(tester);
  return engine;
}

Future<void> _moveTo(
  WidgetTester tester,
  FakePlaybackEngine engine,
  Duration position,
) async {
  engine.emit(engine.currentSnapshot.copyWith(position: position));
  // The title cross-fades after the frame that sees the new position.
  await settle(tester);
  await settle(tester);
}

IconButton _button(WidgetTester tester, String tooltip) => tester.widget(
  find.ancestor(of: find.byTooltip(tooltip), matching: find.byType(IconButton)),
);

void main() {
  test('a silent chapter gives the title, the listed one stays lit', () {
    final state = chapterStateAt(_list, const Duration(minutes: 9));

    expect(state.title, 'Sponsor');
    expect(state.listed?.title, 'Interview');
    expect(state.hasPrevious, isTrue);
    expect(state.hasNext, isTrue);
  });

  testWidgets('the title follows playback', (tester) async {
    final engine = await _open(tester, _Repository(Ok(_list)));
    expect(find.text('Intro'), findsOneWidget);

    await _moveTo(tester, engine, const Duration(minutes: 6));

    expect(find.text('Interview'), findsOneWidget);
    expect(find.text('Intro'), findsNothing);
  });

  testWidgets('previous and next seek to the neighbouring chapters', (
    tester,
  ) async {
    final engine = await _open(tester, _Repository(Ok(_list)));
    expect(_button(tester, 'Previous chapter').onPressed, isNull);

    await _moveTo(tester, engine, const Duration(minutes: 5, seconds: 1));
    await tester.tap(find.byTooltip('Next chapter'));
    await tester.tap(find.byTooltip('Previous chapter'));

    expect(
      engine.calls,
      containsAllInOrder(['seek:0:10:00.000000', 'seek:0:00:00.000000']),
    );
  });

  testWidgets('the list hides silent chapters and seeks on tap', (
    tester,
  ) async {
    final engine = await _open(tester, _Repository(Ok(_list)));

    await tester.tap(find.byTooltip('Show chapters'));
    await settle(tester);

    expect(find.text('Sponsor'), findsNothing);
    expect(find.text('Chapter 3'), findsOneWidget);
    expect(find.text('5:00 · 5 min'), findsOneWidget);
    final intro = tester.widget<ListTile>(
      find.ancestor(
        of: find.text('0:00 · 5 min'),
        matching: find.byType(ListTile),
      ),
    );
    expect(intro.selected, isTrue);

    await tester.tap(find.text('Interview'));
    expect(engine.calls, contains('seek:0:05:00.000000'));
  });

  testWidgets('a failed load can be retried', (tester) async {
    final repository = _Repository(const Err(ParseFailure('bad')));
    await _open(tester, repository);
    expect(find.text("Couldn't load chapters"), findsOneWidget);

    repository.result = Ok(_list);
    await tester.tap(find.text('Retry'));
    await settle(tester);

    expect(find.text('Intro'), findsOneWidget);
    expect(repository.calls, 2);
  });

  testWidgets('an episode without chapters has no chapter controls', (
    tester,
  ) async {
    final repository = _Repository(Ok(_list));
    await _open(tester, repository, chaptersUrl: null);

    expect(find.byTooltip('Next chapter'), findsNothing);
    expect(repository.calls, 0);
  });

  testWidgets('an empty chapter file shows nothing', (tester) async {
    await _open(tester, _Repository(Ok(ChapterList(chapters: const []))));

    expect(find.byTooltip('Next chapter'), findsNothing);
    expect(find.text('Chapters'), findsNothing);
  });

  testWidgets('a chapter past the end of the audio cannot be jumped to', (
    tester,
  ) async {
    final engine = await _open(
      tester,
      _Repository(
        Ok(
          ChapterList(
            chapters: const [
              Chapter(start: Duration.zero, title: 'Intro'),
              Chapter(start: Duration(minutes: 45), title: 'Beyond'),
            ],
          ),
        ),
      ),
    );
    expect(_button(tester, 'Next chapter').onPressed, isNull);

    await tester.tap(find.byTooltip('Show chapters'));
    await settle(tester);
    await tester.tap(find.text('Beyond'), warnIfMissed: false);

    expect(engine.calls.where((c) => c.startsWith('seek')), isEmpty);
  });

  // Window size, then the system insets at top and bottom.
  for (final (size, top, bottom) in const [
    (Size(360, 640), 0.0, 0.0),
    (Size(360, 640), 24.0, 48.0),
    (Size(640, 360), 0.0, 0.0),
    (Size(640, 360), 24.0, 0.0),
    (Size(800, 360), 24.0, 0.0),
    (Size(580, 340), 24.0, 0.0),
    (Size(915, 412), 24.0, 0.0),
  ]) {
    testWidgets('play stays in a $size window, insets $top and $bottom', (
      tester,
    ) async {
      tester.view.padding = FakeViewPadding(top: top, bottom: bottom);
      tester.view.viewPadding = FakeViewPadding(top: top, bottom: bottom);
      await _open(tester, _Repository(Ok(_list)), size: size);

      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Next chapter'), findsOneWidget);
      final play = tester.getRect(
        find.descendant(
          of: find.byType(NowPlayingScreen),
          matching: find.byType(PlayPauseButton),
        ),
      );
      expect(play.top, greaterThanOrEqualTo(top));
      expect(play.bottom, lessThanOrEqualTo(size.height - bottom));
      expect(play.left, greaterThanOrEqualTo(0));
      expect(play.right, lessThanOrEqualTo(size.width));
    });
  }
}

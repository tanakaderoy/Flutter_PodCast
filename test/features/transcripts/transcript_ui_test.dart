import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/player/presentation/now_playing_screen.dart';
import 'package:pod_cast_app/features/player/presentation/play_pause_button.dart';
import 'package:pod_cast_app/features/transcripts/data/transcript_providers.dart';
import 'package:pod_cast_app/features/transcripts/domain/transcript_repository.dart';
import 'package:pod_cast_app/features/transcripts/presentation/transcript_lines.dart';
import 'package:pod_cast_app/features/transcripts/presentation/transcript_view.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/fold.dart';
import '../../helpers/pump_app.dart';

const _refs = [
  TranscriptRef(url: 'https://feeds.test/1.vtt', type: 'text/vtt'),
];

/// Forty cues of ten seconds each.
final _timed = Transcript(
  format: TranscriptFormat.vtt,
  cues: [
    for (var i = 0; i < 40; i++)
      TranscriptCue(
        start: Duration(seconds: i * 10),
        end: Duration(seconds: i * 10 + 10),
        text: 'Line number $i',
        speaker: i < 20 ? 'Ada' : 'Grace',
      ),
  ],
);

class _Repository implements TranscriptRepository {
  _Repository(this.result);

  Result<Transcript> result;
  int calls = 0;
  final saved = <String>[];

  /// Newer copies, as a background refresh delivers them.
  // ignore: close_sinks, nothing to release in a test.
  final refreshes = StreamController<Result<Transcript>>.broadcast();

  @override
  Stream<Result<Transcript>> transcript(TranscriptSource source) async* {
    calls++;
    yield result;
    yield* refreshes.stream;
  }

  @override
  Future<void> saveForOffline(TranscriptSource source) async =>
      saved.add(source.episodeId);
}

Future<FakePlaybackEngine> _play(
  WidgetTester tester,
  _Repository repository, {
  List<TranscriptRef> refs = _refs,
  Size size = const Size(412, 892),
}) async {
  final engine = FakePlaybackEngine();
  await pumpApp(
    tester,
    engine: engine,
    initialLocation: Routes.player,
    size: size,
    overrides: [transcriptRepositoryProvider.overrideWithValue(repository)],
  );
  await engine.playEpisode(
    testEpisode('f', 1).copyWith(transcripts: refs),
    autoplay: false,
  );
  await settle(tester);
  return engine;
}

Future<void> _openTranscript(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Transcript'));
  await settle(tester);
  await settle(tester);
}

Future<void> _moveTo(
  WidgetTester tester,
  FakePlaybackEngine engine,
  Duration position,
) async {
  engine.emit(engine.currentSnapshot.copyWith(position: position));
  await settle(tester);
  await settle(tester);
}

/// The text of the highlighted line.
Finder _selected(String text) => find.ancestor(
  of: find.text(text),
  matching: find.byWidgetPredicate(
    (w) => w is Semantics && (w.properties.selected ?? false),
  ),
);

void main() {
  test('long static text is split into paragraphs and searched', () {
    final lines = transcriptLines(
      Transcript(
        format: TranscriptFormat.plainText,
        plainText: 'Hello World\n\n${'word ' * 300}end',
      ),
    );

    expect(lines.first.text, 'Hello World');
    expect(lines.length, greaterThan(3));
    expect(lines.every((l) => l.text.length <= 500), isTrue);
    expect(searchLines(lines, 'WORLD'), [(line: 0, start: 6, end: 11)]);
    expect(searchLines(lines, 'end').single.line, lines.length - 1);
    expect(searchLines(lines, '  '), isEmpty);
  });

  testWidgets('an episode without a transcript has no button', (tester) async {
    await _play(tester, _Repository(Ok(_timed)), refs: const []);

    expect(find.byTooltip('Transcript'), findsNothing);
  });

  testWidgets('the current line is highlighted and followed', (tester) async {
    final engine = await _play(tester, _Repository(Ok(_timed)));
    await _openTranscript(tester);
    expect(_selected('Line number 0'), findsOneWidget);
    expect(find.text('Ada · 0:00'), findsOneWidget);

    await _moveTo(tester, engine, const Duration(seconds: 305));

    expect(_selected('Line number 30'), findsOneWidget);
    expect(find.text('Back to current'), findsNothing);
  });

  testWidgets('it opens at the current line', (tester) async {
    final engine = await _play(tester, _Repository(Ok(_timed)));
    await _moveTo(tester, engine, const Duration(seconds: 255));

    await _openTranscript(tester);

    expect(_selected('Line number 25'), findsOneWidget);
  });

  testWidgets('scrolling stops following until asked back', (tester) async {
    final engine = await _play(tester, _Repository(Ok(_timed)));
    await _openTranscript(tester);

    await tester.drag(find.text('Line number 5'), const Offset(0, -2000));
    await settle(tester);
    expect(find.text('Line number 0'), findsNothing);
    await _moveTo(tester, engine, const Duration(seconds: 15));
    expect(find.text('Line number 1'), findsNothing);

    await tester.tap(find.text('Back to current'));
    await settle(tester);
    await settle(tester);

    expect(_selected('Line number 1'), findsOneWidget);
    expect(find.text('Back to current'), findsNothing);
  });

  testWidgets('tapping a line seeks to it', (tester) async {
    final engine = await _play(tester, _Repository(Ok(_timed)));
    await _openTranscript(tester);

    await tester.tap(find.text('Line number 3'));

    expect(engine.calls, contains('seek:0:00:30.000000'));
  });

  testWidgets('search steps through the matches', (tester) async {
    await _play(tester, _Repository(Ok(_timed)));
    await _openTranscript(tester);

    await tester.enterText(find.byType(TextField), 'number 3');
    await settle(tester);
    await settle(tester);
    // 3 and 30 to 39.
    expect(find.text('1/11'), findsOneWidget);

    await tester.tap(find.byTooltip('Previous match'));
    await settle(tester);
    await settle(tester);

    expect(find.text('11/11'), findsOneWidget);
    expect(find.text('Line number 39', findRichText: true), findsOneWidget);
    expect(find.text('Back to current'), findsOneWidget);

    await tester.tap(find.byTooltip('Next match'));
    await settle(tester);
    expect(find.text('1/11'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await settle(tester);
    expect(find.byTooltip('Next match'), findsNothing);
  });

  /// [_timed] with [added] new cues before it and corrected last words.
  Transcript corrected(int added) => Transcript(
    format: TranscriptFormat.vtt,
    cues: [
      for (var i = 0; i < added; i++)
        TranscriptCue(
          start: Duration(milliseconds: i),
          text: 'Added $i',
        ),
      ..._timed.cues.take(39),
      _timed.cues.last.copyWith(text: 'Corrected'),
    ],
  );

  for (final added in const [0, 3]) {
    testWidgets('a refresh adding $added lines leaves the reader in place', (
      tester,
    ) async {
      final repository = _Repository(Ok(_timed));
      final engine = await _play(tester, repository);
      await _openTranscript(tester);
      await tester.drag(find.text('Line number 5'), const Offset(0, -700));
      await settle(tester);
      final line = find.text('Line number 14');
      final before = tester.getTopLeft(line);

      repository.refreshes.add(Ok(corrected(added)));
      await settle(tester);
      await settle(tester);

      expect(tester.getTopLeft(line), before);
      expect(find.text('Back to current'), findsOneWidget);
      await _moveTo(tester, engine, const Duration(seconds: 15));
      expect(tester.getTopLeft(line), before);
    });
  }

  testWidgets('a refresh during a search does not jump to the match', (
    tester,
  ) async {
    final repository = _Repository(Ok(_timed));
    await _play(tester, repository);
    await _openTranscript(tester);
    await tester.enterText(find.byType(TextField), 'number 2');
    await settle(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await settle(tester);
    final line = find.text('Line number 14', findRichText: true);
    final before = tester.getTopLeft(line);

    repository.refreshes.add(Ok(corrected(0)));
    await settle(tester);
    await settle(tester);

    expect(tester.getTopLeft(line), before);
  });

  testWidgets('next returns to the only match', (tester) async {
    await _play(tester, _Repository(Ok(_timed)));
    await _openTranscript(tester);
    await tester.enterText(find.byType(TextField), 'number 17');
    await settle(tester);
    await settle(tester);
    final match = find.text('Line number 17', findRichText: true);
    expect(match, findsOneWidget);

    await tester.drag(match, const Offset(0, -3000));
    await settle(tester);
    expect(match, findsNothing);
    await tester.tap(find.byTooltip('Next match'));
    await settle(tester);
    await settle(tester);

    expect(match, findsOneWidget);
  });

  test('splitting a long text without spaces is fast', () {
    final transcript = Transcript(
      format: TranscriptFormat.plainText,
      plainText: 'x' * 2000000,
    );
    final watch = Stopwatch()..start();

    final lines = transcriptLines(transcript);

    expect(lines.length, 4000);
    // Searching back through the whole text each time takes many seconds.
    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
  });

  testWidgets('with Wi-Fi only on, saving waits for Wi-Fi', (tester) async {
    final downloads = FakeDownloadRepository();
    final episode = testEpisode('f', 1).copyWith(transcripts: _refs);
    downloads.entryEpisodes[episode.id] = episode;
    downloads.rows[episode.id] = DownloadInfo(
      episodeId: episode.id,
      status: DownloadStatus.complete,
      updatedAt: DateTime.utc(2026),
    );
    final repository = _Repository(Ok(_timed));
    final network = FakeNetworkStatus()..unmetered = false;
    await pumpApp(
      tester,
      downloads: downloads,
      network: network,
      overrides: [transcriptRepositoryProvider.overrideWithValue(repository)],
    );
    await settle(tester);
    expect(repository.saved, isEmpty);

    network.connect(unmetered: true);
    await settle(tester);
    network.connect(unmetered: true);
    await settle(tester);

    expect(repository.saved, [episode.id]);
  });

  testWidgets('static text is shown without follow', (tester) async {
    await _play(
      tester,
      _Repository(
        const Ok(
          Transcript(
            format: TranscriptFormat.html,
            plainText: '<b>not markup</b>\nSecond paragraph',
          ),
        ),
      ),
    );
    await _openTranscript(tester);

    expect(find.text('<b>not markup</b>'), findsOneWidget);
    expect(find.text('Second paragraph'), findsOneWidget);
    expect(find.text('Back to current'), findsNothing);
  });

  testWidgets('a failed load can be retried', (tester) async {
    final repository = _Repository(const Err(ParseFailure('bad')));
    await _play(tester, repository);
    await _openTranscript(tester);
    expect(find.text("Couldn't load the transcript"), findsOneWidget);

    repository.result = Ok(_timed);
    await tester.tap(find.text('Retry'));
    await settle(tester);

    expect(find.text('Line number 0'), findsOneWidget);
    expect(repository.calls, 2);
  });

  testWidgets('in tabletop it replaces the artwork above the fold', (
    tester,
  ) async {
    const size = Size(412, 892);
    tester.view.displayFeatures = [horizontalFold(size, at: 446)];
    await _play(tester, _Repository(Ok(_timed)));
    final toggle = find.byTooltip('Transcript');
    expect(tester.getRect(toggle).top, greaterThan(446));

    await tester.tap(toggle);
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(
      tester.getRect(find.byType(TranscriptView)).bottom,
      lessThanOrEqualTo(446),
    );
    expect(find.text('Line number 0'), findsOneWidget);
    expect(find.byType(Slider).hitTestable(), findsOneWidget);

    await tester.tap(toggle);
    await settle(tester);
    expect(find.byType(TranscriptView), findsNothing);
  });

  testWidgets('back closes the transcript, not the player', (tester) async {
    await _play(tester, _Repository(Ok(_timed)));
    await _openTranscript(tester);

    await tester.binding.handlePopRoute();
    await settle(tester);

    expect(find.byType(TextField), findsNothing);
    expect(find.byType(NowPlayingScreen), findsOneWidget);
  });

  testWidgets('downloaded episodes get their transcript saved', (tester) async {
    final downloads = FakeDownloadRepository();
    final episode = testEpisode('f', 1).copyWith(transcripts: _refs);
    downloads.entryEpisodes[episode.id] = episode;
    final repository = _Repository(Ok(_timed));
    await pumpApp(
      tester,
      downloads: downloads,
      overrides: [transcriptRepositoryProvider.overrideWithValue(repository)],
    );
    await settle(tester);
    DownloadInfo info(DownloadStatus status) => DownloadInfo(
      episodeId: episode.id,
      status: status,
      updatedAt: DateTime.utc(2026),
    );

    await downloads.upsert(info(DownloadStatus.running));
    await settle(tester);
    expect(repository.saved, isEmpty);

    await downloads.upsert(info(DownloadStatus.complete));
    await settle(tester);
    await downloads.upsert(info(DownloadStatus.complete));
    await settle(tester);

    expect(repository.saved, [episode.id]);
  });

  // Window size, insets at top and bottom, then the keyboard height. From
  // 600dp wide the rail behind the dialog is what a keyboard squeezes.
  for (final (size, top, bottom, keyboard) in const [
    (Size(360, 640), 0.0, 0.0, 280.0),
    (Size(640, 360), 24.0, 0.0, 0.0),
    (Size(580, 340), 24.0, 0.0, 180.0),
  ]) {
    testWidgets('fits a $size window', (tester) async {
      tester.view.padding = FakeViewPadding(top: top, bottom: bottom);
      tester.view.viewPadding = FakeViewPadding(top: top, bottom: bottom);
      await _play(tester, _Repository(Ok(_timed)), size: size);
      final play = tester.getRect(
        find.descendant(
          of: find.byType(NowPlayingScreen),
          matching: find.byType(PlayPauseButton),
        ),
      );
      expect(play.bottom, lessThanOrEqualTo(size.height - bottom));

      await _openTranscript(tester);
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.enterText(find.byType(TextField), 'line');
      await settle(tester);

      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Next match'), findsOneWidget);
    });
  }
}

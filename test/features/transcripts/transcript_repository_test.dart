import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/features/transcripts/data/file_transcript_repository.dart';
import 'package:pod_cast_app/features/transcripts/domain/transcript_repository.dart';
import 'package:podcast_core/podcast_core.dart';

Transcript _transcript(String text) => Transcript(
  format: TranscriptFormat.vtt,
  cues: [
    TranscriptCue(
      start: const Duration(seconds: 1),
      end: const Duration(seconds: 2),
      text: text,
      speaker: 'Ada',
    ),
  ],
);

class _Api implements TranscriptApi {
  Result<Transcript> result = Ok(_transcript('first'));
  int calls = 0;

  @override
  Future<Result<Transcript>> fetchPreferred(
    List<TranscriptRef> refs, {
    String? preferredLanguage,
  }) async {
    calls++;
    return result;
  }
}

TranscriptSource _source({
  String id = 'e',
  String url = 'https://feeds.test/1.vtt',
}) => TranscriptSource(
  episodeId: id,
  refs: [TranscriptRef(url: url, type: 'text/vtt')],
);

void main() {
  late Directory dir;
  late _Api api;
  late DateTime now;
  late FileTranscriptRepository repo;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('transcripts');
    api = _Api();
    now = DateTime.utc(2026);
    repo = FileTranscriptRepository(
      api,
      clock: () => now,
      directory: () async => dir,
    );
  });

  tearDown(() => dir.delete(recursive: true));

  Future<List<Result<Transcript>>> load([TranscriptSource? source]) =>
      repo.transcript(source ?? _source()).toList();

  test('a saved copy is read back without fetching again', () async {
    final first = await load();
    final second = await load();

    expect(first.single.valueOrNull, _transcript('first'));
    expect(second.single.valueOrNull, _transcript('first'));
    expect(api.calls, 1);
  });

  test('an old copy comes at once, then the new one', () async {
    await load();
    now = now.add(const Duration(days: 2));
    api.result = Ok(_transcript('second'));

    final results = await load();

    expect(
      [for (final r in results) r.valueOrNull?.cues.single.text],
      ['first', 'second'],
    );
  });

  test('a changed file address is fetched again', () async {
    await load();
    api.result = Ok(_transcript('second'));

    final results = await load(_source(url: 'https://feeds.test/2.vtt'));

    expect(results.last.valueOrNull, _transcript('second'));
    expect(api.calls, 2);
  });

  test('offline, the saved copy stays', () async {
    await load();
    now = now.add(const Duration(days: 2));
    api.result = const Err(ParseFailure('offline'));

    final results = await load();

    expect(results.single.valueOrNull, _transcript('first'));
  });

  test('a failure with nothing saved is reported', () async {
    api.result = const Err(ParseFailure('bad'));

    expect((await load()).single, isA<Err<Transcript>>());
  });

  test('a saved file is not read again to save it for offline', () async {
    await load();
    await dir.list().forEach((f) => (f as File).writeAsStringSync('{'));

    await repo.saveForOffline(_source());

    expect(api.calls, 1);
  });

  test('a fallback to a lesser file keeps the better copy', () async {
    const both = TranscriptSource(
      episodeId: 'e',
      refs: [
        TranscriptRef(url: 'https://feeds.test/1.vtt', type: 'text/vtt'),
        TranscriptRef(url: 'https://feeds.test/1.txt', type: 'text/plain'),
      ],
    );
    await load(both);
    now = now.add(const Duration(days: 2));
    api.result = const Ok(
      Transcript(format: TranscriptFormat.plainText, plainText: 'worse'),
    );

    final results = await load(both);

    expect(results.single.valueOrNull, _transcript('first'));
    api.result = const Err(ParseFailure('offline'));
    expect((await load(both)).single.valueOrNull, _transcript('first'));
  });

  test('a lesser format replaces one the feed no longer has', () async {
    await load();
    const plain = Transcript(
      format: TranscriptFormat.plainText,
      plainText: 'only text now',
    );
    api.result = const Ok(plain);

    final results = await load(
      const TranscriptSource(
        episodeId: 'e',
        refs: [
          TranscriptRef(url: 'https://feeds.test/1.txt', type: 'text/plain'),
        ],
      ),
    );

    expect(results.last.valueOrNull, plain);
  });

  test('a word-by-word copy saved earlier is grouped, offline too', () async {
    api.result = const Ok(
      Transcript(
        format: TranscriptFormat.json,
        cues: [TranscriptCue(start: Duration.zero, text: 'x')],
      ),
    );
    await load();
    // As saved by the parser that kept one cue per word.
    final file = await dir.list().single as File;
    final json = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    json['refs'] = jsonEncode([null, 'https://feeds.test/1.vtt']);
    json['cues'] = [
      for (final (i, word) in ['Coming', 'up,', 'more', 'of', 'news.'].indexed)
        {'startMs': i * 300, 'endMs': i * 300 + 200, 'text': word},
    ];
    file.writeAsStringSync(jsonEncode(json));
    api.result = const Err(ParseFailure('offline'));

    final results = await load();

    final cue = results.single.valueOrNull!.cues.single;
    expect(cue.text, 'Coming up, more of news.');
    expect(cue.end, const Duration(milliseconds: 1400));
    // Online again it is fetched anew, though not a day old.
    expect(api.calls, 2);
  });

  test('saving for offline fetches once', () async {
    await repo.saveForOffline(_source());
    await repo.saveForOffline(_source());
    api.result = const Err(ParseFailure('offline'));

    expect((await load()).single.valueOrNull, _transcript('first'));
    expect(api.calls, 1);
  });

  test('a damaged file is fetched again', () async {
    await load();
    await dir.list().forEach((f) => (f as File).writeAsStringSync('{'));

    expect((await load()).single.valueOrNull, _transcript('first'));
    expect(api.calls, 2);
  });

  test('the oldest copies go when the files outgrow the limit', () async {
    repo = FileTranscriptRepository(
      api,
      clock: () => now,
      directory: () async => dir,
      maxTotalBytes: 1,
    );
    await load(_source(id: 'a'));
    await load(_source(id: 'b'));

    expect(await dir.list().length, 1);
    await load(_source(id: 'b'));
    expect(api.calls, 2);
  });

  test('only readable https files make a source', () {
    Episode episode(String url, String type) => Episode(
      id: 'e',
      feedUrl: 'f',
      title: 't',
      audioUrl: 'https://cdn.test/1.mp3',
      transcripts: [TranscriptRef(url: url, type: type)],
    );

    expect(TranscriptSource.of(episode('file:///x.vtt', 'text/vtt')), isNull);
    expect(
      TranscriptSource.of(episode('https://a.test/x', 'image/png')),
      isNull,
    );
    expect(
      TranscriptSource.of(episode('https://a.test/x', 'text/vtt')),
      isNotNull,
    );
  });
}

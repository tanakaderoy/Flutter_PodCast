import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pod_cast_app/features/transcripts/domain/transcript_repository.dart';
import 'package:podcast_core/podcast_core.dart';

typedef _Saved = ({Transcript transcript, String refs, DateTime fetchedAt});

/// [TranscriptRepository] keeping one JSON file of parsed text per episode.
final class FileTranscriptRepository implements TranscriptRepository {
  FileTranscriptRepository(
    this._api, {
    required this._clock,
    Future<Directory> Function()? directory,
    this.maxTotalBytes = 100 * 1024 * 1024,
  }) : _directory = directory ?? _defaultDirectory;

  /// Publishers correct transcripts, so an older copy is fetched again.
  static const maxAge = Duration(days: 1);

  static final _log = Logger('TranscriptRepository');

  final TranscriptApi _api;
  final DateTime Function() _clock;
  final Future<Directory> Function() _directory;

  /// Saved transcripts beyond this are removed, oldest first.
  final int maxTotalBytes;

  /// Writes run one at a time: two of the same episode share a temp file.
  Future<void> _lastWrite = Future.value();

  // Application support, not the cache directory: the system may empty that
  // one, and downloaded episodes must stay readable offline.
  static Future<Directory> _defaultDirectory() async {
    final support = await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'transcripts'));
  }

  @override
  Stream<Result<Transcript>> transcript(TranscriptSource source) async* {
    final saved = await _read(source.episodeId);
    final now = _clock();
    if (saved != null) {
      yield Ok(saved.transcript);
      final age = now.difference(saved.fetchedAt);
      if (saved.refs == _refsKey(source) && !age.isNegative && age < maxAge) {
        return;
      }
    }
    final fetched = await _fetch(source);
    switch (fetched) {
      case Ok(:final value):
        // A file that failed for now must not cost the better copy.
        if (saved != null && _isWorse(value, saved.transcript, source)) return;
        await _write(source, value, now);
        if (value != saved?.transcript) yield fetched;
      case Err():
        if (saved == null) yield fetched;
    }
  }

  @override
  Future<void> saveForOffline(TranscriptSource source) async {
    // Only that it is there: decoding every saved file at each launch is slow.
    if (await (await _file(source.episodeId)).exists()) return;
    final fetched = await _fetch(source);
    if (fetched case Ok(:final value)) {
      await _write(source, value, _clock());
    }
  }

  Future<Result<Transcript>> _fetch(TranscriptSource source) =>
      _api.fetchPreferred(source.refs, preferredLanguage: source.language);

  /// Whether [fetched] came from a lower-ranked file than [saved], while the
  /// feed still offers one like [saved].
  static bool _isWorse(
    Transcript fetched,
    Transcript saved,
    TranscriptSource source,
  ) {
    final ranked = rankTranscriptRefs(
      source.refs,
      preferredLanguage: source.language,
    );
    int rank(Transcript t) => ranked.indexWhere(
      (r) =>
          classifyTranscriptFormat(r.type, url: r.url) == t.format &&
          (r.language?.trim() ?? '') == (t.language ?? ''),
    );
    final kept = rank(saved);
    return kept >= 0 && rank(fetched) > kept;
  }

  /// Raised when parsing changes, so saved copies are fetched again.
  static const _parserVersion = 2;

  static String _refsKey(TranscriptSource source) => jsonEncode([
    _parserVersion,
    source.language,
    for (final r in source.refs) r.url,
  ]);

  /// FNV-1a: a stable, filesystem-safe name. The file also records the episode
  /// id, so a collision reads as not saved.
  static String _fileName(String episodeId) {
    var hash = 0xcbf29ce484222325;
    for (final unit in episodeId.codeUnits) {
      hash ^= unit;
      hash *= 0x100000001b3; // Wraps at 64 bits.
    }
    String half(int v) => (v & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
    return '${half(hash >> 32)}${half(hash)}.json';
  }

  Future<File> _file(String episodeId) async =>
      File(p.join((await _directory()).path, _fileName(episodeId)));

  Future<_Saved?> _read(String episodeId) async {
    try {
      final file = await _file(episodeId);
      if (!await file.exists()) return null;
      final json =
          jsonDecode(await file.readAsString()) as Map<String, Object?>;
      if (json['episodeId'] != episodeId) return null;
      final format = TranscriptFormat.values.byName(json['format']! as String);
      final cues = [
        for (final c in json['cues']! as List<Object?>)
          TranscriptCue.fromJson(c! as Map<String, Object?>),
      ];
      final transcript = Transcript(
        format: format,
        // Copies saved before word-by-word files were grouped.
        cues: format == TranscriptFormat.json ? groupWordCues(cues) : cues,
        plainText: json['text'] as String?,
        language: json['language'] as String?,
      );
      if (transcript.isEmpty) return null;
      return (
        transcript: transcript,
        refs: json['refs']! as String,
        fetchedAt: DateTime.fromMillisecondsSinceEpoch(
          json['fetchedAt']! as int,
          isUtc: true,
        ),
      );
    } on Object catch (e) {
      _log.warning('Reading a saved transcript failed: ${e.runtimeType}');
      return null;
    }
  }

  Future<void> _write(
    TranscriptSource source,
    Transcript transcript,
    DateTime now,
  ) => _lastWrite = _lastWrite.then((_) async {
    try {
      final file = await _file(source.episodeId);
      await file.parent.create(recursive: true);
      // Rename over the old file, so a killed app can't leave half a file.
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(
        jsonEncode({
          'episodeId': source.episodeId,
          'refs': _refsKey(source),
          'fetchedAt': now.millisecondsSinceEpoch,
          'format': transcript.format.name,
          'language': transcript.language,
          'text': transcript.plainText,
          'cues': [for (final c in transcript.cues) c.toJson()],
        }),
        flush: true,
      );
      await temp.rename(file.path);
      await _trim(file.parent, keep: file.path);
    } on Object catch (e) {
      // The transcript is still shown; it is just not kept.
      _log.warning('Saving a transcript failed: ${e.runtimeType}');
    }
  });

  Future<void> _trim(Directory dir, {required String keep}) async {
    final files = <({File file, FileStat stat})>[
      await for (final entry in dir.list())
        if (entry is File) (file: entry, stat: await entry.stat()),
    ]..sort((a, b) => b.stat.modified.compareTo(a.stat.modified));
    var total = 0;
    for (final (:file, :stat) in files) {
      total += stat.size;
      if (total > maxTotalBytes && !p.equals(file.path, keep)) {
        await file.delete();
      }
    }
  }
}

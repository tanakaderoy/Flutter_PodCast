import 'dart:convert';

import '../feed/html_text.dart';
import '../models/transcript.dart';
import '../result.dart';
import 'html_depth.dart';
import 'word_grouping.dart';

/// Parser for Podcasting 2.0 transcript formats (JSON, WebVTT, SRT, HTML, and
/// plain text).
final class TranscriptParser {
  const TranscriptParser();

  /// Maximum number of timed cues retained from a single transcript.
  static const maxCues = 50000;

  /// Maximum character length retained for static (`html`, `plainText`) bodies.
  static const maxPlainTextLength = 2000000;

  /// Cue times beyond this are treated as garbage.
  static const _maxTime = Duration(days: 36500);

  static final _timestampPattern = RegExp(
    r'^(?:(\d+):)?(\d{1,2}):(\d{2})(?:[.,](\d+))?$',
  );
  // Classes exclude '.', and the name starts with a non-space, so there is only
  // one way to match any input (no catastrophic backtracking).
  // No match can run past the next '<', so scanning a whole cue stays linear.
  static final _voiceTagPattern = RegExp(
    r'<v(?:\.[^<>\s.]+)*[ \t]+([^<>\s][^<>]*)>',
    caseSensitive: false,
  );
  // A dialogue dash introducing the next voice, not part of the text before it.
  static final _trailingDashPattern = RegExp(
    r'(^|\n)[ \t]*[-\u2013\u2014][ \t]*$',
  );
  static final _inlineTimestampTagPattern = RegExp(
    r'<\d+:\d{2}(?::\d{2})?[.,]\d+>',
  );
  static final _sequenceNumberPattern = RegExp(r'^\d+$');
  static final _whitespacePattern = RegExp(r'\s+');

  /// Parses [raw] according to [format].
  Result<Transcript> parse(
    String raw, {
    required TranscriptFormat format,
    String? language,
  }) {
    return switch (format) {
      TranscriptFormat.json => parseJson(raw, language: language),
      TranscriptFormat.vtt => parseVtt(raw, language: language),
      TranscriptFormat.srt => parseSrt(raw, language: language),
      TranscriptFormat.html => parseHtml(raw, language: language),
      TranscriptFormat.plainText => parsePlainText(raw, language: language),
    };
  }

  /// Parses a Podcasting 2.0 JSON transcript (`version`, `segments`).
  Result<Transcript> parseJson(String raw, {String? language}) {
    final cleaned = _stripBom(raw);
    final Object? decoded;
    try {
      decoded = jsonDecode(cleaned);
    } on FormatException catch (e) {
      return Err(ParseFailure('Invalid transcript JSON: ${e.message}'));
    }
    if (decoded is! Map<String, Object?>) {
      return const Err(ParseFailure('Transcript JSON root must be an object'));
    }
    final segments = decoded['segments'];
    if (segments is! List<Object?>) {
      return const Err(ParseFailure('Transcript JSON missing segments array'));
    }
    final cues = <TranscriptCue>[];
    for (final entry in segments) {
      if (entry is! Map<String, Object?>) continue;
      final rawBody = entry['body'];
      if (rawBody is! String) continue;
      if (rawBody.trim().isEmpty) continue;
      final start = _secondsToDuration(entry['startTime']);
      if (start == null) continue;
      final rawEnd = _secondsToDuration(entry['endTime']);
      final end = (rawEnd != null && rawEnd >= start) ? rawEnd : null;
      final rawSpeaker = entry['speaker'];
      final speaker = rawSpeaker is String ? _cleanOptional(rawSpeaker) : null;
      // Untrimmed: a leading space can mark where a word starts.
      cues.add(
        TranscriptCue(start: start, end: end, text: rawBody, speaker: speaker),
      );
    }
    if (cues.isEmpty) {
      return const Err(ParseFailure('No valid JSON cues found'));
    }
    return Ok(
      Transcript(
        format: TranscriptFormat.json,
        // Grouped first, so the cap counts lines rather than single words.
        cues: List.unmodifiable(
          groupWordCues(_stableSortCues(cues)).take(maxCues),
        ),
        language: _cleanOptional(language),
      ),
    );
  }

  /// Parses a WebVTT transcript.
  Result<Transcript> parseVtt(String raw, {String? language}) {
    final lines = _normalizeNewlines(_stripBom(raw)).split('\n');
    final header = lines.indexWhere((line) => line.trim().isNotEmpty);
    if (header == -1 || !_isValidVttHeader(lines[header])) {
      return const Err(ParseFailure('Missing WEBVTT header'));
    }
    final cues = <TranscriptCue>[];
    for (final cue in _scanCues(lines.skip(header + 1), vtt: true)) {
      if (cues.length >= maxCues) break;
      for (final voice in _splitVoices(cue.lines.join('\n'))) {
        if (cues.length >= maxCues) break;
        final text = _cleanCueText(voice.text);
        if (text.isEmpty) continue;
        cues.add(
          TranscriptCue(
            start: cue.timing.start,
            end: cue.timing.end,
            text: text,
            speaker: voice.speaker,
          ),
        );
      }
    }
    if (cues.isEmpty) {
      return const Err(ParseFailure('No valid VTT cues found'));
    }
    return Ok(
      Transcript(
        format: TranscriptFormat.vtt,
        cues: _stableSortCues(cues),
        language: _cleanOptional(language),
      ),
    );
  }

  /// Parses an SRT (SubRip) transcript.
  Result<Transcript> parseSrt(String raw, {String? language}) {
    final lines = _normalizeNewlines(_stripBom(raw)).split('\n');
    final cues = <TranscriptCue>[];
    for (final cue in _scanCues(lines, vtt: false)) {
      if (cues.length >= maxCues) break;
      final text = _cleanCueText(cue.lines.join('\n'));
      if (text.isEmpty) continue;
      cues.add(
        TranscriptCue(start: cue.timing.start, end: cue.timing.end, text: text),
      );
    }
    if (cues.isEmpty) {
      return const Err(ParseFailure('No valid SRT cues found'));
    }
    return Ok(
      Transcript(
        format: TranscriptFormat.srt,
        cues: _stableSortCues(cues),
        language: _cleanOptional(language),
      ),
    );
  }

  /// Parses an HTML transcript into plain text using
  /// [transcriptHtmlToPlainText].
  Result<Transcript> parseHtml(String raw, {String? language}) {
    final source = _stripBom(raw);
    if (exceedsHtmlDepth(source)) {
      return const Err(ParseFailure('Transcript HTML is nested too deeply'));
    }
    final cleaned = transcriptHtmlToPlainText(source);
    if (cleaned.isEmpty) {
      return const Err(ParseFailure('Transcript HTML is empty'));
    }
    final capped = cleaned.length > maxPlainTextLength
        ? cleaned.substring(0, maxPlainTextLength)
        : cleaned;
    return Ok(
      Transcript(
        format: TranscriptFormat.html,
        plainText: capped,
        language: _cleanOptional(language),
      ),
    );
  }

  /// Parses a plain-text transcript.
  Result<Transcript> parsePlainText(String raw, {String? language}) {
    final cleaned = _normalizeNewlines(_stripBom(raw)).trim();
    if (cleaned.isEmpty) {
      return const Err(ParseFailure('Transcript text is empty'));
    }
    final capped = cleaned.length > maxPlainTextLength
        ? cleaned.substring(0, maxPlainTextLength)
        : cleaned;
    return Ok(
      Transcript(
        format: TranscriptFormat.plainText,
        plainText: capped,
        language: _cleanOptional(language),
      ),
    );
  }

  static Duration? _secondsToDuration(Object? raw) {
    final seconds = raw is String ? double.tryParse(raw.trim()) : raw;
    // Bounded before multiplying: huge values would overflow Duration.
    if (seconds is! num ||
        !seconds.isFinite ||
        seconds < 0 ||
        seconds > _maxTime.inSeconds) {
      return null;
    }
    return Duration(milliseconds: (seconds * 1000).round());
  }

  static bool _isValidVttHeader(String firstLine) {
    if (!firstLine.startsWith('WEBVTT')) return false;
    if (firstLine.length == 6) return true;
    final next = firstLine[6];
    return next == ' ' || next == '\t';
  }

  static bool _isMetadataVttBlock(String firstLine) {
    final trimmed = firstLine.trimLeft();
    return _startsWithBlockKeyword(trimmed, 'NOTE') ||
        _startsWithBlockKeyword(trimmed, 'STYLE') ||
        _startsWithBlockKeyword(trimmed, 'REGION');
  }

  static bool _startsWithBlockKeyword(String line, String keyword) {
    if (!line.startsWith(keyword)) return false;
    if (line.length == keyword.length) return true;
    final next = line[keyword.length];
    return next == ' ' || next == '\t';
  }

  /// Splits [lines] into cues. Every valid timing line starts a cue, so cues
  /// with no blank line between them do not merge.
  static Iterable<
    ({({Duration start, Duration? end}) timing, List<String> lines})
  >
  _scanCues(Iterable<String> lines, {required bool vtt}) sync* {
    ({({Duration start, Duration? end}) timing, List<String> lines})? cue;
    var skippingBlock = false;
    for (final line in lines) {
      if (line.trim().isEmpty) {
        skippingBlock = false;
        // SRT files in the wild put blank lines between timing and text.
        if (cue != null && (vtt || cue.lines.isNotEmpty)) {
          yield cue;
          cue = null;
        }
        continue;
      }
      if (skippingBlock) continue;
      final timing = _parseTimingLine(line);
      if (timing != null) {
        if (cue != null) {
          // With no blank line, the next cue's number is in this cue's text.
          if (cue.lines.isNotEmpty &&
              _sequenceNumberPattern.hasMatch(cue.lines.last.trim())) {
            cue.lines.removeLast();
          }
          yield cue;
        }
        cue = (timing: timing, lines: <String>[]);
      } else if (cue != null) {
        cue.lines.add(line);
      } else if (vtt && _isMetadataVttBlock(line)) {
        skippingBlock = true;
      }
    }
    if (cue != null) yield cue;
  }

  static ({Duration start, Duration? end})? _parseTimingLine(String line) {
    final arrow = line.indexOf('-->');
    if (arrow == -1) return null;
    final startToken = line.substring(0, arrow).trim();
    final rightSide = line.substring(arrow + 3).trim();
    if (startToken.isEmpty || rightSide.isEmpty) return null;
    final endToken = rightSide.split(_whitespacePattern).first;
    final start = _parseTimestamp(startToken);
    final end = _parseTimestamp(endToken);
    if (start == null || end == null) return null;
    return (start: start, end: end >= start ? end : null);
  }

  static Duration? _parseTimestamp(String token) {
    final match = _timestampPattern.firstMatch(token);
    if (match == null) return null;
    final hoursGroup = match.group(1);
    final hours = hoursGroup == null ? 0 : int.tryParse(hoursGroup);
    final minutes = int.tryParse(match.group(2)!);
    final seconds = int.tryParse(match.group(3)!);
    if (hours == null || minutes == null || seconds == null) return null;
    if (hours > _maxTime.inHours) return null;
    if (minutes >= 60 || seconds >= 60) return null;
    final fraction = match.group(4);
    var millis = 0;
    if (fraction != null && fraction.isNotEmpty) {
      final truncated = fraction.length > 3
          ? fraction.substring(0, 3)
          : fraction;
      final padded = truncated.padRight(3, '0');
      millis = int.tryParse(padded) ?? 0;
    }
    return Duration(
      hours: hours,
      minutes: minutes,
      seconds: seconds,
      milliseconds: millis,
    );
  }

  /// Splits a VTT cue body at each voice tag, one part per speaker.
  static Iterable<({String text, String? speaker})> _splitVoices(
    String body,
  ) sync* {
    var from = 0;
    String? speaker;
    for (final voice in _voiceTagPattern.allMatches(body)) {
      final before = body.substring(from, voice.start);
      yield (
        text: before.replaceFirst(_trailingDashPattern, ''),
        speaker: speaker,
      );
      speaker = _cleanOptional(htmlToPlainText(voice.group(1)));
      from = voice.end;
    }
    yield (text: body.substring(from), speaker: speaker);
  }

  static String _cleanCueText(String body) {
    final cleanedLines = <String>[];
    for (final rawLine in body.split('\n')) {
      final withoutTimestampTags = rawLine.replaceAll(
        _inlineTimestampTagPattern,
        '',
      );
      if (exceedsHtmlDepth(withoutTimestampTags)) continue;
      final plainLine = htmlToPlainText(withoutTimestampTags);
      if (plainLine.isNotEmpty) cleanedLines.add(plainLine);
    }
    return cleanedLines.join('\n').trim();
  }

  static List<TranscriptCue> _stableSortCues(List<TranscriptCue> cues) {
    var sorted = true;
    for (var i = 1; i < cues.length; i++) {
      if (cues[i].start < cues[i - 1].start) {
        sorted = false;
        break;
      }
    }
    if (sorted) return List.unmodifiable(cues);
    final indexed = [
      for (var i = 0; i < cues.length; i++) (index: i, cue: cues[i]),
    ];
    indexed.sort((a, b) {
      final byStart = a.cue.start.compareTo(b.cue.start);
      return byStart != 0 ? byStart : a.index.compareTo(b.index);
    });
    return List.unmodifiable([for (final entry in indexed) entry.cue]);
  }

  static String _stripBom(String raw) =>
      raw.startsWith('\uFEFF') ? raw.substring(1) : raw;

  static String _normalizeNewlines(String raw) =>
      raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  static String? _cleanOptional(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}

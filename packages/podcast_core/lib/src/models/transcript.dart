import 'dart:math';

import 'package:meta/meta.dart';

import 'transcript_ref.dart';

/// Supported Podcasting 2.0 transcript formats, ordered by preference priority.
enum TranscriptFormat { json, vtt, srt, html, plainText }

/// Classifies a transcript format from its MIME [mimeType], falling back to the
/// [url] path extension when [mimeType] is empty or unknown (but not for
/// `application/xml`). A `.vtt` or `.srt` extension also beats `text/plain`,
/// which servers often send for those.
TranscriptFormat? classifyTranscriptFormat(String mimeType, {String? url}) {
  final normalizedMime = mimeType.split(';').first.trim().toLowerCase();
  final byMime = switch (normalizedMime) {
    'application/json' || 'text/json' => TranscriptFormat.json,
    'text/vtt' || 'application/vtt' => TranscriptFormat.vtt,
    'application/srt' ||
    'application/x-srt' ||
    'application/x-subrip' ||
    'text/srt' ||
    'text/x-subrip' => TranscriptFormat.srt,
    'text/html' => TranscriptFormat.html,
    'text/plain' => TranscriptFormat.plainText,
    _ => null,
  };
  if (byMime == TranscriptFormat.plainText) {
    final byExtension = _formatFromExtension(url);
    return byExtension == TranscriptFormat.vtt ||
            byExtension == TranscriptFormat.srt
        ? byExtension
        : byMime;
  }
  if (byMime != null) return byMime;
  if (normalizedMime == 'application/xml') return null;
  return _formatFromExtension(url);
}

TranscriptFormat? _formatFromExtension(String? url) {
  if (url == null) return null;
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return null;
  final path = uri.path.toLowerCase();
  if (path.endsWith('.json')) return TranscriptFormat.json;
  if (path.endsWith('.vtt')) return TranscriptFormat.vtt;
  if (path.endsWith('.srt')) return TranscriptFormat.srt;
  if (path.endsWith('.html') || path.endsWith('.htm')) {
    return TranscriptFormat.html;
  }
  if (path.endsWith('.txt')) return TranscriptFormat.plainText;
  return null;
}

/// Returns supported [refs] ranked by preference order.
///
/// Unsupported formats are excluded. When [preferredLanguage] is non-empty,
/// exact matches rank ahead of primary-subtag matches (e.g. `en-US` matching
/// `en`), which rank ahead of unspecified ones, then other languages. Ties
/// break by format priority (`json > vtt > srt > html > plainText`), then original order.
List<TranscriptRef> rankTranscriptRefs(
  List<TranscriptRef> refs, {
  String? preferredLanguage,
}) {
  final preferred = _normalizeLanguage(preferredLanguage);
  final preferredPrimary = preferred == null ? null : _primarySubtag(preferred);

  final candidates =
      <({TranscriptRef ref, int langRank, int formatRank, int index})>[];
  for (var i = 0; i < refs.length; i++) {
    final ref = refs[i];
    final format = classifyTranscriptFormat(ref.type, url: ref.url);
    if (format == null) continue;
    final langRank = _languageRank(
      ref.language,
      preferred: preferred,
      preferredPrimary: preferredPrimary,
    );
    candidates.add((
      ref: ref,
      langRank: langRank,
      formatRank: format.index,
      index: i,
    ));
  }
  candidates.sort((a, b) {
    final byLang = a.langRank.compareTo(b.langRank);
    if (byLang != 0) return byLang;
    final byFormat = a.formatRank.compareTo(b.formatRank);
    if (byFormat != 0) return byFormat;
    return a.index.compareTo(b.index);
  });
  return [for (final candidate in candidates) candidate.ref];
}

/// Selects the single highest-ranked supported transcript from [refs], or
/// `null` if none are supported.
TranscriptRef? selectPreferredTranscript(
  List<TranscriptRef> refs, {
  String? preferredLanguage,
}) {
  final ranked = rankTranscriptRefs(refs, preferredLanguage: preferredLanguage);
  return ranked.isEmpty ? null : ranked.first;
}

/// A single timed cue in a [Transcript].
@immutable
final class TranscriptCue {
  const TranscriptCue({
    required this.start,
    this.end,
    required this.text,
    this.speaker,
  });

  /// Decodes the map written by [toJson].
  factory TranscriptCue.fromJson(Map<String, Object?> json) {
    final rawStart = json['startMs'];
    final rawEnd = json['endMs'];
    return TranscriptCue(
      start: Duration(
        milliseconds: rawStart is num && rawStart.isFinite
            ? rawStart.round()
            : 0,
      ),
      end: rawEnd is num && rawEnd.isFinite
          ? Duration(milliseconds: rawEnd.round())
          : null,
      text: json['text'] as String? ?? '',
      speaker: json['speaker'] as String?,
    );
  }

  final Duration start;
  final Duration? end;
  final String text;
  final String? speaker;

  TranscriptCue copyWith({
    Duration? start,
    Duration? end,
    String? text,
    String? speaker,
  }) {
    return TranscriptCue(
      start: start ?? this.start,
      end: end ?? this.end,
      text: text ?? this.text,
      speaker: speaker ?? this.speaker,
    );
  }

  Map<String, Object?> toJson() => {
    'startMs': start.inMilliseconds,
    if (end != null) 'endMs': end!.inMilliseconds,
    'text': text,
    if (speaker != null) 'speaker': speaker,
  };

  @override
  bool operator ==(Object other) =>
      other is TranscriptCue &&
      other.start == start &&
      other.end == end &&
      other.text == text &&
      other.speaker == speaker;

  @override
  int get hashCode => Object.hash(start, end, text, speaker);

  @override
  String toString() => speaker == null
      ? 'TranscriptCue($start, $text)'
      : 'TranscriptCue($start, $speaker: $text)';
}

/// A parsed episode transcript, either timed ([cues]) or static ([plainText]).
@immutable
final class Transcript {
  const Transcript({
    required this.format,
    this.cues = const [],
    this.plainText,
    this.language,
  });

  final TranscriptFormat format;

  /// Timed cues sorted in non-decreasing [TranscriptCue.start] order.
  final List<TranscriptCue> cues;

  /// Plain-text body for static (`html`, `plainText`) transcripts.
  final String? plainText;
  final String? language;

  bool get isTimed => cues.isNotEmpty;

  bool get isEmpty => cues.isEmpty && (plainText == null || plainText!.isEmpty);

  /// Returns the index of the latest-started cue covering [position], or `-1`
  /// when none does. Of several covering cues with that same start, the first
  /// wins. A cue without an end lasts until the next later start.
  ///
  /// Cues may overlap. Takes logarithmic time after the first call.
  int activeCueIndexAt(Duration position) {
    final started = _countStartingBefore(position, inclusive: true);
    if (started == 0) return -1;
    final ends = _endTrees[this] ??= _buildEndTree();
    final leaves = ends.length ~/ 2;
    final at = position.inMicroseconds;

    // Find the rightmost started cue ending after `at`: climb until a subtree
    // to the left holds one, then descend to it.
    var node = leaves + started - 1;
    while (ends[node] <= at) {
      while (node.isEven) {
        node >>= 1;
      }
      if (node == 1) return -1;
      node--;
    }
    while (node < leaves) {
      node = 2 * node + 1;
      if (ends[node] <= at) node--;
    }

    final found = node - leaves;
    final first = _countStartingBefore(cues[found].start, inclusive: false);
    return ends[leaves + first] > at ? first : found;
  }

  int _countStartingBefore(Duration position, {required bool inclusive}) {
    var low = 0;
    var high = cues.length;
    while (low < high) {
      final mid = low + ((high - low) >> 1);
      final order = cues[mid].start.compareTo(position);
      if (order < 0 || (inclusive && order == 0)) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  /// A max segment tree over cue end times, in microseconds.
  List<int> _buildEndTree() {
    var leaves = 1;
    while (leaves < cues.length) {
      leaves *= 2;
    }
    final tree = List<int>.filled(2 * leaves, 0);
    var nextStart = _openEnd;
    for (var i = cues.length - 1; i >= 0; i--) {
      if (i + 1 < cues.length && cues[i + 1].start > cues[i].start) {
        nextStart = cues[i + 1].start.inMicroseconds;
      }
      tree[leaves + i] = cues[i].end?.inMicroseconds ?? nextStart;
    }
    for (var i = leaves - 1; i > 0; i--) {
      tree[i] = max(tree[2 * i], tree[2 * i + 1]);
    }
    return tree;
  }

  static const _openEnd = 0x1FFFFFFFFFFFFF;

  // Cached outside the instance so the constructor can stay const.
  static final _endTrees = Expando<List<int>>();

  /// Returns the active cue at [position], or `null` if none covers it.
  TranscriptCue? activeCueAt(Duration position) {
    final index = activeCueIndexAt(position);
    return index == -1 ? null : cues[index];
  }

  /// Returns indices of cues whose [TranscriptCue.text] or
  /// [TranscriptCue.speaker] contains [query] (case-insensitive).
  List<int> searchCueIndices(String query) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty || cues.isEmpty) return const [];
    final matches = <int>[];
    for (var i = 0; i < cues.length; i++) {
      final cue = cues[i];
      if (cue.text.toLowerCase().contains(needle) ||
          (cue.speaker?.toLowerCase().contains(needle) ?? false)) {
        matches.add(i);
      }
    }
    return matches;
  }

  /// Returns non-overlapping case-insensitive match spans for [query] in
  /// [plainText].
  List<({int start, int end})> searchPlainText(String query) {
    final text = plainText;
    final needle = query.trim().toLowerCase();
    if (text == null || text.isEmpty || needle.isEmpty) return const [];
    final haystack = text.toLowerCase();
    if (haystack.length != text.length) {
      final pattern = RegExp(RegExp.escape(needle), caseSensitive: false);
      return [
        for (final match in pattern.allMatches(text))
          (start: match.start, end: match.end),
      ];
    }
    final matches = <({int start, int end})>[];
    var offset = 0;
    while (offset <= haystack.length - needle.length) {
      final found = haystack.indexOf(needle, offset);
      if (found == -1) break;
      final end = found + needle.length;
      matches.add((start: found, end: end));
      offset = end;
    }
    return matches;
  }

  @override
  bool operator ==(Object other) =>
      other is Transcript &&
      other.format == format &&
      _listEquals(other.cues, cues) &&
      other.plainText == plainText &&
      other.language == language;

  @override
  int get hashCode =>
      Object.hash(format, Object.hashAll(cues), plainText, language);

  @override
  String toString() =>
      'Transcript(${format.name}, cues: ${cues.length}, '
      'plainTextLength: ${plainText?.length ?? 0})';
}

String? _normalizeLanguage(String? language) {
  final normalized = language?.trim().toLowerCase().replaceAll('_', '-');
  return (normalized == null || normalized.isEmpty) ? null : normalized;
}

String _primarySubtag(String normalizedLanguage) {
  final dash = normalizedLanguage.indexOf('-');
  return dash == -1
      ? normalizedLanguage
      : normalizedLanguage.substring(0, dash);
}

int _languageRank(
  String? refLanguage, {
  required String? preferred,
  required String? preferredPrimary,
}) {
  if (preferred == null || preferredPrimary == null) return 0;
  final normalized = _normalizeLanguage(refLanguage);
  if (normalized == null) return 2;
  if (normalized == preferred) return 0;
  if (_primarySubtag(normalized) == preferredPrimary) return 1;
  return 3;
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

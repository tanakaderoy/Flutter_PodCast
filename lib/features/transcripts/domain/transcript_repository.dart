import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:podcast_core/podcast_core.dart';

/// Which transcript to load: an episode and the files its feed offers.
@immutable
final class TranscriptSource {
  const TranscriptSource({
    required this.episodeId,
    required this.refs,
    this.language,
  });

  /// The source for [episode], or `null` if none of its files can be read.
  static TranscriptSource? of(Episode episode, {String? language}) {
    final refs = [
      for (final ref in rankTranscriptRefs(episode.transcripts))
        if (SafeUrl.parseHttps(ref.url) != null) ref,
    ];
    return refs.isEmpty
        ? null
        : TranscriptSource(
            episodeId: episode.id,
            refs: refs,
            language: language,
          );
  }

  final String episodeId;
  final List<TranscriptRef> refs;

  /// The reader's language, to pick among translations.
  final String? language;

  @override
  bool operator ==(Object other) =>
      other is TranscriptSource &&
      other.episodeId == episodeId &&
      other.language == language &&
      listEquals(other.refs, refs);

  @override
  int get hashCode => Object.hash(episodeId, language, Object.hashAll(refs));
}

/// An episode's transcript, kept on the device once fetched.
abstract interface class TranscriptRepository {
  /// A saved copy comes at once; an old or outdated one is then fetched again,
  /// and replaced if that succeeds.
  Stream<Result<Transcript>> transcript(TranscriptSource source);

  /// Fetches and saves the transcript unless a copy is already saved.
  Future<void> saveForOffline(TranscriptSource source);
}

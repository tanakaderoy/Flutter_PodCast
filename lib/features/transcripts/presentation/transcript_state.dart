import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/transcripts/data/transcript_providers.dart';
import 'package:pod_cast_app/features/transcripts/domain/transcript_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// The transcript files of the loaded episode, or `null` if it has none.
final nowPlayingTranscriptSourceProvider =
    Provider.autoDispose<TranscriptSource?>((ref) {
      final episode = ref.watch(
        nowPlayingProvider.select((n) => n.value?.episode),
      );
      return episode == null
          ? null
          : TranscriptSource.of(episode, language: transcriptLanguage());
    });

/// The cue at the playback position, or -1. Rebuilds its listeners when the
/// cue changes, not on every tick.
final activeCueIndexProvider = Provider.autoDispose.family<int, Transcript>((
  ref,
  transcript,
) {
  final position =
      ref.watch(positionProvider).value ??
      ref.watch(playerSnapshotProvider.select((s) => s.value?.position)) ??
      Duration.zero;
  return transcript.activeCueIndexAt(position);
});

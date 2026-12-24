import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// Persists playback progress (`episode_state`).
abstract interface class ProgressStore {
  Future<EpisodeState?> load(String episodeId);
  Future<void> save(EpisodeState state);

  /// The most recently played episode (for restore on launch).
  Future<(Episode, Podcast?, EpisodeState)?> lastPlayed();
}

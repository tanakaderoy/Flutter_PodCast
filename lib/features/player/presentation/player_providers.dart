import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/features/player/data/sqflite_progress_store.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/domain/playback_engine.dart';
import 'package:pod_cast_app/features/player/domain/progress_policy.dart';
import 'package:pod_cast_app/features/player/domain/progress_store.dart';
import 'package:pod_cast_app/features/player/domain/sleep_timer.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';

/// The audio handler, created once by `AudioService.init` in bootstrap.
final playbackEngineProvider = Provider<PlaybackEngine>(
  (ref) => throw UnimplementedError('playbackEngineProvider not overridden'),
);

final progressStoreProvider = Provider<ProgressStore>(
  (ref) => SqfliteProgressStore(
    ref.watch(databaseProvider),
    ref.watch(tableChangeBusProvider),
  ),
);

final playerSnapshotProvider = StreamProvider<PlayerSnapshot>(
  (ref) => ref.watch(playbackEngineProvider).snapshots,
);

final nowPlayingProvider = StreamProvider<NowPlaying?>(
  (ref) => ref.watch(playbackEngineProvider).nowPlaying,
);

final positionProvider = StreamProvider<Duration>(
  (ref) => ref.watch(playbackEngineProvider).position,
);

/// The running sleep timer; null when it is off.
final sleepTimerProvider = StreamProvider<SleepTimer?>(
  (ref) => ref.watch(playbackEngineProvider).sleepTimer,
);

/// Playback of the current episode stopped because of an error.
final playbackFailedProvider = Provider<bool>(
  (ref) => ref.watch(playerSnapshotProvider).value?.failed ?? false,
);

/// Play status of one episode as shown by rows and buttons.
final episodePlayStatusProvider = Provider.family<EpisodePlayStatus, String>((
  ref,
  episodeId,
) {
  final now = ref.watch(nowPlayingProvider).value;
  if (now?.episode.id != episodeId) return EpisodePlayStatus.idle;
  final snapshot = ref.watch(playerSnapshotProvider).value;
  if (!(snapshot?.playing ?? false)) return EpisodePlayStatus.paused;
  return snapshot?.processing == PlayerProcessing.loading
      ? EpisodePlayStatus.loading
      : EpisodePlayStatus.playing;
});

/// The episode to play could not be found.
class PlaybackUnavailable implements Exception {
  const PlaybackUnavailable(this.episodeId);

  final String episodeId;

  @override
  String toString() => 'PlaybackUnavailable($episodeId)';
}

final playerControllerProvider = NotifierProvider<PlayerController, void>(
  PlayerController.new,
);

/// Commands for playback. Restores the last episode (paused) on first use.
class PlayerController extends Notifier<void> {
  static final _log = Logger('PlayerController');

  /// Completes once the restore attempt has finished (tests).
  late Future<void> restored;

  PlaybackEngine get _engine => ref.read(playbackEngineProvider);

  @override
  void build() {
    restored = _restoreLast();
  }

  Future<void> _restoreLast() async {
    try {
      if (_engine.currentNowPlaying != null) return;
      final last = await ref.read(progressStoreProvider).lastPlayed();
      if (last == null) return;
      final (episode, podcast, state) = last;
      _engine.restoreEpisode(
        episode,
        podcast: podcast,
        position:
            ProgressPolicy.resumeAt(
              saved: state.position,
              played: state.played,
            ) ??
            Duration.zero,
        duration: state.duration,
      );
    } on Object catch (e) {
      _log.warning('Restoring last episode failed', e);
    }
  }

  /// Loads and plays [episodeId], resuming from its saved position.
  Future<void> playEpisode(String episodeId) async {
    final repo = ref.read(podcastRepositoryProvider);
    final episode = await repo.episode(episodeId);
    if (episode == null) throw PlaybackUnavailable(episodeId);
    final podcast = await repo.podcast(episode.feedUrl);
    final state = await ref.read(progressStoreProvider).load(episodeId);
    await _engine.playEpisode(
      episode,
      podcast: podcast,
      startAt: ProgressPolicy.resumeAt(
        saved: state?.position,
        played: state?.played ?? false,
      ),
    );
  }

  /// Play/pause [episodeId] if it is loaded, otherwise start it.
  Future<void> toggleEpisode(String episodeId) {
    if (_engine.currentNowPlaying?.episode.id == episodeId) return toggle();
    return playEpisode(episodeId);
  }

  /// Jumps to [position] in [episodeId] and plays: seeks if it is the loaded
  /// episode, otherwise starts it there.
  Future<void> playEpisodeAt(String episodeId, Duration position) async {
    if (_engine.currentNowPlaying?.episode.id == episodeId) {
      await _engine.seek(position);
      if (!_engine.currentSnapshot.playing) await _engine.play();
      return;
    }
    final repo = ref.read(podcastRepositoryProvider);
    final episode = await repo.episode(episodeId);
    if (episode == null) throw PlaybackUnavailable(episodeId);
    final podcast = await repo.podcast(episode.feedUrl);
    await _engine.playEpisode(episode, podcast: podcast, startAt: position);
  }

  /// Like [toggleEpisode] but never throws: failures are logged and reported
  /// as `false` so the UI can show feedback.
  Future<bool> tryToggleEpisode(String episodeId) async {
    try {
      await toggleEpisode(episodeId);
      return true;
    } on Object catch (e, st) {
      _log.warning('Could not play episode $episodeId', e, st);
      return false;
    }
  }

  /// Like [playEpisodeAt] but never throws; `false` on failure.
  Future<bool> tryPlayEpisodeAt(String episodeId, Duration position) async {
    try {
      await playEpisodeAt(episodeId, position);
      return true;
    } on Object catch (e, st) {
      _log.warning('Could not play episode $episodeId at $position', e, st);
      return false;
    }
  }

  Future<void> toggle() =>
      _engine.currentSnapshot.playing ? _engine.pause() : _engine.play();

  /// Loads the current episode again after an error, where it stopped.
  Future<void> retry() => _engine.play();

  Future<void> seekBy(Duration delta) => _engine.seekBy(delta);

  Future<void> seekTo(Duration position) => _engine.seek(position);

  Future<void> saveProgressNow() => _engine.saveProgress();
}

/// Moves playback of [episodeId] off its downloaded file (about to be
/// deleted) onto the stream, keeping position and play state. Stops playback
/// when the stream cannot be loaded. Does nothing for other episodes.
Future<void> leaveDownloadedFile(
  PlaybackEngine engine,
  String episodeId,
) async {
  final now = engine.currentNowPlaying;
  if (now == null || now.episode.id != episodeId) return;
  final snapshot = engine.currentSnapshot;
  try {
    await engine.playEpisode(
      now.episode,
      podcast: now.podcast,
      startAt: snapshot.position,
      autoplay: snapshot.playing,
    );
  } on Object catch (e) {
    Logger('PlayerController').warning('Could not stream $episodeId', e);
    await engine.stop();
  }
}

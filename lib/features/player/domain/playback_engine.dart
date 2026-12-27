import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/domain/sleep_timer.dart';
import 'package:podcast_core/podcast_core.dart';

/// What the UI and controllers depend on; implemented by the audio handler
/// (and by fakes in tests).
abstract interface class PlaybackEngine {
  /// Combined state; emits the current value on listen.
  Stream<PlayerSnapshot> get snapshots;

  /// Playback position for scrubbers (frequent).
  Stream<Duration> get position;

  /// The loaded episode; emits the current value on listen.
  Stream<NowPlaying?> get nowPlaying;

  NowPlaying? get currentNowPlaying;
  PlayerSnapshot get currentSnapshot;

  Future<void> playEpisode(
    Episode episode, {
    Podcast? podcast,
    Duration? startAt,
    bool autoplay = true,
  });

  /// Shows [episode] paused at [position] without loading its audio, which
  /// needs no network; [play] loads it. Does nothing if there already is an
  /// episode.
  void restoreEpisode(
    Episode episode, {
    Podcast? podcast,
    Duration position,
    Duration? duration,
  });

  /// Moves [episodeId], if it is the current episode and not playing, to
  /// [position]: it was played further on another device.
  Future<void> adoptPosition(String episodeId, Duration position);
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> seekBy(Duration delta);

  /// Persists the current position now (app going to background).
  Future<void> saveProgress();

  /// Republishes the system media controls, whose labels include the skip
  /// intervals.
  void refreshControls();

  /// Sets the speed of the loaded episode; the pitch stays the same.
  Future<void> setSpeed(double speed);

  /// Whether [setSkipSilence] and [setVolumeBoost] do anything (Android).
  bool get supportsAudioEffects;
  Future<void> setSkipSilence(bool enabled);
  Future<void> setVolumeBoost(bool enabled);

  /// The running sleep timer, updated every second; null when it is off.
  /// Emits the current value on listen.
  Stream<SleepTimer?> get sleepTimer;

  /// Fades out and pauses after [duration]. Replaces a running timer.
  void setSleepTimer(Duration duration);

  /// Pauses when the current episode ends instead of playing the next one.
  void sleepAtEndOfEpisode();

  /// Adds [by] to a running timed timer.
  void extendSleepTimer(Duration by);
  void cancelSleepTimer();
}

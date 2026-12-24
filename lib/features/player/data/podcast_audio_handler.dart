import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';
import 'package:logging/logging.dart';
import 'package:pod_cast_app/core/utils/streams.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/domain/playback_engine.dart';
import 'package:pod_cast_app/features/player/domain/progress_policy.dart';
import 'package:pod_cast_app/features/player/domain/progress_store.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// Returns a local file for a downloaded episode (#8); foundation: none.
typedef LocalFileResolver = Future<String?> Function(String episodeId);

/// Next episode to auto-play on completion (#7); foundation: none.
typedef NextInQueue = Future<Episode?> Function();

/// One just_audio player exposed to the OS through audio_service
/// (notification, lock screen, headset buttons) and to the app as a
/// [PlaybackEngine].
class PodcastAudioHandler extends BaseAudioHandler
    with SeekHandler
    implements PlaybackEngine {
  PodcastAudioHandler({
    required ProgressStore progressStore,
    required this._skipForward,
    required this._skipBack,
    this._skipForwardLabel,
    this._skipBackLabel,
    this._localFiles,
    this._nextInQueue,
    DateTime Function()? clock,
    AudioPlayer? player,
  }) : _store = progressStore,
       _clock = clock ?? DateTime.now,
       _player = player ?? AudioPlayer() {
    _subs.add(_player.playbackEventStream.listen(_onEvent, onError: _onError));
    _subs.add(_player.playingStream.listen((_) => _onEvent(null)));
    _subs.add(_player.speedStream.listen((_) => _onEvent(null)));
    _subs.add(_player.durationStream.listen(_onDuration));
    _subs.add(
      _player.processingStateStream.listen((s) {
        if (s == ProcessingState.completed) unawaited(_onCompleted());
      }),
    );
    _subs.add(
      _player.positionStream.listen((_) {
        if (_player.playing) unawaited(_maybeSave());
      }),
    );
  }

  static final _log = Logger('PodcastAudioHandler');

  final ProgressStore _store;
  final Duration Function() _skipForward;
  final Duration Function() _skipBack;

  /// Localized notification control labels for an interval in seconds.
  final String Function(int seconds)? _skipForwardLabel;
  final String Function(int seconds)? _skipBackLabel;
  final LocalFileResolver? _localFiles;
  final NextInQueue? _nextInQueue;
  final DateTime Function() _clock;
  final AudioPlayer _player;
  final _subs = <StreamSubscription<Object?>>[];

  final _snapshots = StreamController<PlayerSnapshot>.broadcast();
  final _nowPlaying = StreamController<NowPlaying?>.broadcast();
  NowPlaying? _current;
  PlayerSnapshot _snapshot = PlayerSnapshot.idle;
  DateTime? _lastSave;
  bool _sourceLoaded = false;
  bool _completed = false;

  // ---- PlaybackEngine -----------------------------------------------------

  @override
  Stream<PlayerSnapshot> get snapshots =>
      currentThen(() => _snapshot, _snapshots.stream);

  @override
  Stream<Duration> get position => _player.positionStream;

  @override
  Stream<NowPlaying?> get nowPlaying =>
      currentThen(() => _current, _nowPlaying.stream);

  @override
  NowPlaying? get currentNowPlaying => _current;

  @override
  PlayerSnapshot get currentSnapshot => _snapshot;

  @override
  Future<void> playEpisode(
    Episode episode, {
    Podcast? podcast,
    Duration? startAt,
    bool autoplay = true,
  }) async {
    await saveProgress();
    final local = await _localFiles?.call(episode.id);
    final streamUri = SafeUrl.parseHttps(episode.audioUrl);
    final AudioSource source;
    if (local != null) {
      source = AudioSource.file(local);
    } else {
      final uri = streamUri;
      if (uri == null) {
        _log.warning('Refusing unsupported audio URL for ${episode.id}');
        throw ArgumentError.value(
          episode.audioUrl,
          'episode.audioUrl',
          'Unsupported audio URL',
        );
      }
      source = AudioSource.uri(uri);
    }
    try {
      await _player.setAudioSource(source, initialPosition: startAt);
    } on Object catch (e) {
      var recovered = false;
      if (local != null && streamUri != null) {
        // The downloaded file is unreadable: stream instead.
        _log.warning('Local file failed, streaming ${episode.id}', e);
        try {
          await _player.setAudioSource(
            AudioSource.uri(streamUri),
            initialPosition: startAt,
          );
          recovered = true;
        } on Object catch (streamError) {
          _log.warning('Streaming fallback failed', streamError);
        }
      }
      if (!recovered) {
        _log.warning('Could not load episode audio', e);
        _sourceLoaded = false;
        _completed = false;
        if (_current != null) {
          _current = null;
          _nowPlaying.add(null);
          mediaItem.add(null);
        }
        try {
          await _player.stop();
        } on Object catch (stopError) {
          _log.fine('Stopping player after load failure failed', stopError);
        }
        _snapshot = PlayerSnapshot.idle;
        _snapshots.add(_snapshot);
        playbackState.add(
          playbackState.value.copyWith(
            playing: false,
            processingState: AudioProcessingState.idle,
          ),
        );
        rethrow;
      }
    }
    _current = NowPlaying(episode: episode, podcast: podcast);
    _sourceLoaded = true;
    _completed = false;
    _nowPlaying.add(_current);
    final art = SafeUrl.parseHttps(episode.artworkUrl ?? podcast?.artworkUrl);
    mediaItem.add(
      MediaItem(
        id: episode.id,
        title: episode.title,
        album: podcast?.title,
        artist: podcast?.author,
        artUri: art,
        duration: episode.duration,
        extras: {'feedUrl': episode.feedUrl},
      ),
    );
    if (autoplay) await play();
  }

  @override
  Future<void> play() async {
    _completed = false;
    _lastSave = _clock();
    unawaited(_player.play());
  }

  @override
  Future<void> pause() async {
    await _player.pause();
    await saveProgress();
  }

  @override
  Future<void> stop() async {
    await saveProgress();
    await _player.stop();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) async {
    if (position > Duration.zero) _completed = false;
    await _player.seek(position);
    await saveProgress();
  }

  @override
  Future<void> seekBy(Duration delta) async {
    var target = _player.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    final d = _player.duration;
    if (d != null && target > d) target = d;
    await seek(target);
  }

  @override
  Future<void> fastForward() => seekBy(_skipForward());

  @override
  Future<void> rewind() => seekBy(-_skipBack());

  @override
  void refreshControls() => _onEvent(null);

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> setSkipSilence(bool enabled) =>
      _player.setSkipSilenceEnabled(enabled);

  @override
  Future<void> setVolumeBoost(bool enabled) async {
    // Needs an AndroidLoudnessEnhancer pipeline; arrives with #10.
  }

  @override
  Future<void> onTaskRemoved() async {
    await pause();
  }

  @override
  Future<void> saveProgress() async {
    final now = _current;
    if (now == null || !_sourceLoaded || _completed) return;
    final position = _player.position;
    final duration = _player.duration ?? now.episode.duration;
    final played = ProgressPolicy.isPlayed(
      position: position,
      duration: duration,
    );
    await _write(now, played ? Duration.zero : position, duration, played);
  }

  // ---- internals ------------------------------------------------------------

  Future<void> _write(
    NowPlaying now,
    Duration position,
    Duration? duration,
    bool played,
  ) async {
    final t = _clock().toUtc();
    _lastSave = t;
    try {
      await _store.save(
        EpisodeState(
          episodeId: now.episode.id,
          feedUrl: now.episode.feedUrl,
          position: position,
          duration: duration,
          played: played,
          lastPlayedAt: t,
          updatedAt: t,
        ),
      );
    } on Exception catch (e) {
      _log.warning('Saving progress failed', e);
    }
  }

  Future<void> _maybeSave() async {
    if (ProgressPolicy.shouldSave(_lastSave, _clock().toUtc())) {
      await saveProgress();
    }
  }

  Future<void> _onCompleted() async {
    final now = _current;
    if (now == null || !_sourceLoaded || _completed) return;
    _completed = true;
    await _write(
      now,
      Duration.zero,
      _player.duration ?? now.episode.duration,
      true,
    );
    final next = await _nextInQueue?.call();
    if (next != null) {
      await playEpisode(next);
    } else {
      await _player.pause();
      await _player.seek(Duration.zero);
    }
  }

  void _onDuration(Duration? d) {
    final item = mediaItem.value;
    if (d != null && item != null && item.duration != d) {
      mediaItem.add(item.copyWith(duration: d));
    }
    _onEvent(null);
  }

  void _onError(Object e, StackTrace s) {
    _log.warning('Playback error', e);
  }

  void _onEvent(PlaybackEvent? _) {
    final playing = _player.playing;
    final processing = switch (_player.processingState) {
      ProcessingState.idle => PlayerProcessing.idle,
      ProcessingState.loading => PlayerProcessing.loading,
      ProcessingState.buffering => PlayerProcessing.buffering,
      ProcessingState.ready => PlayerProcessing.ready,
      ProcessingState.completed => PlayerProcessing.completed,
    };
    _snapshot = PlayerSnapshot(
      playing: playing,
      processing: processing,
      position: _player.position,
      buffered: _player.bufferedPosition,
      duration: _player.duration,
      speed: _player.speed,
    );
    _snapshots.add(_snapshot);
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          _labelled(MediaControl.rewind, _skipBackLabel, _skipBack),
          if (playing) MediaControl.pause else MediaControl.play,
          _labelled(MediaControl.fastForward, _skipForwardLabel, _skipForward),
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: switch (processing) {
          PlayerProcessing.idle => AudioProcessingState.idle,
          PlayerProcessing.loading => AudioProcessingState.loading,
          PlayerProcessing.buffering => AudioProcessingState.buffering,
          PlayerProcessing.ready => AudioProcessingState.ready,
          PlayerProcessing.completed => AudioProcessingState.completed,
        },
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
      ),
    );
  }

  static MediaControl _labelled(
    MediaControl control,
    String Function(int seconds)? label,
    Duration Function() interval,
  ) => label == null
      ? control
      : MediaControl(
          androidIcon: control.androidIcon,
          label: label(interval().inSeconds),
          action: control.action,
        );

  /// Releases the player (tests / hot restart).
  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await _snapshots.close();
    await _nowPlaying.close();
    await _player.dispose();
  }
}

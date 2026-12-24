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

/// An episode paused at a position without its audio in the player.
typedef _Held = ({NowPlaying now, Duration position, Duration? duration});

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
        // Until a new source is ready the player reports the old one's time.
        if (!_sourceLoaded) return;
        _positions.add(_position);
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
  final _positions = StreamController<Duration>.broadcast();

  /// The episode shown everywhere. Its audio is only in the player while
  /// [_sourceLoaded]; otherwise it is loading, or on hold: paused at
  /// [_lastPosition] until [play] loads it.
  NowPlaying? _current;
  PlayerSnapshot _snapshot = PlayerSnapshot.idle;
  DateTime? _lastSave;
  bool _sourceLoaded = false;
  bool _completed = false;

  /// Last trustworthy position of [_current]; the player's own value goes
  /// stale when it errors or loads something else.
  Duration _lastPosition = Duration.zero;

  /// Length of [_current] while its audio is not in the player.
  Duration? _heldDuration;

  /// Counts requests to load something, so that the last one wins.
  int _requests = 0;

  /// The request being loaded; older loads that finish late are ignored.
  int _activeLoad = 0;
  bool _loading = false;
  bool _playWhenLoaded = false;

  /// What to go back to if the current load fails.
  _Held? _fallback;

  /// Loading [_current] again failed.
  bool _failed = false;
  bool _stopped = false;

  /// Position of [_current], whether or not its audio is in the player.
  Duration get _position {
    if (_sourceLoaded) {
      final p = _player.position;
      switch (_player.processingState) {
        case ProcessingState.ready || ProcessingState.completed:
          _lastPosition = p;
        case ProcessingState.buffering:
          // Can lag behind what was already played.
          if (p > _lastPosition) _lastPosition = p;
        case ProcessingState.idle || ProcessingState.loading:
          break;
      }
    }
    return _lastPosition;
  }

  Duration? get _duration => _sourceLoaded
      ? _player.duration ?? _current?.episode.duration
      : _heldDuration;

  // ---- PlaybackEngine -----------------------------------------------------

  @override
  Stream<PlayerSnapshot> get snapshots =>
      currentThen(() => _snapshot, _snapshots.stream);

  @override
  Stream<Duration> get position =>
      currentThen(() => _position, _positions.stream);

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
    final now = NowPlaying(episode: episode, podcast: podcast);
    await _load(now, startAt: startAt, autoplay: autoplay);
  }

  @override
  void restoreEpisode(
    Episode episode, {
    Podcast? podcast,
    Duration position = Duration.zero,
    Duration? duration,
  }) {
    // The user was faster.
    if (_current != null || _requests > 0) return;
    _current = NowPlaying(episode: episode, podcast: podcast);
    _lastPosition = position;
    _heldDuration = duration ?? episode.duration;
    _publishEpisode();
    _publish();
  }

  /// Loads [next], or with [resume] the held [_current] again at its
  /// position. A newer request silently supersedes this one. On failure the
  /// previous episode is back, paused where it was, and the error is thrown.
  Future<void> _load(
    NowPlaying next, {
    Duration? startAt,
    bool autoplay = true,
    bool resume = false,
  }) async {
    final request = ++_requests;
    final episode = next.episode;
    final local = await _localFiles?.call(episode.id);
    if (request != _requests) return;
    final streamUri = SafeUrl.parseHttps(episode.audioUrl);
    if (local == null && streamUri == null) {
      _log.warning('Refusing unsupported audio URL for ${episode.id}');
      throw ArgumentError.value(
        episode.audioUrl,
        'episode.audioUrl',
        'Unsupported audio URL',
      );
    }

    // Reads the outgoing episode's position before anything changes.
    final saving = saveProgress();
    final superseding = _loading;
    if (!superseding) _fallback = _hold();
    final start = resume ? _lastPosition : startAt ?? Duration.zero;
    _heldDuration = resume ? _duration : episode.duration;
    _activeLoad = request;
    _loading = true;
    _playWhenLoaded = autoplay;
    _sourceLoaded = false;
    _completed = false;
    _failed = false;
    _stopped = false;
    _current = next;
    _lastPosition = start;
    _publishEpisode();
    // Playback starts again only once the new source is ready.
    if (_player.playing) unawaited(_quietly(_player.pause));
    _publish();
    await saving;

    try {
      // just_audio can make a new load wait for the previous one to finish;
      // stopping aborts that one.
      if (superseding) await _quietly(_player.stop);
      if (request != _activeLoad) return;
      await _setSource(request, local, streamUri, start);
    } on Object catch (e) {
      if (request != _activeLoad) return;
      _log.warning('Could not load episode audio', e);
      final fallback = _fallback;
      _fallback = null;
      _loading = false;
      _failed = resume && _playWhenLoaded;
      if (!resume) {
        _current = fallback?.now;
        _lastPosition = fallback?.position ?? Duration.zero;
        _heldDuration = fallback?.duration;
        _publishEpisode();
      }
      _publish();
      await _quietly(_player.stop);
      rethrow;
    }
    if (request != _activeLoad) return;
    final wanted = _lastPosition;
    _loading = false;
    _fallback = null;
    _sourceLoaded = true;
    // The user may have moved the slider meanwhile.
    if (wanted != start) unawaited(_quietly(() => _player.seek(wanted)));
    _updateItemDuration(_player.duration);
    // No publishing before this: a moment of "paused" would drop the service
    // out of the foreground.
    if (_playWhenLoaded) await play();
    _publish();
  }

  Future<void> _setSource(
    int request,
    String? local,
    Uri? streamUri,
    Duration start,
  ) async {
    if (local != null) {
      try {
        await _player.setAudioSource(
          AudioSource.file(local),
          initialPosition: start,
        );
        return;
      } on Object catch (e) {
        if (streamUri == null || request != _activeLoad) rethrow;
        // The downloaded file is unreadable: stream instead.
        _log.warning('Local file failed, streaming instead', e);
      }
    }
    await _player.setAudioSource(
      AudioSource.uri(streamUri!),
      initialPosition: start,
    );
  }

  _Held? _hold() => switch (_current) {
    null => null,
    final now => (
      now: now,
      position: _completed ? Duration.zero : _position,
      duration: _duration,
    ),
  };

  Future<void> _quietly(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (e) {
      _log.fine('Player command failed', e);
    }
  }

  @override
  Future<void> play() async {
    if (_loading) {
      _playWhenLoaded = true;
      _publish();
      return;
    }
    if (!_sourceLoaded) {
      final now = _current;
      if (now == null) return;
      try {
        await _load(now, resume: true);
      } on Object {
        // Logged; the snapshot tells the UI.
      }
      return;
    }
    _completed = false;
    _lastSave = _clock();
    unawaited(_player.play());
  }

  @override
  Future<void> pause() async {
    if (!_sourceLoaded) {
      _playWhenLoaded = false;
      _publish();
      return;
    }
    await _player.pause();
    await saveProgress();
  }

  @override
  Future<void> stop() async {
    final saving = saveProgress();
    // Drops any load in progress; play() loads the episode again.
    _activeLoad = ++_requests;
    final held = _hold();
    _loading = false;
    _fallback = null;
    _playWhenLoaded = false;
    _sourceLoaded = false;
    _completed = false;
    _failed = false;
    _stopped = true;
    _lastPosition = held?.position ?? Duration.zero;
    _heldDuration = held?.duration;
    _publish();
    await saving;
    await _player.stop();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) async {
    _lastPosition = position;
    if (!_sourceLoaded) {
      final now = _current;
      if (now == null) return;
      _publish();
      // A load in progress starts there; it is saved once it plays.
      if (!_loading) await _save(now, position, _duration);
      return;
    }
    if (position > Duration.zero) _completed = false;
    await _player.seek(position);
    await saveProgress();
  }

  @override
  Future<void> seekBy(Duration delta) async {
    var target = _position + delta;
    if (target < Duration.zero) target = Duration.zero;
    final d = _duration;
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
    await _save(now, _position, _duration);
  }

  // ---- internals ------------------------------------------------------------

  Future<void> _save(NowPlaying now, Duration position, Duration? duration) {
    final played = ProgressPolicy.isPlayed(
      position: position,
      duration: duration,
    );
    return _write(now, played ? Duration.zero : position, duration, played);
  }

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
    final requests = _requests;
    await _write(now, Duration.zero, _duration, true);
    final next = await _nextInQueue?.call();
    // Something else was chosen meanwhile.
    if (requests != _requests) return;
    if (next != null) {
      await _quietly(() => playEpisode(next));
    } else {
      await _player.pause();
      await _player.seek(Duration.zero);
    }
  }

  void _onDuration(Duration? d) {
    _updateItemDuration(d);
    _publish();
  }

  void _updateItemDuration(Duration? d) {
    final item = mediaItem.value;
    if (_sourceLoaded && d != null && item != null && item.duration != d) {
      mediaItem.add(item.copyWith(duration: d));
    }
  }

  void _onError(Object e, StackTrace s) => _onPlaybackError(e);

  void _onEvent(PlaybackEvent? event) {
    // just_audio reports errors as an idle event with an error code, not as
    // stream errors.
    if (event?.errorCode case final code?
        when _player.processingState == ProcessingState.idle) {
      _onPlaybackError('($code) ${event?.errorMessage}');
    }
    _publish();
  }

  /// Playback broke, e.g. the connection was lost: puts the episode on hold
  /// where it got to, so that one [play] loads it again there.
  void _onPlaybackError(Object error) {
    // Errors while loading are reported by the load itself.
    if (!_sourceLoaded) return;
    _log.warning('Playback error', error);
    unawaited(saveProgress());
    final held = _hold();
    // An error while paused is no news until the user presses Play.
    _failed = _player.playing;
    _sourceLoaded = false;
    _completed = false;
    _lastPosition = held?.position ?? Duration.zero;
    _heldDuration = held?.duration;
    // just_audio is still firing the error event and refuses commands until
    // it is done.
    scheduleMicrotask(() {
      if (!_sourceLoaded && _player.playing) {
        unawaited(_quietly(_player.pause));
      }
    });
    _publish();
  }

  void _publishEpisode() {
    final now = _current;
    _nowPlaying.add(now);
    mediaItem.add(
      now == null
          ? null
          : MediaItem(
              id: now.episode.id,
              title: now.episode.title,
              album: now.podcast?.title,
              artist: now.podcast?.author,
              artUri: SafeUrl.parseHttps(now.artworkUrl),
              duration: _heldDuration,
              extras: {'feedUrl': now.episode.feedUrl},
            ),
    );
  }

  /// Publishes the state of [_current]. While its audio is not in the
  /// player, what the player reports belongs to something else.
  void _publish() {
    if (_snapshots.isClosed) return;
    final live = _sourceLoaded;
    final playing = live ? _player.playing : _loading && _playWhenLoaded;
    final processing = live
        ? switch (_player.processingState) {
            ProcessingState.idle => PlayerProcessing.idle,
            ProcessingState.loading => PlayerProcessing.loading,
            ProcessingState.buffering => PlayerProcessing.buffering,
            ProcessingState.ready => PlayerProcessing.ready,
            ProcessingState.completed => PlayerProcessing.completed,
          }
        : _loading
        ? PlayerProcessing.loading
        : PlayerProcessing.idle;
    final position = _position;
    final buffered = live ? _player.bufferedPosition : position;
    if (!live) _positions.add(position);
    _snapshot = PlayerSnapshot(
      playing: playing,
      processing: processing,
      position: position,
      buffered: buffered,
      duration: _duration,
      speed: _player.speed,
      failed: _failed,
    );
    _snapshots.add(_snapshot);
    final osState = switch (processing) {
      // On hold: keep the paused notification so Play works from it.
      PlayerProcessing.idle when !live && _current != null && !_stopped =>
        AudioProcessingState.ready,
      PlayerProcessing.idle => AudioProcessingState.idle,
      // The notification shows a spinner instead of its play button while
      // loading, so only say so when playback is wanted.
      PlayerProcessing.loading ||
      PlayerProcessing.buffering when !playing => AudioProcessingState.ready,
      PlayerProcessing.loading => AudioProcessingState.loading,
      PlayerProcessing.buffering => AudioProcessingState.buffering,
      PlayerProcessing.ready => AudioProcessingState.ready,
      PlayerProcessing.completed => AudioProcessingState.completed,
    };
    final spinner =
        osState == AudioProcessingState.loading ||
        osState == AudioProcessingState.buffering;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          _labelled(MediaControl.rewind, _skipBackLabel, _skipBack),
          if (playing) MediaControl.pause else MediaControl.play,
          _labelled(MediaControl.fastForward, _skipForwardLabel, _skipForward),
        ],
        systemActions: {
          MediaAction.seek,
          MediaAction.seekBackward,
          // Android's media card counts loading, buffering and paused all as
          // "not playing", and ignores a change between them unless the
          // available actions change too: it would keep the spinner, which
          // can't be tapped, while paused. This one can be missed meanwhile
          // (audio_service always enables most others on Android).
          if (!spinner) MediaAction.seekForward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: osState,
        playing: playing,
        updatePosition: position,
        bufferedPosition: buffered,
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
    _activeLoad = ++_requests;
    for (final s in _subs) {
      await s.cancel();
    }
    await _snapshots.close();
    await _nowPlaying.close();
    await _positions.close();
    await _player.dispose();
  }
}

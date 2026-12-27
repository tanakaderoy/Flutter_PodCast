import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:just_audio/just_audio.dart';
import 'package:logging/logging.dart';
import 'package:pod_cast_app/core/utils/streams.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/domain/playback_engine.dart';
import 'package:pod_cast_app/features/player/domain/progress_policy.dart';
import 'package:pod_cast_app/features/player/domain/progress_store.dart';
import 'package:pod_cast_app/features/player/domain/sleep_timer.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:pod_cast_app/features/queue/domain/queue_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// Returns a local file for a downloaded episode (#8); foundation: none.
typedef LocalFileResolver = Future<String?> Function(String episodeId);

/// Returns the playback speed for a show.
typedef SpeedResolver = Future<double> Function(String feedUrl);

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
    this._skipNextLabel,
    this._localFiles,
    this._queue,
    this._sendSkipIntervals,
    bool Function()? continuousPlayback,
    this._speedFor,
    DateTime Function()? clock,
    AudioPlayer? player,
    this._loudness,
  }) : _store = progressStore,
       _continuousPlayback = continuousPlayback ?? (() => true),
       _clock = clock ?? DateTime.now,
       _player = player ?? AudioPlayer() {
    _subs.add(_player.playbackEventStream.listen(_onEvent, onError: _onError));
    _subs.add(
      _player.playingStream.listen((_) {
        _onEvent(null);
        if (_asleep && _player.playing) {
          // A call or another app that had paused playback is over, but the
          // sleep timer ended meanwhile. just_audio may still be firing.
          _asleep = false;
          scheduleMicrotask(() => unawaited(_quietly(pause)));
        }
      }),
    );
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
    if (_queue case final upNext?) {
      _subs.add(
        upNext.watch().listen(
          _onQueue,
          onError: (Object e) => _log.warning('Reading Up next failed', e),
        ),
      );
    }
  }

  static final _log = Logger('PodcastAudioHandler');

  final ProgressStore _store;
  final Duration Function() _skipForward;
  final Duration Function() _skipBack;

  /// Localized notification control labels for an interval in seconds.
  final String Function(int seconds)? _skipForwardLabel;
  final String Function(int seconds)? _skipBackLabel;
  final String? Function()? _skipNextLabel;

  /// Set where the OS keeps its own copy of the skip intervals (iOS).
  final Future<void> Function()? _sendSkipIntervals;
  final LocalFileResolver? _localFiles;

  /// Up next (#7). The database drives the order; this only follows it.
  final QueueRepository? _queue;

  /// Whether the next queued episode starts when one ends.
  final bool Function() _continuousPlayback;
  List<QueuedEpisode> _queued = const [];

  /// Applied to every episode that is loaded, so that a change of show gets
  /// the right speed in the background too.
  final SpeedResolver? _speedFor;
  final DateTime Function() _clock;
  final AudioPlayer _player;

  /// Volume boost, part of [_player]'s pipeline. Null where the platform has
  /// no audio effects.
  final AndroidLoudnessEnhancer? _loudness;

  /// How much louder volume boost is, in decibels.
  static const volumeBoostGain = 8.0;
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

  /// Episode and player position of the last save.
  (String, Duration)? _saved;
  bool _sourceLoaded = false;
  bool _completed = false;

  /// Last trustworthy position of [_current]; the player's own value goes
  /// stale when it errors or loads something else.
  Duration _lastPosition = Duration.zero;

  /// Length of [_current] while its audio is not in the player.
  Duration? _heldDuration;

  /// Counts requests to load something, so that the last one wins.
  int _requests = 0;

  /// Requests still looking for their audio, before they change anything.
  int _starting = 0;

  /// Count pauses and seeks asked for, to notice one that arrives while the
  /// end of an episode is being handled.
  int _pauses = 0;
  int _seeks = 0;

  /// The sleep timer (#11).
  late final _sleep = SleepCountdown(
    clock: _clock,
    onVolume: _setVolume,
    onElapsed: () => unawaited(_onSleepTimerElapsed()),
  );
  double _volume = 1;

  /// The sleep timer ended while playback was paused: only [play] may start it
  /// again.
  bool _asleep = false;

  /// Counts speed changes, so that a slow lookup never undoes a newer one.
  int _speedChanges = 0;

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

  bool get _playing =>
      _sourceLoaded ? _player.playing : _loading && _playWhenLoaded;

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
    unawaited(_applySpeed());
    _publishEpisode();
    _publish();
  }

  /// Loads [next], or with [resume] the held [_current] again at its
  /// position. A newer request silently supersedes this one. On failure the
  /// previous episode is back, paused where it was, and the error is thrown;
  /// with [holdOnFailure] [next] stays instead, on hold, so that [play] tries
  /// it again.
  Future<void> _load(
    NowPlaying next, {
    Duration? startAt,
    bool autoplay = true,
    bool resume = false,
    bool holdOnFailure = false,
    bool Function()? abandon,
  }) async {
    _checkSleepTimer();
    final request = ++_requests;
    final episode = next.episode;
    final String? local;
    _starting++;
    try {
      local = await _localFiles?.call(episode.id);
    } finally {
      _starting--;
    }
    if (request != _requests || (abandon?.call() ?? false)) return;
    final streamUri = SafeUrl.parseHttps(episode.audioUrl);
    if (local == null && streamUri == null) {
      _log.warning('Refusing unsupported audio URL for ${episode.id}');
      // The episode before may have ended while this one was looked up.
      if (!holdOnFailure && _sourceLoaded && _completed) await _rewindEnded();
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
    final speed = _applySpeed();
    await saving;

    try {
      // just_audio can make a new load wait for the previous one to finish;
      // stopping aborts that one.
      if (superseding) await _quietly(_player.stop);
      if (request != _activeLoad) return;
      await _setSource(request, local, streamUri, start);
      await speed;
    } on Object catch (e) {
      if (request != _activeLoad) return;
      _log.warning('Could not load episode audio', e);
      final fallback = _fallback;
      _fallback = null;
      _loading = false;
      final keep = resume || holdOnFailure;
      _failed = keep && _playWhenLoaded;
      if (!keep) {
        _current = fallback?.now;
        _lastPosition = fallback?.position ?? Duration.zero;
        _heldDuration = fallback?.duration;
        unawaited(_applySpeed());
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
    // Loaded, so it is no longer up next.
    unawaited(_leaveQueue(next));
    // The user may have moved the slider meanwhile.
    if (wanted != start) unawaited(_quietly(() => _player.seek(wanted)));
    _updateItemDuration(_player.duration);
    // No publishing before this: a moment of "paused" would drop the service
    // out of the foreground.
    if (_playWhenLoaded) _start();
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
    _checkSleepTimer();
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
    // Pressed while the end is still being handled: playing on from there would
    // stay stuck. After a seek back [_completed] is unset.
    if (_completed && _player.processingState == ProcessingState.completed) {
      // Not paused, so what follows the end goes ahead.
      if (_player.playing) return;
      // Paused, which called that off: start over.
      _seeks++;
      _lastPosition = Duration.zero;
      unawaited(_quietly(() => _player.seek(Duration.zero)));
    }
    _start();
  }

  void _start() {
    _completed = false;
    _lastSave = _clock();
    _asleep = false;
    _setVolume(_sleep.volume);
    unawaited(_player.play());
  }

  @override
  Future<void> pause() async {
    _pauses++;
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
    _sleep.cancel();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) async {
    _seeks++;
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
  void refreshControls() {
    final send = _sendSkipIntervals;
    if (send == null) return _publish();
    unawaited(_resendSkipControls(send));
  }

  Future<void> _resendSkipControls(Future<void> Function() send) async {
    try {
      await send();
    } on Object catch (e) {
      _log.warning('Sending the skip intervals failed', e);
    }
    if (_snapshots.isClosed) return;
    // iOS reads an interval only when its skip command is switched on, so
    // switch both off and publish them again.
    const skips = {MediaAction.rewind, MediaAction.fastForward};
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          for (final c in playbackState.value.controls)
            if (!skips.contains(c.action)) c,
        ],
      ),
    );
    _publish();
  }

  @override
  Future<void> setSpeed(double speed) {
    _speedChanges++;
    return _player.setSpeed(speed);
  }

  /// Sets the speed for the show of [_current].
  Future<void> _applySpeed() async {
    final resolve = _speedFor;
    final now = _current;
    if (resolve == null || now == null) return;
    final change = ++_speedChanges;
    await _quietly(() async {
      final speed = await resolve(now.episode.feedUrl);
      if (change != _speedChanges || speed == _player.speed) return;
      await _player.setSpeed(speed);
    });
  }

  @override
  bool get supportsAudioEffects => _loudness != null;

  @override
  Future<void> setSkipSilence(bool enabled) async {
    if (!supportsAudioEffects) return;
    await _quietly(() => _player.setSkipSilenceEnabled(enabled));
  }

  @override
  Future<void> setVolumeBoost(bool enabled) async {
    final loudness = _loudness;
    if (loudness == null) return;
    await _quietly(() async {
      await loudness.setTargetGain(enabled ? volumeBoostGain : 0);
      await loudness.setEnabled(enabled);
    });
  }

  // ---- Sleep timer ----------------------------------------------------------

  @override
  Stream<SleepTimer?> get sleepTimer =>
      currentThen(() => _sleep.current, _sleep.changes);

  @override
  void setSleepTimer(Duration duration) => _sleep.start(duration);

  @override
  void sleepAtEndOfEpisode() => _sleep.startEndOfEpisode();

  @override
  void extendSleepTimer(Duration by) => _sleep.extend(by);

  @override
  void cancelSleepTimer() => _sleep.cancel();

  /// Before playback starts: a timer that ran out while the paused app was
  /// frozen must not stop it.
  void _checkSleepTimer() {
    if (!_playing) _sleep.check();
  }

  Future<void> _onSleepTimerElapsed() async {
    if (_playing) {
      await _quietly(pause);
    } else {
      _asleep = true;
    }
    _setVolume(_sleep.volume);
  }

  void _setVolume(double volume) {
    if (volume == _volume) return;
    _volume = volume;
    unawaited(_quietly(() => _player.setVolume(volume)));
  }

  @override
  Future<void> onTaskRemoved() async {
    await pause();
  }

  @override
  Future<void> saveProgress() async {
    final now = _current;
    if (now == null || !_sourceLoaded || _completed) return;
    final position = _position;
    // Not listened to since: saving again would only make this device's
    // position look newer than one synced from another device.
    if (_saved == (now.episode.id, position)) return;
    await _save(now, position, _duration);
  }

  @override
  Future<void> adoptPosition(String episodeId, Duration position) async {
    if (_current?.episode.id != episodeId || _loading || _snapshot.playing) {
      return;
    }
    _lastPosition = position;
    _saved = (episodeId, position);
    if (_sourceLoaded) {
      _completed = false;
      await _quietly(() => _player.seek(position));
    }
    _publish();
  }

  // ---- internals ------------------------------------------------------------

  Future<void> _save(
    NowPlaying now,
    Duration position,
    Duration? duration,
  ) async {
    final played = ProgressPolicy.isPlayed(
      position: position,
      duration: duration,
    );
    if (await _write(
      now,
      played ? Duration.zero : position,
      duration,
      played,
    )) {
      _saved = (now.episode.id, position);
    }
  }

  /// Returns whether it was stored.
  Future<bool> _write(
    NowPlaying now,
    Duration position,
    Duration? duration,
    bool played,
  ) async {
    final t = _clock().toUtc();
    _lastSave = t;
    _saved = null;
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
      return true;
    } on Exception catch (e) {
      _log.warning('Saving progress failed', e);
      return false;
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
    final pauses = _pauses;
    final seeks = _seeks;
    // Something else was chosen and is about to replace this episode.
    final replaced = _starting > 0;
    bool interrupted() => pauses != _pauses || seeks != _seeks;
    await _write(now, Duration.zero, _duration, true);
    // Finished, so it must not come up again.
    await _dequeue(now.episode.id);
    if (replaced) return;
    if (requests == _requests && !interrupted()) {
      if (_sleep.stopsWithEpisode) {
        _sleep.cancel();
      } else if (_continuousPlayback()) {
        await _advance(requests, abandon: interrupted);
      }
    }
    // Something else took over, or the user went back into this episode.
    if (_current != now || !_sourceLoaded || !_completed || _starting > 0) {
      return;
    }
    if (seeks != _seeks) {
      _completed = false;
      return;
    }
    await _rewindEnded();
  }

  /// Leaves a finished episode paused at its start.
  Future<void> _rewindEnded() async {
    await _player.pause();
    await _player.seek(Duration.zero);
  }

  // ---- Up next --------------------------------------------------------------

  /// Plays the first queued episode, unless a request newer than [requests]
  /// came first or [abandon] says to leave it. One that cannot be loaded
  /// (offline) stays on hold, and queued, with the error shown.
  Future<void> _advance(int requests, {bool Function()? abandon}) async {
    final upNext = _queue;
    if (upNext == null) return;
    var expected = requests;
    bool stale() => expected != _requests || (abandon?.call() ?? false);
    final List<QueuedEpisode> items;
    try {
      items = await upNext.items();
    } on Exception catch (e) {
      _log.warning('Reading Up next failed', e);
      return;
    }
    for (final item in items) {
      if (stale()) return;
      if (item.episode.id == _current?.episode.id) {
        await _dequeue(item.episode.id);
        continue;
      }
      try {
        await _load(
          NowPlaying(episode: item.episode, podcast: item.podcast),
          startAt: item.startAt,
          holdOnFailure: true,
          abandon: abandon,
        );
      } on ArgumentError {
        // Its audio can never be played: skip it for good.
        expected++;
        await _dequeue(item.episode.id);
        continue;
      } on Object {
        // Logged; the snapshot tells the UI.
      }
      return;
    }
  }

  /// Takes [now], just loaded, off the queue. Its progress is saved first:
  /// if it is paused or the app is closed before it plays for a while, that
  /// is all that remembers it.
  Future<void> _leaveQueue(NowPlaying now) async {
    final upNext = _queue;
    if (upNext == null) return;
    try {
      final items = await upNext.items();
      if (!items.any((i) => i.episode.id == now.episode.id)) return;
    } on Exception catch (e) {
      _log.warning('Reading Up next failed', e);
      return;
    }
    if (_current == now) await saveProgress();
    await _dequeue(now.episode.id);
  }

  Future<void> _dequeue(String episodeId) async {
    try {
      await _queue?.remove(episodeId);
    } on Exception catch (e) {
      _log.warning('Updating Up next failed', e);
    }
  }

  /// Skip next from the notification, lock screen or headset.
  @override
  Future<void> skipToNext() async {
    final skipped = _current?.episode.id;
    final waiting = _queued.any((i) => i.episode.id != skipped);
    if (!waiting) return;
    final requests = _requests;
    // Skipping an episode that never got to play takes it off the queue.
    if (skipped != null) await _dequeue(skipped);
    // Something else was chosen meanwhile.
    if (requests != _requests) return;
    await _advance(requests);
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    final items = queue.value;
    if (index < 0 || index >= items.length) return;
    final id = items[index].id;
    if (id == _current?.episode.id) return play();
    for (final item in _queued) {
      if (item.episode.id != id) continue;
      await _quietly(
        () => playEpisode(
          item.episode,
          podcast: item.podcast,
          startAt: item.startAt,
        ),
      );
      return;
    }
  }

  void _onQueue(List<QueuedEpisode> items) {
    final changed = !listEquals(
      [for (final i in items) i.episode.id],
      [for (final i in _queued) i.episode.id],
    );
    // The loaded episode was queued again: it must not come up again. One on
    // hold stays, as it has not played.
    final id = _current?.episode.id;
    final requeued =
        _sourceLoaded &&
        items.any((i) => i.episode.id == id) &&
        !_queued.any((i) => i.episode.id == id);
    _queued = items;
    if (requeued) unawaited(_dequeue(id!));
    if (!changed) return;
    _publishQueue();
    // Shows or hides the skip-next control.
    if (_current != null) _publish();
  }

  /// The system's view of the queue: the loaded episode, then what follows.
  void _publishQueue() {
    final now = _current;
    queue.add([
      if (now != null) _mediaItem(now.episode, now.podcast, now.artworkUrl),
      for (final i in _queued)
        if (i.episode.id != now?.episode.id)
          _mediaItem(
            i.episode,
            i.podcast,
            i.episode.artworkUrl ?? i.podcast?.artworkUrl,
          ),
    ]);
  }

  static MediaItem _mediaItem(
    Episode episode,
    Podcast? podcast,
    String? artworkUrl, {
    Duration? duration,
  }) => MediaItem(
    id: episode.id,
    title: episode.title,
    album: podcast?.title,
    artist: podcast?.author,
    artUri: SafeUrl.parseHttps(artworkUrl),
    duration: duration ?? episode.duration,
    extras: {'feedUrl': episode.feedUrl},
  );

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
          : _mediaItem(
              now.episode,
              now.podcast,
              now.artworkUrl,
              duration: _heldDuration,
            ),
    );
    _publishQueue();
  }

  /// Publishes the state of [_current]. While its audio is not in the
  /// player, what the player reports belongs to something else.
  void _publish() {
    if (_snapshots.isClosed) return;
    final live = _sourceLoaded;
    final playing = _playing;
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
          if (_queued.any((i) => i.episode.id != _current?.episode.id))
            _nextControl(),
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

  MediaControl _nextControl() {
    const control = MediaControl.skipToNext;
    return MediaControl(
      androidIcon: control.androidIcon,
      label: _skipNextLabel?.call() ?? control.label,
      action: control.action,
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
    await _sleep.dispose();
    await _snapshots.close();
    await _nowPlaying.close();
    await _positions.close();
    await _player.dispose();
  }
}

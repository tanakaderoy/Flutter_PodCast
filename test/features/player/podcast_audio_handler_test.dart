import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/account/data/auth_providers.dart';
import 'package:pod_cast_app/features/account/domain/auth_repository.dart';
import 'package:pod_cast_app/features/chapters/data/chapters_providers.dart';
import 'package:pod_cast_app/features/chapters/presentation/chapter_providers.dart';
import 'package:pod_cast_app/features/player/data/podcast_audio_handler.dart';
import 'package:pod_cast_app/features/player/data/sqflite_progress_store.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/domain/sleep_timer.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/data/feed_fetcher.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_mappers.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/features/podcast/data/sqflite_podcast_repository.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:pod_cast_app/features/sync/data/sync_providers.dart';
import 'package:pod_cast_app/features/sync/domain/sync_records.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fake_remote_sync_store.dart';
import '../../helpers/fakes.dart';
import '../../helpers/test_database.dart';

class _FakeAudioPlayer implements AudioPlayer {
  // Synchronous like just_audio's.
  final _events = StreamController<PlaybackEvent>.broadcast(sync: true);
  bool _firing = false;
  final _playing = StreamController<bool>.broadcast();
  final _speed = StreamController<double>.broadcast();
  final _duration = StreamController<Duration?>.broadcast();
  final _processing = StreamController<ProcessingState>.broadcast();
  final _position = StreamController<Duration>.broadcast();

  final calls = <String>[];
  final uris = <Uri>[];
  final volumes = <double>[];
  Object? setAudioSourceError;
  bool failFileSources = false;

  /// Sources (by last path segment) that wait here before they load or fail.
  final gates = <String, Completer<void>>{};

  /// Moves playback to [position], as the periodic position stream does.
  void tick(Duration position) {
    _pos = position;
    _position.add(position);
  }

  bool _isPlaying = false;
  Duration _pos = Duration.zero;
  Duration? _dur;
  ProcessingState _state = ProcessingState.idle;
  double _spd = 1.0;

  @override
  bool get playing => _isPlaying;

  @override
  Duration get position => _pos;

  @override
  Duration get bufferedPosition => _pos;

  @override
  Duration? get duration => _dur;

  @override
  double get speed => _spd;

  @override
  ProcessingState get processingState => _state;

  @override
  Stream<PlaybackEvent> get playbackEventStream => _events.stream;

  @override
  Stream<bool> get playingStream => _playing.stream;

  @override
  Stream<double> get speedStream => _speed.stream;

  @override
  Stream<Duration?> get durationStream => _duration.stream;

  @override
  Stream<ProcessingState> get processingStateStream => _processing.stream;

  @override
  Stream<Duration> get positionStream => _position.stream;

  /// Fails like just_audio on Android: an idle event with an error code whose
  /// position is an old one, while `playing` stays true.
  void emitError({required Duration stalePosition}) {
    _state = ProcessingState.idle;
    _pos = stalePosition;
    _processing.add(_state);
    _position.add(_pos);
    _firing = true;
    _events.add(
      PlaybackEvent(
        processingState: _state,
        updatePosition: _pos,
        errorCode: 0,
        errorMessage: 'Source error',
      ),
    );
    _firing = false;
  }

  void emitBuffering() {
    _state = ProcessingState.buffering;
    _processing.add(_state);
    _events.add(PlaybackEvent(processingState: _state, updatePosition: _pos));
  }

  void emitCompleted() {
    _state = ProcessingState.completed;
    _processing.add(_state);
  }

  @override
  Future<Duration?> setAudioSource(
    AudioSource source, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    calls.add('setAudioSource');
    if (source is UriAudioSource) {
      uris.add(source.uri);
    }
    final gate = source is UriAudioSource
        ? gates[source.uri.pathSegments.last]
        : null;
    if (gate != null) {
      // Like just_audio: the player already reports the new source, and keeps
      // whatever `playing` was, while it loads.
      _pos = initialPosition ?? Duration.zero;
      _dur = null;
      _state = ProcessingState.loading;
      _processing.add(_state);
      _position.add(_pos);
      await gate.future;
    }
    if (setAudioSourceError case final err?) throw err;
    if (failFileSources &&
        source is UriAudioSource &&
        source.uri.isScheme('file')) {
      throw PlayerException(1, 'unreadable', null);
    }
    _pos = initialPosition ?? Duration.zero;
    _dur = const Duration(minutes: 30);
    _state = ProcessingState.ready;
    _position.add(_pos);
    _duration.add(_dur);
    _processing.add(_state);
    return _dur;
  }

  @override
  Future<void> play() async {
    calls.add('play');
    _isPlaying = true;
    _playing.add(true);
  }

  @override
  Future<void> pause() async {
    if (_firing) {
      throw StateError(
        'Cannot fire new event. Controller is already firing an event',
      );
    }
    calls.add('pause');
    _isPlaying = false;
    _playing.add(false);
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    _isPlaying = false;
    _playing.add(false);
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    calls.add('seek:$position');
    _pos = position ?? Duration.zero;
    _position.add(_pos);
  }

  @override
  Future<void> setSpeed(double speed) async {
    _spd = speed;
    _speed.add(speed);
  }

  @override
  Future<void> setVolume(double volume) async => volumes.add(volume);

  @override
  Future<void> setSkipSilenceEnabled(bool enabled) async =>
      calls.add('skipSilence:$enabled');

  @override
  Future<void> dispose() async {
    await _events.close();
    await _playing.close();
    await _speed.close();
    await _duration.close();
    await _processing.close();
    await _position.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Chapters implements ChaptersApi {
  @override
  Future<Result<ChapterList>> fetch(String url) async => Ok(
    ChapterList(
      chapters: const [
        Chapter(start: Duration.zero, title: 'Intro'),
        Chapter(start: Duration(minutes: 10), title: 'Interview'),
      ],
    ),
  );
}

/// A feed with a single 30 minute episode.
class _OneEpisodeFeed implements FeedFetcher {
  @override
  Future<Result<FeedResponse>> fetch(
    String feedUrl, {
    String? etag,
    String? lastModified,
  }) async => const Ok(
    FeedBody(
      '<rss version="2.0"><channel><title>Show</title><item>'
      '<title>One</title><guid>one</guid>'
      '<enclosure url="https://cdn.test/one.mp3" type="audio/mpeg"/>'
      '</item></channel></rss>',
    ),
  );
}

/// A handler with a sleep timer and Up next, running on fake time. Nothing
/// draws or resumes the app: the timer only relies on the handler, as in the
/// background.
class _Sleeper {
  _Sleeper(this.tester);

  final WidgetTester tester;
  final player = _FakeAudioPlayer();
  final queue = FakeQueueRepository();
  final store = FakeProgressStore();
  var continuous = true;

  /// Added to the clock without running timers, as while the app is frozen.
  Duration frozen = Duration.zero;

  late final handler = PodcastAudioHandler(
    progressStore: store,
    skipForward: () => const Duration(seconds: 30),
    skipBack: () => const Duration(seconds: 10),
    clock: () => tester.binding.clock.now().add(frozen),
    player: player,
    queue: queue,
    continuousPlayback: () => continuous,
  );

  bool get playing => handler.currentSnapshot.playing;
  String? get episodeId => handler.currentNowPlaying?.episode.id;
  SleepTimer? timer;
  double get volume => player.volumes.lastOrNull ?? 1;

  /// Waits for [action]. Awaiting it directly can hang on fake time, where
  /// only pumping makes progress.
  Future<void> run(Future<void> action) async {
    var done = false;
    unawaited(action.whenComplete(() => done = true));
    for (var i = 0; i < 20 && !done; i++) {
      await tester.pump();
    }
    expect(done, isTrue);
    await tester.pump();
  }

  Future<void> wait(Duration d) async {
    await tester.pump(d);
    await tester.pump();
  }

  Future<void> finishEpisode() async {
    player.emitCompleted();
    await tester.pump();
    await tester.pump();
  }
}

void main() {
  const feed = 'https://feeds.test/a.xml';
  late _FakeAudioPlayer player;
  late FakeProgressStore store;
  late PodcastAudioHandler handler;
  late DateTime now;

  setUp(() {
    player = _FakeAudioPlayer();
    store = FakeProgressStore();
    now = DateTime.utc(2026, 1, 1);
    handler = PodcastAudioHandler(
      progressStore: store,
      skipForward: () => const Duration(seconds: 30),
      skipBack: () => const Duration(seconds: 10),
      clock: () => now,
      player: player,
    );
  });

  tearDown(() async {
    await handler.dispose();
  });

  test('BUG-001: restoring offline keeps the episode, its saved position and retry', () async {
    final ep = testEpisode(feed, 1);
    final saved = EpisodeState(
      episodeId: ep.id,
      feedUrl: feed,
      position: const Duration(minutes: 42),
      duration: const Duration(minutes: 60),
      played: false,
      lastPlayedAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    store.states[ep.id] = saved;
    store.last = (ep, const Podcast(feedUrl: feed, title: 'Show'), saved);

    final repo = FakePodcastRepository()
      ..put(const Podcast(feedUrl: feed, title: 'Show'), [ep]);
    final container = ProviderContainer.test(
      overrides: [
        playbackEngineProvider.overrideWithValue(handler),
        progressStoreProvider.overrideWithValue(store),
        podcastRepositoryProvider.overrideWithValue(repo),
      ],
    );

    player.setAudioSourceError = PlayerException(1, 'offline', null);
    container.read(playerControllerProvider);
    await container.read(playerControllerProvider.notifier).restored;

    // Resuming starts a little before the saved 42:00.
    const position = Duration(minutes: 41, seconds: 58);
    expect(player.calls, isEmpty);
    expect(handler.currentNowPlaying?.episode.id, ep.id);
    expect(handler.mediaItem.value?.id, ep.id);
    expect(handler.currentSnapshot.playing, isFalse);
    expect(handler.currentSnapshot.failed, isFalse);
    expect(handler.currentSnapshot.position, position);
    expect(handler.currentSnapshot.duration, const Duration(minutes: 60));
    expect(await handler.position.first, position);

    // Still offline: Play reports the error and nothing is lost.
    await handler.play();
    expect(handler.currentSnapshot.failed, isTrue);
    expect(handler.currentSnapshot.position, position);

    await handler.saveProgress();
    expect(store.states[ep.id], same(saved));

    player
      ..setAudioSourceError = null
      ..calls.clear();
    final ok = await container
        .read(playerControllerProvider.notifier)
        .tryToggleEpisode(ep.id);
    expect(ok, isTrue);
    expect(player.calls, ['setAudioSource', 'play']);
    expect(player.position, position);
    expect(handler.currentNowPlaying?.episode.id, ep.id);
    expect(handler.currentSnapshot.playing, isTrue);
  });

  group('speed per show', () {
    const other = 'https://feeds.test/b.xml';
    late Map<String, double> speeds;

    setUp(() async {
      speeds = {feed: 1.5, other: 2};
      await handler.dispose();
      player = _FakeAudioPlayer();
      handler = PodcastAudioHandler(
        progressStore: store,
        skipForward: () => const Duration(seconds: 30),
        skipBack: () => const Duration(seconds: 10),
        clock: () => now,
        player: player,
        speedFor: (feedUrl) async => speeds[feedUrl] ?? 1,
      );
    });

    test('each episode plays at the speed of its show', () async {
      await handler.playEpisode(testEpisode(feed, 1));
      expect(player.speed, 1.5);
      await handler.playEpisode(testEpisode(other, 2));
      expect(player.speed, 2);
      await handler.playEpisode(testEpisode('https://feeds.test/c.xml', 3));
      expect(player.speed, 1);
    });

    test('a restored episode shows its speed before it is loaded', () async {
      handler.restoreEpisode(testEpisode(feed, 1));
      await pumpEventQueue();
      expect(handler.currentSnapshot.speed, 1.5);
    });

    test(
      'a failed load goes back to the speed of the episode before',
      () async {
        await handler.playEpisode(testEpisode(feed, 1));
        player.setAudioSourceError = PlayerException(1, 'offline', null);
        await expectLater(
          handler.playEpisode(testEpisode(other, 2)),
          throwsA(isA<PlayerException>()),
        );
        await pumpEventQueue();
        expect(player.speed, 1.5);
      },
    );

    test('a speed picked while the episode loads wins', () async {
      final gate = player.gates['1.mp3'] = Completer<void>();
      final loading = handler.playEpisode(testEpisode(feed, 1));
      await pumpEventQueue();
      await handler.setSpeed(2.5);
      gate.complete();
      await loading;
      expect(player.speed, 2.5);
    });
  });

  test('skip silence and volume boost reach the player', () async {
    final loudness = AndroidLoudnessEnhancer();
    final player = _FakeAudioPlayer();
    final handler = PodcastAudioHandler(
      progressStore: store,
      skipForward: () => const Duration(seconds: 30),
      skipBack: () => const Duration(seconds: 10),
      player: player,
      loudness: loudness,
    );
    addTearDown(handler.dispose);

    expect(handler.supportsAudioEffects, isTrue);
    await handler.setSkipSilence(true);
    expect(player.calls, ['skipSilence:true']);
    await handler.setVolumeBoost(true);
    expect(loudness.enabled, isTrue);
    expect(loudness.targetGain, PodcastAudioHandler.volumeBoostGain);
    await handler.setVolumeBoost(false);
    expect(loudness.enabled, isFalse);
  });

  test('without audio effects, turning them on does nothing', () async {
    expect(handler.supportsAudioEffects, isFalse);
    await handler.setSkipSilence(true);
    await handler.setVolumeBoost(true);
    expect(player.calls, isEmpty);
  });

  test('the default speed survives restore, reload, retry and stop', () async {
    void expectSpeed() {
      expect(player.speed, 1.5);
      expect(handler.currentSnapshot.speed, 1.5);
      expect(handler.playbackState.value.speed, 1.5);
    }

    // As at launch: the setting is applied before anything is loaded.
    await handler.setSpeed(1.5);
    handler.restoreEpisode(testEpisode(feed, 1));
    await pumpEventQueue();
    expectSpeed();
    await handler.play();
    expectSpeed();
    player.emitError(stalePosition: Duration.zero);
    await pumpEventQueue();
    expect(handler.currentSnapshot.failed, isTrue);
    expectSpeed();
    await handler.play();
    expect(handler.currentSnapshot.playing, isTrue);
    expectSpeed();
    await handler.stop();
    await handler.play();
    expectSpeed();

    // Changing it while nothing is loaded reaches the UI and the OS too.
    await handler.stop();
    await handler.setSpeed(2);
    await pumpEventQueue();
    expect(handler.currentSnapshot.speed, 2);
    expect(handler.playbackState.value.speed, 2);
  });

  test('restoring never replaces what the user already chose', () async {
    final gate = player.gates['1.mp3'] = Completer<void>();
    final loading = handler.playEpisode(testEpisode(feed, 1));
    handler.restoreEpisode(testEpisode(feed, 2));
    gate.complete();
    await loading;
    handler.restoreEpisode(testEpisode(feed, 2));
    expect(handler.currentNowPlaying?.episode.title, 'Episode 1');
    expect(handler.currentSnapshot.playing, isTrue);
  });

  test('MINOR-001: failed episode switch stops the player and goes back to the previous episode, paused where it was', () async {
    final ep1 = testEpisode(feed, 1);
    final ep2 = testEpisode(feed, 2);
    await handler.playEpisode(ep1);
    player.tick(const Duration(minutes: 7));
    await pumpEventQueue();
    expect(handler.currentSnapshot.playing, isTrue);

    player.setAudioSourceError = PlayerException(1, 'offline', null);
    await expectLater(
      () => handler.playEpisode(ep2),
      throwsA(isA<PlayerException>()),
    );
    await pumpEventQueue();

    expect(handler.currentNowPlaying?.episode.id, ep1.id);
    expect(handler.mediaItem.value?.id, ep1.id);
    expect(handler.currentSnapshot.playing, isFalse);
    expect(handler.currentSnapshot.processing, PlayerProcessing.idle);
    expect(handler.currentSnapshot.position, const Duration(minutes: 7));
    expect(handler.currentSnapshot.failed, isFalse);
    expect(handler.playbackState.value.playing, isFalse);
    expect(player.calls, contains('stop'));
    expect(store.states[ep1.id]?.position, const Duration(minutes: 7));
    expect(store.states, isNot(contains(ep2.id)));

    // One tap on Play loads it again there.
    player
      ..setAudioSourceError = null
      ..calls.clear();
    await handler.play();
    expect(player.calls, ['setAudioSource', 'play']);
    expect(player.uris.last.toString(), ep1.audioUrl);
    expect(player.position, const Duration(minutes: 7));
    expect(handler.currentSnapshot.playing, isTrue);
  });

  test('a failed first episode leaves nothing in the player', () async {
    player.setAudioSourceError = PlayerException(1, 'offline', null);
    await expectLater(
      () => handler.playEpisode(testEpisode(feed, 1)),
      throwsA(isA<PlayerException>()),
    );
    expect(handler.currentNowPlaying, isNull);
    expect(handler.mediaItem.value, isNull);
    expect(handler.currentSnapshot.playing, isFalse);
    await handler.play();
    expect(player.calls, isNot(contains('play')));
  });

  group('slow loads', () {
    final a = testEpisode(feed, 1);
    final b = testEpisode(feed, 2);
    final c = testEpisode(feed, 3);
    const aPosition = Duration(minutes: 12);
    const bStart = Duration(minutes: 3);
    late Completer<void> gateB;
    late Completer<void> gateC;

    setUp(() async {
      gateB = player.gates['2.mp3'] = Completer<void>();
      gateC = player.gates['3.mp3'] = Completer<void>();
      await handler.playEpisode(a);
      player.tick(aPosition);
      await pumpEventQueue();
    });

    void expectAUntouched() {
      expect(store.states[a.id]?.position, aPosition);
      expect(store.states[a.id]?.duration, const Duration(minutes: 30));
      expect(store.states[a.id]?.played, isFalse);
      expect(store.states, isNot(contains(b.id)));
    }

    test('position ticks while B loads are not saved for A', () async {
      final loading = handler.playEpisode(b, startAt: bStart);
      await pumpEventQueue();
      for (var i = 1; i <= 4; i++) {
        now = now.add(const Duration(seconds: 6));
        player.tick(bStart + Duration(seconds: i));
        await pumpEventQueue();
      }
      expectAUntouched();

      gateB.complete();
      await loading;
      now = now.add(const Duration(seconds: 6));
      player.tick(bStart + const Duration(seconds: 6));
      await pumpEventQueue();
      expect(store.states[a.id]?.position, aPosition);
      expect(store.states[b.id]?.position, bStart + const Duration(seconds: 6));
    });

    test('no other way of saving mixes up the episodes', () async {
      final loading = handler.playEpisode(b, startAt: bStart);
      await pumpEventQueue();
      await handler.saveProgress();
      expectAUntouched();
      await handler.pause();
      expectAUntouched();
      await handler.onTaskRemoved();
      expectAUntouched();
      await handler.seek(const Duration(minutes: 5));
      expectAUntouched();
      player.emitCompleted();
      await pumpEventQueue();
      expectAUntouched();
      await handler.stop();
      expectAUntouched();
      gateB.complete();
      await loading;
      await pumpEventQueue();
      expectAUntouched();
    });

    test('B is shown as loading right away', () async {
      final positions = <Duration>[];
      final sub = handler.position.listen(positions.add);
      final loading = handler.playEpisode(b, startAt: bStart);
      await pumpEventQueue();
      expect(handler.currentNowPlaying?.episode.id, b.id);
      expect(handler.mediaItem.value?.id, b.id);
      expect(handler.currentSnapshot.processing, PlayerProcessing.loading);
      expect(handler.currentSnapshot.playing, isTrue);
      expect(handler.currentSnapshot.position, bStart);
      expect(positions.last, bStart);
      // Stays "playing" so the OS keeps the service in the foreground.
      expect(handler.playbackState.value.playing, isTrue);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.loading,
      );
      gateB.complete();
      await loading;
      expect(handler.currentSnapshot.processing, PlayerProcessing.ready);
      expect(handler.currentSnapshot.playing, isTrue);
      await sub.cancel();
    });

    test('A to B to C: the last tap wins, whatever finishes last', () async {
      final shown = <String?>[];
      final sub = handler.nowPlaying.listen((n) => shown.add(n?.episode.id));
      final loadB = handler.playEpisode(b);
      await pumpEventQueue();
      player.calls.clear();
      final loadC = handler.playEpisode(c);
      await pumpEventQueue();
      // B is aborted, so C does not wait for it.
      expect(player.calls, ['stop', 'setAudioSource']);
      player.calls.clear();
      gateC.complete();
      await loadC;
      expect(player.calls, ['play']);
      gateB.complete();
      await loadB;
      await pumpEventQueue();
      expect(player.calls, ['play']);
      expect(handler.currentNowPlaying?.episode.id, c.id);
      expect(handler.currentSnapshot.playing, isTrue);
      expect(shown, [a.id, b.id, c.id]);
      expectAUntouched();
      await sub.cancel();
    });

    test('a superseded load that fails is silent', () async {
      final loadB = handler.playEpisode(b);
      await pumpEventQueue();
      final loadC = handler.playEpisode(c);
      await pumpEventQueue();
      gateB.completeError(PlayerInterruptedException('Loading interrupted'));
      await loadB;
      expect(handler.currentNowPlaying?.episode.id, c.id);
      expect(handler.currentSnapshot.processing, PlayerProcessing.loading);
      gateC.complete();
      await loadC;
      expect(handler.currentSnapshot.playing, isTrue);
    });

    test('when the last of several loads fails, A is back', () async {
      final loadB = handler.playEpisode(b);
      await pumpEventQueue();
      final loadC = handler.playEpisode(c);
      await pumpEventQueue();
      final failed = expectLater(loadC, throwsA(isA<PlayerException>()));
      gateC.completeError(PlayerException(0, 'offline', null));
      await failed;
      gateB.complete();
      await loadB;
      expect(handler.currentNowPlaying?.episode.id, a.id);
      expect(handler.currentSnapshot.position, aPosition);
      expect(handler.currentSnapshot.playing, isFalse);
    });

    test('pause while loading keeps B paused, play resumes it', () async {
      final loading = handler.playEpisode(b, startAt: bStart);
      await pumpEventQueue();
      await handler.pause();
      expect(handler.currentSnapshot.playing, isFalse);
      gateB.complete();
      player.calls.clear();
      await loading;
      expect(player.calls, isEmpty);
      expect(player.playing, isFalse);
      expect(handler.currentSnapshot.processing, PlayerProcessing.ready);
      await handler.play();
      expect(player.calls, ['play']);
    });

    test('pause then play while loading plays once loaded', () async {
      final loading = handler.playEpisode(b);
      await pumpEventQueue();
      await handler.pause();
      await handler.play();
      expect(handler.currentSnapshot.playing, isTrue);
      player.calls.clear();
      gateB.complete();
      await loading;
      expect(player.calls, ['play']);
    });

    test('a seek while loading is where B starts', () async {
      final loading = handler.playEpisode(b, startAt: bStart);
      await pumpEventQueue();
      await handler.seek(const Duration(minutes: 9));
      gateB.complete();
      await loading;
      expect(player.position, const Duration(minutes: 9));
      expect(handler.currentSnapshot.position, const Duration(minutes: 9));
    });

    test('stop cancels the load', () async {
      final loading = handler.playEpisode(b);
      await pumpEventQueue();
      await handler.stop();
      gateB.complete();
      await loading;
      expect(handler.currentSnapshot.playing, isFalse);
      expect(player.playing, isFalse);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
    });
  });

  group('listening further on another device', () {
    // Everything is real but the audio player, the cloud and the network.
    for (final loaded in [false, true]) {
      test('moves the paused episode (${loaded ? 'loaded' : 'restored'}) and '
          'its chapter, and is not undone by closing the app', () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final db = await openTestDatabase();
        final bus = TableChangeBus();
        final progress = SqfliteProgressStore(db, bus);
        final engine = PodcastAudioHandler(
          progressStore: progress,
          skipForward: () => const Duration(seconds: 30),
          skipBack: () => const Duration(seconds: 10),
          player: _FakeAudioPlayer(),
        );
        final cloud = FakeRemoteSyncStore();
        final container = ProviderContainer.test(
          overrides: [
            appPreferencesProvider.overrideWithValue(
              AppPreferences(InMemoryKeyValueStore()),
            ),
            databaseProvider.overrideWithValue(db),
            tableChangeBusProvider.overrideWithValue(bus),
            playbackEngineProvider.overrideWithValue(engine),
            podcastRepositoryProvider.overrideWithValue(
              FakePodcastRepository()..stale = false,
            ),
            chaptersApiProvider.overrideWithValue(_Chapters()),
            firebaseAvailableProvider.overrideWithValue(true),
            authRepositoryProvider.overrideWithValue(
              FakeAuthRepository(user: const AppUser(uid: 'u1')),
            ),
            remoteSyncStoreProvider.overrideWithValue(cloud),
          ],
        );
        addTearDown(() async {
          container.dispose();
          await pumpEventQueue();
          await engine.dispose();
          await db.close();
        });

        final ep = testEpisode(
          feed,
          1,
        ).copyWith(chaptersUrl: 'https://feeds.test/1.json');
        await db.insert('podcasts', {'feed_url': feed, 'title': 'Show'});
        await db.insert('episodes', {
          ...PodcastMappers.episodeRow(ep),
          'first_seen_at': 0,
        });
        const start = Duration(minutes: 2);
        if (loaded) {
          await engine.playEpisode(ep, startAt: start);
          await engine.pause();
        } else {
          engine.restoreEpisode(ep, position: start);
        }
        container.listen(currentChapterProvider, (_, _) {});
        await pumpEventQueue();
        expect(container.read(currentChapterProvider)?.title, 'Intro');

        final later = DateTime.now().add(const Duration(minutes: 1));
        cloud
          ..put(
            'u1',
            ProgressRecord(
              episodeId: ep.id,
              feedUrl: feed,
              positionMs: 12 * 60000,
              played: false,
              updatedAt: later.millisecondsSinceEpoch,
            ),
          )
          ..put(
            'u1',
            SubscriptionRecord(
              feedUrl: feed,
              title: 'Show',
              subscribed: true,
              updatedAt: later.millisecondsSinceEpoch,
            ),
          );
        final sync = container.read(syncRepositoryProvider);
        await pumpEventQueue();
        await sync.syncNow();
        await pumpEventQueue();

        // Resuming starts a little before the synced 12:00.
        const position = Duration(minutes: 11, seconds: 58);
        expect(engine.currentSnapshot.position, position);
        expect(engine.currentSnapshot.playing, isFalse);
        expect(container.read(currentChapterProvider)?.title, 'Interview');
        expect(await db.query('episode_chapters'), hasLength(1));

        await engine.saveProgress();
        await sync.syncNow();
        expect(cloud.progress('u1', ep.id)!.positionMs, 12 * 60000);
        expect(
          (await progress.load(ep.id))!.position,
          const Duration(minutes: 12),
        );

        // Jumping to a chapter afterwards is a change of its own.
        await engine.seek(const Duration(minutes: 10));
        await sync.syncNow();
        expect(cloud.progress('u1', ep.id)!.positionMs, 10 * 60000);
      });
    }
  });

  test('a paused episode takes over a synced position and is not saved over '
      'it when the app closes', () async {
    final ep = testEpisode(feed, 1);
    await handler.playEpisode(ep, startAt: const Duration(minutes: 10));
    await handler.pause();
    final synced = EpisodeState(
      episodeId: ep.id,
      feedUrl: feed,
      position: const Duration(minutes: 25),
      updatedAt: DateTime.utc(2030),
    );
    store.states[ep.id] = synced;

    await handler.saveProgress();
    expect(store.states[ep.id], same(synced));

    await handler.adoptPosition(ep.id, const Duration(minutes: 25));
    expect(handler.currentSnapshot.position, const Duration(minutes: 25));
    await handler.saveProgress();
    expect(store.states[ep.id], same(synced));

    await handler.adoptPosition('other', Duration.zero);
    expect(handler.currentSnapshot.position, const Duration(minutes: 25));
  });

  test('a synced position does not interrupt playback', () async {
    final ep = testEpisode(feed, 1);
    await handler.playEpisode(ep, startAt: const Duration(minutes: 10));
    player.calls.clear();
    await handler.adoptPosition(ep.id, const Duration(minutes: 25));
    expect(player.calls, isEmpty);
  });

  test(
    'BUG-002: saveProgress does not clobber played=true after completion',
    () async {
      final ep = testEpisode(feed, 1);
      await handler.playEpisode(ep);
      player.emitCompleted();
      await pumpEventQueue();

      expect(store.states[ep.id]?.played, isTrue);
      expect(store.states[ep.id]?.position, Duration.zero);

      await handler.saveProgress();
      expect(store.states[ep.id]?.played, isTrue);
      expect(store.states[ep.id]?.position, Duration.zero);

      // Replaying clears completed guard so future progress saves work.
      await handler.play();
      await handler.seek(const Duration(minutes: 5));
      expect(store.states[ep.id]?.played, isFalse);
      expect(store.states[ep.id]?.position, const Duration(minutes: 5));
    },
  );

  test(
    'BUG-015: upgrades http audioUrl to https and rejects non-http schemes',
    () async {
      final httpEp = Episode(
        id: Episode.idOf(feed, 'http'),
        feedUrl: feed,
        guid: 'http',
        title: 'HTTP Ep',
        description: '',
        audioUrl: 'http://cdn.example.com/ep.mp3',
        duration: const Duration(minutes: 30),
      );
      await handler.playEpisode(httpEp, autoplay: false);
      expect(player.uris.single.toString(), 'https://cdn.example.com/ep.mp3');

      final fileEp = Episode(
        id: Episode.idOf(feed, 'file'),
        feedUrl: feed,
        guid: 'file',
        title: 'File Ep',
        description: '',
        audioUrl: 'file:///data/data/com.example/secret.mp3',
        duration: const Duration(minutes: 30),
      );
      player.calls.clear();
      await expectLater(
        () => handler.playEpisode(fileEp, autoplay: false),
        throwsArgumentError,
      );
      expect(player.calls, isEmpty);
      expect(handler.currentNowPlaying?.episode.id, httpEp.id);
    },
  );

  group('system media controls', () {
    // Android's media card shows a spinner, which can't be tapped, for loading
    // and buffering. It counts both as "not playing", like paused, and skips
    // an update when neither that nor the available actions changed.
    late List<PlaybackState> states;
    late StreamSubscription<PlaybackState> sub;

    setUp(() {
      states = [];
      sub = handler.playbackState.listen(states.add);
    });

    tearDown(() => sub.cancel());

    // audio_service always sets these on Android, so they can't make a
    // difference (AUTO_ENABLED_ACTIONS).
    const always = {
      MediaAction.stop,
      MediaAction.pause,
      MediaAction.play,
      MediaAction.rewind,
      MediaAction.fastForward,
      MediaAction.setRating,
      MediaAction.playPause,
      MediaAction.playFromMediaId,
      MediaAction.playFromSearch,
      MediaAction.skipToQueueItem,
      MediaAction.playFromUri,
      MediaAction.prepare,
      MediaAction.prepareFromMediaId,
      MediaAction.prepareFromSearch,
      MediaAction.prepareFromUri,
      MediaAction.setRepeatMode,
      MediaAction.setShuffleMode,
      MediaAction.setCaptioningEnabled,
    };
    Set<MediaAction> androidActions(PlaybackState s) => s.systemActions.union({
      for (final c in s.controls) c.action,
      ...always,
    });

    bool spins(PlaybackState s) =>
        s.processingState == AudioProcessingState.loading ||
        s.processingState == AudioProcessingState.buffering;

    void expectPlayButton() {
      final last = states.last;
      expect(last.playing, isFalse);
      expect(last.processingState, AudioProcessingState.ready);
      expect(last.controls.map((c) => c.action), contains(MediaAction.play));
      final spinning = states.where(spins);
      expect(spinning, isNotEmpty);
      for (final s in spinning) {
        expect(s.playing, isTrue);
        expect(androidActions(s), isNot(androidActions(last)));
      }
    }

    test('buffering, then an error', () async {
      await handler.playEpisode(testEpisode(feed, 1));
      player.emitBuffering();
      await pumpEventQueue();
      expect(spins(states.last), isTrue);
      player.emitError(stalePosition: Duration.zero);
      await pumpEventQueue();
      expectPlayButton();
      expect(player.playing, isFalse);
    });

    test('goes from loading to playing without a paused moment', () async {
      final gate = player.gates['1.mp3'] = Completer<void>();
      final loading = handler.playEpisode(testEpisode(feed, 1));
      await pumpEventQueue();
      states.clear();
      gate.complete();
      await loading;
      await pumpEventQueue();
      expect(states.where((s) => !s.playing), isEmpty);
      expect(states.last.processingState, AudioProcessingState.ready);
    });

    test('pausing while buffering', () async {
      await handler.playEpisode(testEpisode(feed, 1));
      player.emitBuffering();
      await pumpEventQueue();
      await handler.pause();
      await pumpEventQueue();
      expectPlayButton();
    });

    test('Play on a restored episode that fails to load', () async {
      handler.restoreEpisode(testEpisode(feed, 1));
      player.setAudioSourceError = PlayerException(0, 'offline', null);
      await handler.play();
      await pumpEventQueue();
      expectPlayButton();
    });

    test('pausing while loading, before and after it is loaded', () async {
      final gate = player.gates['1.mp3'] = Completer<void>();
      final loading = handler.playEpisode(testEpisode(feed, 1));
      await pumpEventQueue();
      expect(spins(states.last), isTrue);
      await handler.pause();
      await pumpEventQueue();
      expectPlayButton();
      gate.complete();
      await loading;
      await pumpEventQueue();
      expectPlayButton();
    });
  });

  group('losing the connection', () {
    final ep = testEpisode(feed, 1);
    const reached = Duration(minutes: 12, seconds: 40);
    const stale = Duration(minutes: 11, seconds: 50);

    setUp(() async {
      await handler.playEpisode(ep);
      player.tick(reached);
      await pumpEventQueue();
    });

    test('shows paused with an error and keeps the real position', () async {
      final positions = <Duration>[];
      final sub = handler.position.listen(positions.add);
      player.emitError(stalePosition: stale);
      await pumpEventQueue();

      final s = handler.currentSnapshot;
      expect(s.failed, isTrue);
      expect(s.playing, isFalse);
      expect(s.isBuffering, isFalse);
      expect(s.position, reached);
      expect(positions.toSet(), {reached});
      expect(handler.currentNowPlaying?.episode.id, ep.id);
      expect(handler.playbackState.value.playing, isFalse);
      expect(handler.playbackState.value.updatePosition, reached);
      // Idle would remove the notification.
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.ready,
      );
      expect(player.playing, isFalse);
      expect(store.states[ep.id]?.position, reached);

      // Nor does anything later save the stale position.
      await handler.pause();
      await handler.saveProgress();
      expect(store.states[ep.id]?.position, reached);
      await sub.cancel();
    });

    test('one Play loads it again at that position', () async {
      player
        ..emitError(stalePosition: stale)
        ..calls.clear();
      await pumpEventQueue();
      player.calls.clear();
      await handler.play();
      expect(player.calls, ['setAudioSource', 'play']);
      expect(player.position, reached);
      expect(handler.currentSnapshot.playing, isTrue);
      expect(handler.currentSnapshot.failed, isFalse);
    });

    test('Play while still offline fails again without losing it', () async {
      player.emitError(stalePosition: stale);
      await pumpEventQueue();
      player.setAudioSourceError = PlayerException(0, 'offline', null);
      final failed = <bool>[];
      final sub = handler.snapshots.listen((s) => failed.add(s.failed));
      await handler.play();
      await pumpEventQueue();
      // Cleared while loading, so the UI reports the new failure too.
      expect(failed, containsAllInOrder([true, false, true]));
      expect(handler.currentSnapshot.playing, isFalse);
      expect(handler.currentSnapshot.position, reached);

      player.setAudioSourceError = null;
      await handler.play();
      expect(player.position, reached);
      expect(handler.currentSnapshot.failed, isFalse);
      await sub.cancel();
    });

    test('a seek after the error is where Play starts', () async {
      player.emitError(stalePosition: stale);
      await pumpEventQueue();
      await handler.seekBy(const Duration(seconds: 30));
      expect(
        store.states[ep.id]?.position,
        reached + const Duration(seconds: 30),
      );
      await handler.play();
      expect(player.position, reached + const Duration(seconds: 30));
    });

    test('while paused it is not reported, and Play still works', () async {
      await handler.pause();
      player.emitError(stalePosition: stale);
      await pumpEventQueue();
      expect(handler.currentSnapshot.failed, isFalse);
      expect(handler.currentSnapshot.position, reached);
      await handler.play();
      expect(player.position, reached);
      expect(handler.currentSnapshot.playing, isTrue);
    });

    test('an aborted old load does not fail the new one', () async {
      final gate = player.gates['2.mp3'] = Completer<void>();
      final loading = handler.playEpisode(testEpisode(feed, 2));
      await pumpEventQueue();
      player.emitError(stalePosition: stale);
      await pumpEventQueue();
      expect(handler.currentSnapshot.failed, isFalse);
      expect(handler.currentSnapshot.processing, PlayerProcessing.loading);
      gate.complete();
      await loading;
      expect(handler.currentSnapshot.playing, isTrue);
    });
  });

  test('play, pause, start fresh: resumes just before there (#41)', () async {
    final db = await openTestDatabase();
    final bus = TableChangeBus();
    addTearDown(() async {
      await bus.dispose();
      await db.close();
    });
    final feeds = SqflitePodcastRepository(
      db,
      _OneEpisodeFeed(),
      bus,
      parse: (xml, url) async => const FeedParser().parse(xml, feedUrl: url),
    );
    await feeds.ensurePodcast(const Podcast(feedUrl: feed, title: 'Show'));
    await feeds.refresh(feed);
    final episode = (await feeds.watchEpisodes(feed).first).single.episode;

    // One run of the app: its own player, handler and providers.
    ({_FakeAudioPlayer player, ProviderContainer app}) launch() {
      final player = _FakeAudioPlayer();
      final progress = SqfliteProgressStore(db, bus);
      final engine = PodcastAudioHandler(
        progressStore: progress,
        skipForward: () => const Duration(seconds: 30),
        skipBack: () => const Duration(seconds: 10),
        player: player,
      );
      addTearDown(engine.dispose);
      final app = ProviderContainer.test(
        overrides: [
          playbackEngineProvider.overrideWithValue(engine),
          progressStoreProvider.overrideWithValue(progress),
          podcastRepositoryProvider.overrideWithValue(feeds),
        ],
      );
      return (player: player, app: app);
    }

    final first = launch();
    final controller = first.app.read(playerControllerProvider.notifier);
    await controller.restored;
    await controller.playEpisode(episode.id);
    first.player.tick(const Duration(minutes: 4));
    await controller.toggle();
    await pumpEventQueue();

    final second = launch();
    final again = second.app.read(playerControllerProvider.notifier);
    await again.restored;
    const resumed = Duration(minutes: 3, seconds: 58);
    final engine = second.app.read(playbackEngineProvider);
    expect(engine.currentNowPlaying?.episode.id, episode.id);
    expect(engine.currentSnapshot.position, resumed);
    await again.toggle();
    expect(second.player.position, resumed);
    expect(second.player.playing, isTrue);
  });

  group('downloaded episodes (#8)', () {
    late PodcastAudioHandler local;
    final resolved = <String, String?>{};

    setUp(() {
      local = PodcastAudioHandler(
        progressStore: store,
        skipForward: () => const Duration(seconds: 30),
        skipBack: () => const Duration(seconds: 10),
        localFiles: (id) async => resolved[id],
        clock: () => DateTime.utc(2026, 1, 1),
        player: player,
      );
    });

    // The shared fake player is disposed by the outer handler's tearDown.
    tearDown(resolved.clear);

    test('plays the local file instead of the remote URL', () async {
      final ep = testEpisode(feed, 1);
      resolved[ep.id] = '/data/episodes/one.mp3';
      await local.playEpisode(ep, autoplay: false);
      expect(player.uris.single, Uri.file('/data/episodes/one.mp3'));
    });

    test('falls back to streaming when the local file will not open', () async {
      final ep = testEpisode(feed, 3);
      resolved[ep.id] = '/data/episodes/broken.mp3';
      player.failFileSources = true;
      await local.playEpisode(ep, autoplay: false);
      expect(player.uris.last.toString(), ep.audioUrl);
      expect(local.currentNowPlaying?.episode.id, ep.id);
    });

    test('a restored download plays offline from its file', () async {
      final ep = testEpisode(feed, 1);
      resolved[ep.id] = '/data/episodes/one.mp3';
      local.restoreEpisode(ep, position: const Duration(minutes: 8));
      await local.play();
      expect(player.uris.single, Uri.file('/data/episodes/one.mp3'));
      expect(player.position, const Duration(minutes: 8));
      expect(local.currentSnapshot.playing, isTrue);
    });

    test('streams when no local file exists', () async {
      final ep = testEpisode(feed, 2);
      await local.playEpisode(ep, autoplay: false);
      expect(player.uris.single.toString(), ep.audioUrl);
    });

    test('plays a download even when the remote URL is unusable', () async {
      final ep = Episode(
        id: Episode.idOf(feed, 'x'),
        feedUrl: feed,
        title: 'Offline',
        audioUrl: 'http://insecure.example.com/x.mp3',
      );
      resolved[ep.id] = '/data/episodes/x.mp3';
      await local.playEpisode(ep, autoplay: false);
      expect(player.uris.single, Uri.file('/data/episodes/x.mp3'));
    });
  });

  group('Sleep timer', () {
    final first = testEpisode(feed, 1);
    final second = testEpisode(feed, 2);

    void sleepTest(String name, Future<void> Function(_Sleeper s) body) {
      testWidgets(name, (tester) async {
        final s = _Sleeper(tester);
        s.queue.seed([second]);
        s.handler.sleepTimer.listen((t) => s.timer = t);
        await s.run(s.handler.playEpisode(first));
        await tester.pump();
        await body(s);
        s.handler.cancelSleepTimer();
        await tester.pump();
        unawaited(s.handler.dispose());
        await tester.pump();
      });
    }

    sleepTest('fades out, pauses in the background and restores the volume', (
      s,
    ) async {
      s.tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
      addTearDown(
        () => s.tester.binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.resumed),
      );
      s.handler.setSleepTimer(const Duration(minutes: 5));
      await s.wait(const Duration(minutes: 4, seconds: 50));
      expect(s.player.volumes, isEmpty);
      expect(s.playing, isTrue);

      await s.wait(const Duration(seconds: 9));
      expect(s.playing, isTrue);
      final faded = [...s.player.volumes];
      expect(faded.length, greaterThan(80));
      expect(faded, faded.toList()..sort((a, b) => b.compareTo(a)));
      expect(faded.last, lessThan(0.25));

      s.player.tick(const Duration(minutes: 12));
      await s.wait(const Duration(seconds: 1));
      expect(s.playing, isFalse);
      expect(s.volume, 1);
      expect(s.timer, isNull);
      expect(s.store.states[first.id]?.position, const Duration(minutes: 12));
    });

    sleepTest('playing again after it ended keeps playing', (s) async {
      s.handler.setSleepTimer(const Duration(minutes: 5));
      await s.wait(const Duration(minutes: 5));
      expect(s.playing, isFalse);
      await s.run(s.handler.play());
      await s.wait(const Duration(minutes: 10));
      expect(s.playing, isTrue);
    });

    sleepTest('extending or cancelling during the fade restores the volume', (
      s,
    ) async {
      s.handler.setSleepTimer(const Duration(minutes: 5));
      await s.wait(const Duration(minutes: 4, seconds: 55));
      expect(s.volume, lessThan(1));
      s.handler.extendSleepTimer(const Duration(minutes: 5));
      expect(s.volume, 1);
      await s.wait(const Duration(minutes: 5));
      expect(s.playing, isTrue);

      await s.wait(const Duration(seconds: 1));
      expect(s.volume, lessThan(1));
      s.handler.cancelSleepTimer();
      expect(s.volume, 1);
      await s.wait(const Duration(minutes: 5));
      expect(s.playing, isTrue);
    });

    sleepTest('a timed timer runs on through auto-advance', (s) async {
      s.handler.setSleepTimer(const Duration(minutes: 5));
      await s.wait(const Duration(minutes: 2));
      await s.finishEpisode();
      expect(s.episodeId, second.id);
      expect(s.playing, isTrue);
      expect(s.timer?.remaining, const Duration(minutes: 3));

      await s.wait(const Duration(minutes: 3));
      expect(s.episodeId, second.id);
      expect(s.playing, isFalse);
    });

    sleepTest('an episode that ends during the fade is the last', (s) async {
      s.handler.setSleepTimer(const Duration(minutes: 5));
      await s.wait(const Duration(minutes: 4, seconds: 55));
      await s.finishEpisode();
      expect(s.episodeId, first.id);
      expect(s.playing, isFalse);
      expect(s.queue.ids, [second.id]);
      expect(s.timer, isNull);
      expect(s.volume, 1);
    });

    sleepTest('ending while the next episode loads leaves it paused', (
      s,
    ) async {
      final gate = s.player.gates['2.mp3'] = Completer<void>();
      s.handler.setSleepTimer(const Duration(minutes: 5));
      await s.finishEpisode();
      expect(s.episodeId, second.id);
      expect(s.playing, isTrue);
      await s.wait(const Duration(minutes: 5));
      expect(s.playing, isFalse);
      gate.complete();
      await s.wait(const Duration(seconds: 1));
      expect(s.episodeId, second.id);
      expect(s.playing, isFalse);
    });

    sleepTest('end of episode stops auto-advance once', (s) async {
      s.handler.sleepAtEndOfEpisode();
      await s.wait(const Duration(hours: 1));
      expect(s.timer, const SleepTimer.endOfEpisode());
      expect(s.playing, isTrue);
      await s.finishEpisode();
      expect(s.episodeId, first.id);
      expect(s.playing, isFalse);
      expect(s.queue.ids, [second.id]);
      expect(s.store.states[first.id]?.played, isTrue);
      expect(s.timer, isNull);

      s.player._state = ProcessingState.ready;
      await s.run(s.handler.play());
      await s.finishEpisode();
      expect(s.episodeId, second.id);
    });

    sleepTest('end of episode also ends without continuous playback', (
      s,
    ) async {
      s
        ..continuous = false
        ..handler.sleepAtEndOfEpisode();
      await s.finishEpisode();
      expect(s.playing, isFalse);
      expect(s.timer, isNull);
    });

    sleepTest('a timer that ran out while paused and frozen is dropped', (
      s,
    ) async {
      s.handler.setSleepTimer(const Duration(minutes: 5));
      await s.run(s.handler.pause());
      s.frozen = const Duration(hours: 8);
      await s.run(s.handler.play());
      await s.wait(const Duration(minutes: 1));
      expect(s.playing, isTrue);
      expect(s.timer, isNull);
      expect(s.volume, 1);
    });

    sleepTest('playback interrupted by a call does not resume after the end', (
      s,
    ) async {
      s.handler.setSleepTimer(const Duration(minutes: 5));
      // just_audio pauses and resumes by itself.
      await s.run(s.player.pause());
      await s.wait(const Duration(minutes: 6));
      await s.run(s.player.play());
      await s.wait(const Duration(seconds: 1));
      expect(s.playing, isFalse);

      await s.run(s.handler.play());
      await s.wait(const Duration(seconds: 1));
      expect(s.playing, isTrue);
    });

    sleepTest('stopping playback turns it off', (s) async {
      s.handler.sleepAtEndOfEpisode();
      await s.wait(const Duration(seconds: 1));
      expect(s.timer, isNotNull);
      unawaited(s.handler.stop());
      await s.wait(const Duration(seconds: 1));
      expect(s.timer, isNull);
    });
  });

  group('Up next', () {
    late FakeQueueRepository queue;
    var continuous = true;

    /// Episode ids whose local-file lookup waits.
    final lookups = <String, Completer<void>>{};

    final first = testEpisode(feed, 1);
    final second = testEpisode(feed, 2);
    final third = testEpisode(feed, 3);

    setUp(() async {
      await handler.dispose();
      player = _FakeAudioPlayer();
      queue = FakeQueueRepository();
      continuous = true;
      lookups.clear();
      handler = PodcastAudioHandler(
        progressStore: store,
        skipForward: () => const Duration(seconds: 30),
        skipBack: () => const Duration(seconds: 10),
        clock: () => now,
        player: player,
        queue: queue,
        localFiles: (id) async {
          await lookups[id]?.future;
          return null;
        },
        continuousPlayback: () => continuous,
      );
    });

    Future<void> finish() async {
      player.emitCompleted();
      await pumpEventQueue();
    }

    bool hasNextControl() => handler.playbackState.value.controls.any(
      (c) => c.action == MediaAction.skipToNext,
    );

    test('a finished episode is followed by the first queued one', () async {
      queue.seed([second, third]);
      await handler.playEpisode(first);
      await finish();

      expect(handler.currentNowPlaying?.episode.id, second.id);
      expect(handler.currentSnapshot.playing, isTrue);
      expect(queue.ids, [third.id]);
      expect(store.states[first.id]?.played, isTrue);
    });

    test('nothing follows with continuous playback off', () async {
      continuous = false;
      queue.seed([second]);
      await handler.playEpisode(first);
      await finish();

      expect(handler.currentNowPlaying?.episode.id, first.id);
      expect(handler.currentSnapshot.playing, isFalse);
      expect(queue.ids, [second.id]);
    });

    test('an empty queue stops at the end', () async {
      await handler.playEpisode(first);
      await finish();

      expect(handler.currentNowPlaying?.episode.id, first.id);
      expect(player.calls, contains('seek:0:00:00.000000'));
    });

    test(
      'a next episode that cannot load is held, queued and retried',
      () async {
        queue.seed([second, third]);
        await handler.playEpisode(first);
        player.setAudioSourceError = PlayerException(2, 'offline', null);
        await finish();

        expect(handler.currentNowPlaying?.episode.id, second.id);
        expect(handler.currentSnapshot.failed, isTrue);
        expect(handler.currentSnapshot.playing, isFalse);
        expect(queue.ids, [second.id, third.id]);
        expect(
          handler.playbackState.value.processingState,
          AudioProcessingState.ready,
        );

        player.setAudioSourceError = null;
        await handler.play();
        await pumpEventQueue();

        expect(handler.currentSnapshot.playing, isTrue);
        expect(queue.ids, [third.id]);
      },
    );

    test('skipping a held episode that never played drops it', () async {
      queue.seed([second, third]);
      await handler.playEpisode(first);
      player.setAudioSourceError = PlayerException(2, 'offline', null);
      await finish();
      player.setAudioSourceError = null;

      await handler.skipToNext();
      await pumpEventQueue();

      expect(handler.currentNowPlaying?.episode.id, third.id);
      expect(queue.ids, isEmpty);
    });

    test('an episode whose audio can never play is skipped', () async {
      final bad = second.copyWith(audioUrl: 'ftp://cdn.test/2.mp3');
      queue.seed([bad, third]);
      await handler.playEpisode(first);
      await finish();

      expect(handler.currentNowPlaying?.episode.id, third.id);
      expect(queue.ids, isEmpty);
    });

    test('skip next shows only with something queued', () async {
      await handler.playEpisode(first);
      expect(hasNextControl(), isFalse);

      await queue.addLast(second.id);
      queue.seed([third]);
      await pumpEventQueue();
      expect(hasNextControl(), isTrue);

      await queue.clear();
      await pumpEventQueue();
      expect(hasNextControl(), isFalse);
    });

    test('skip next plays the queued episode where it was', () async {
      queue.seed([second]);
      await handler.playEpisode(first);
      player.tick(const Duration(minutes: 4));
      await handler.skipToNext();
      await pumpEventQueue();

      expect(handler.currentNowPlaying?.episode.id, second.id);
      expect(store.states[first.id]?.position, const Duration(minutes: 4));
      expect(queue.ids, isEmpty);
    });

    test('playing a queued episode takes it off the queue', () async {
      queue.seed([second, third]);
      await handler.playEpisode(third);
      await pumpEventQueue();

      expect(queue.ids, [second.id]);
    });

    test('the system queue lists the loaded episode, then up next', () async {
      queue.seed([second, third]);
      await handler.playEpisode(first);
      await pumpEventQueue();

      expect(
        [for (final i in handler.queue.value) i.id],
        [first.id, second.id, third.id],
      );

      await handler.skipToQueueItem(2);
      await pumpEventQueue();
      expect(handler.currentNowPlaying?.episode.id, third.id);
    });

    test(
      'resuming a queued episode from elsewhere continues after it',
      () async {
        queue.seed([third, second]);
        await handler.playEpisode(first);
        // As Home's Continue listening does.
        await handler.playEpisode(second, startAt: const Duration(minutes: 7));
        await pumpEventQueue();
        expect(queue.ids, [third.id]);
        expect(store.states[second.id]?.position, const Duration(minutes: 7));

        await finish();
        expect(handler.currentNowPlaying?.episode.id, third.id);
        expect(queue.ids, isEmpty);
      },
    );

    test('a next episode paused while loading keeps its place', () async {
      queue.seed([second]);
      await handler.playEpisode(first);
      final gate = player.gates['2.mp3'] = Completer<void>();
      await finish();
      await handler.pause();
      now = now.add(const Duration(seconds: 1));
      gate.complete();
      await pumpEventQueue();

      expect(handler.currentSnapshot.playing, isFalse);
      expect(queue.ids, isEmpty);
      // What restore on launch and the history read.
      expect(store.states[second.id]?.lastPlayedAt, now);
      expect(store.states[second.id]?.played, isFalse);
    });

    test('an episode chosen just before the end is not replaced', () async {
      queue.seed([second]);
      await handler.playEpisode(first);
      final gate = lookups[third.id] = Completer<void>();
      final chosen = handler.playEpisode(third);
      await finish();
      gate.complete();
      await chosen;
      await pumpEventQueue();

      expect(handler.currentNowPlaying?.episode.id, third.id);
      expect(handler.currentSnapshot.playing, isTrue);
      expect(queue.ids, [second.id]);
      expect(store.states[first.id]?.played, isTrue);
    });

    test('a refused episode does not stop later auto-advance', () async {
      queue.seed([third]);
      await handler.playEpisode(first);
      final bad = second.copyWith(audioUrl: 'ftp://cdn.test/2.mp3');
      await expectLater(handler.playEpisode(bad), throwsArgumentError);
      await finish();

      expect(handler.currentNowPlaying?.episode.id, third.id);
    });

    test('an episode chosen while skip next works wins', () async {
      queue.seed([second, third]);
      await handler.playEpisode(first);
      await pumpEventQueue();
      final gate = queue.removeGate = Completer<void>();
      final skipping = handler.skipToNext();
      await handler.playEpisode(third);
      queue.removeGate = null;
      gate.complete();
      await skipping;
      await pumpEventQueue();

      expect(handler.currentNowPlaying?.episode.id, third.id);
      expect(queue.ids, [second.id]);
    });

    test('the loaded episode queued again does not replay', () async {
      await handler.playEpisode(first);
      queue.seed([first, second]);
      await pumpEventQueue();
      expect(queue.ids, [second.id]);
    });

    test('a finished episode leaves the queue', () async {
      // Held, so queueing it again is left alone until it finishes.
      await handler.playEpisode(first);
      continuous = false;
      final gate = queue.removeGate = Completer<void>();
      queue.seed([first]);
      await finish();
      queue.removeGate = null;
      gate.complete();
      await pumpEventQueue();
      expect(queue.ids, isEmpty);
    });

    Future<Completer<void>> finishSlowly() async {
      queue.seed([second]);
      await handler.playEpisode(first);
      await pumpEventQueue();
      final gate = queue.removeGate = Completer<void>();
      await finish();
      return gate;
    }

    Future<void> release(Completer<void> gate) async {
      queue.removeGate = null;
      gate.complete();
      await pumpEventQueue();
    }

    test('a pause while the end is handled stops auto-advance', () async {
      final gate = await finishSlowly();
      await handler.pause();
      await release(gate);

      expect(handler.currentNowPlaying?.episode.id, first.id);
      expect(handler.currentSnapshot.playing, isFalse);
      expect(queue.ids, [second.id]);
    });

    test('a seek back while the end is handled is kept', () async {
      final gate = await finishSlowly();
      await handler.seek(const Duration(minutes: 5));
      await release(gate);

      expect(handler.currentNowPlaying?.episode.id, first.id);
      expect(player.position, const Duration(minutes: 5));
      expect(handler.currentSnapshot.playing, isTrue);
      expect(queue.ids, [second.id]);
    });

    test('pause then play while the end is handled restarts (#56)', () async {
      final gate = await finishSlowly();
      player.tick(const Duration(minutes: 30));
      await handler.pause();
      await handler.play();
      await release(gate);

      expect(handler.currentNowPlaying?.episode.id, first.id);
      expect(player.position, Duration.zero);
      expect(handler.currentSnapshot.playing, isTrue);
      expect(queue.ids, [second.id]);
    });

    test('play alone while the end is handled still advances', () async {
      final gate = await finishSlowly();
      await handler.play();
      await release(gate);

      expect(handler.currentNowPlaying?.episode.id, second.id);
      expect(handler.currentSnapshot.playing, isTrue);
      expect(queue.ids, isEmpty);
    });

    test('play alone at the end of the last episode ends paused', () async {
      await handler.playEpisode(first);
      player.tick(const Duration(minutes: 30));
      player.emitCompleted();
      final gate = queue.removeGate = Completer<void>();
      await pumpEventQueue();
      await handler.play();
      await release(gate);

      expect(player.position, Duration.zero);
      expect(handler.currentSnapshot.playing, isFalse);
    });

    test('play after a seek back while the end is handled keeps it', () async {
      final gate = await finishSlowly();
      await handler.pause();
      await handler.seek(const Duration(minutes: 5));
      await handler.play();
      await release(gate);

      expect(player.position, const Duration(minutes: 5));
      expect(handler.currentSnapshot.playing, isTrue);
    });

    test('a pause while the next one is looked up keeps the end', () async {
      queue.seed([second]);
      await handler.playEpisode(first);
      final gate = lookups[second.id] = Completer<void>();
      await finish();
      await handler.pause();
      gate.complete();
      await pumpEventQueue();

      expect(handler.currentNowPlaying?.episode.id, first.id);
      expect(handler.currentSnapshot.playing, isFalse);
      expect(queue.ids, [second.id]);
    });

    test('only unplayable episodes queued still ends paused', () async {
      queue.seed([second.copyWith(audioUrl: 'ftp://cdn.test/2.mp3')]);
      await handler.playEpisode(first);
      await finish();

      expect(handler.currentNowPlaying?.episode.id, first.id);
      expect(handler.currentSnapshot.playing, isFalse);
      expect(player.position, Duration.zero);
      expect(queue.ids, isEmpty);
    });
  });
}

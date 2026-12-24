import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:pod_cast_app/features/player/data/podcast_audio_handler.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';

class _FakeAudioPlayer implements AudioPlayer {
  final _events = StreamController<PlaybackEvent>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _speed = StreamController<double>.broadcast();
  final _duration = StreamController<Duration?>.broadcast();
  final _processing = StreamController<ProcessingState>.broadcast();
  final _position = StreamController<Duration>.broadcast();

  final calls = <String>[];
  final uris = <Uri>[];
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
  Future<void> setSkipSilenceEnabled(bool enabled) async {}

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

  test('BUG-001: failed setAudioSource does not poison state, breaks retry, or wipe saved position', () async {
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

    expect(handler.currentNowPlaying, isNull);
    expect(handler.mediaItem.value, isNull);

    await handler.saveProgress();
    expect(store.states[ep.id]?.position, const Duration(minutes: 42));

    player
      ..setAudioSourceError = null
      ..calls.clear();
    final ok = await container
        .read(playerControllerProvider.notifier)
        .tryToggleEpisode(ep.id);
    expect(ok, isTrue);
    expect(player.calls, ['setAudioSource', 'play']);
    expect(handler.currentNowPlaying?.episode.id, ep.id);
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
      final loadC = handler.playEpisode(c);
      await pumpEventQueue();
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
      expect(player.calls, isNot(contains('stop')));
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
}

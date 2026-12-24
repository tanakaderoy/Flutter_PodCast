import 'dart:async';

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

  setUp(() {
    player = _FakeAudioPlayer();
    store = FakeProgressStore();
    handler = PodcastAudioHandler(
      progressStore: store,
      skipForward: () => const Duration(seconds: 30),
      skipBack: () => const Duration(seconds: 10),
      clock: () => DateTime.utc(2026, 1, 1),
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

  test('MINOR-001: failed episode switch stops player and resets playing snapshot to idle', () async {
    final ep1 = testEpisode(feed, 1);
    final ep2 = testEpisode(feed, 2);
    await handler.playEpisode(ep1);
    await pumpEventQueue();
    expect(handler.currentSnapshot.playing, isTrue);

    player.setAudioSourceError = PlayerException(1, 'offline', null);
    await expectLater(
      () => handler.playEpisode(ep2),
      throwsA(isA<PlayerException>()),
    );
    await pumpEventQueue();

    expect(handler.currentNowPlaying, isNull);
    expect(handler.mediaItem.value, isNull);
    expect(handler.currentSnapshot.playing, isFalse);
    expect(handler.currentSnapshot.processing, PlayerProcessing.idle);
    expect(handler.playbackState.value.playing, isFalse);
    expect(player.calls, contains('stop'));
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

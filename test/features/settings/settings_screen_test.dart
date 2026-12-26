import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/account/data/auth_providers.dart';
import 'package:pod_cast_app/features/account/domain/auth_repository.dart';
import 'package:pod_cast_app/features/account/presentation/account_screen.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/player/data/podcast_audio_handler.dart';
import 'package:pod_cast_app/features/settings/data/settings_providers.dart';
import 'package:pod_cast_app/features/settings/presentation/about_section.dart';
import 'package:pod_cast_app/features/settings/presentation/format_playback_speed.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_screen.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

class _SeekRecordingPlayer implements AudioPlayer {
  Duration _pos = const Duration(seconds: 60);
  final _dur = const Duration(minutes: 30);
  final seeks = <Duration>[];
  final _events = StreamController<PlaybackEvent>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _speed = StreamController<double>.broadcast();
  final _duration = StreamController<Duration?>.broadcast();
  final _processing = StreamController<ProcessingState>.broadcast();
  final _position = StreamController<Duration>.broadcast();

  @override
  bool get playing => false;
  @override
  Duration get position => _pos;
  @override
  Duration get bufferedPosition => _pos;
  @override
  Duration? get duration => _dur;
  @override
  double get speed => 1.0;
  @override
  ProcessingState get processingState => ProcessingState.ready;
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

  @override
  Future<Duration?> setAudioSource(
    AudioSource source, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    _pos = initialPosition ?? Duration.zero;
    return _dur;
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    final target = position ?? Duration.zero;
    seeks.add(target);
    _pos = target;
  }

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

/// Completed downloads of [bytes] each; the first [played] are marked played.
(FakeDownloadRepository, FakeDownloadFiles) _downloads(
  int count, {
  int played = 0,
  int bytes = 1000 * 1000,
}) {
  final repo = FakeDownloadRepository();
  final files = FakeDownloadFiles();
  for (var i = 0; i < count; i++) {
    repo.rows['e$i'] = DownloadInfo(
      episodeId: 'e$i',
      status: DownloadStatus.complete,
      relativePath: 'episodes/e$i.mp3',
      bytesDone: bytes,
      updatedAt: DateTime.utc(2026),
    );
    files.sizes['/files/episodes/e$i.mp3'] = bytes;
    if (i < played) repo.played.add('e$i');
  }
  return (repo, files);
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  test('formatPlaybackSpeed', () {
    expect(formatPlaybackSpeed(1.0), '1.0');
    expect(formatPlaybackSpeed(1.2), '1.2');
    expect(formatPlaybackSpeed(1.25), '1.25');
  });

  testWidgets('account card shows signed-out prompt and signed-in user', (
    tester,
  ) async {
    await pumpApp(
      tester,
      initialLocation: '/settings',
      overrides: [
        wallpaperColorsSupportedProvider.overrideWith((_) async => false),
      ],
    );
    await settle(tester);

    expect(find.text('Sign in to sync'), findsOneWidget);
    await tester.tap(find.text('Sign in to sync'));
    await settle(tester);
    expect(find.byType(AccountScreen), findsOneWidget);

    await pumpApp(
      tester,
      initialLocation: '/settings',
      overrides: [
        wallpaperColorsSupportedProvider.overrideWith((_) async => false),
        authRepositoryProvider.overrideWithValue(
          FakeAuthRepository(
            user: const AppUser(
              uid: 'u1',
              displayName: 'Ada Lovelace',
              email: 'ada@example.com',
            ),
          ),
        ),
      ],
    );
    await settle(tester);
    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(find.text('ada@example.com'), findsOneWidget);
  });

  testWidgets(
    'theme mode updates MaterialApp and wallpaper toggle respects support',
    (tester) async {
      final store = InMemoryKeyValueStore(onboardingDone: true);
      await pumpApp(
        tester,
        initialLocation: '/settings',
        store: store,
        overrides: [
          wallpaperColorsSupportedProvider.overrideWith((_) async => false),
        ],
      );
      await settle(tester);

      expect(find.text('Use wallpaper colors'), findsNothing);
      await tester.tap(find.text('Dark'));
      await settle(tester);

      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.themeMode, ThemeMode.dark);
      expect(store.getString('theme_mode'), 'dark');

      await pumpApp(
        tester,
        initialLocation: '/settings',
        store: store,
        overrides: [
          wallpaperColorsSupportedProvider.overrideWith((_) async => true),
        ],
      );
      await settle(tester);

      expect(find.text('Use wallpaper colors'), findsOneWidget);
      await tester.tap(find.text('Use wallpaper colors'));
      await settle(tester);
      expect(store.getBool('use_wallpaper_colors'), isTrue);
    },
  );

  testWidgets(
    'skip sheets update playbackSettingsProvider and PodcastAudioHandler',
    (tester) async {
      final store = InMemoryKeyValueStore(onboardingDone: true);
      final prefs = AppPreferences(store);
      final player = _SeekRecordingPlayer();
      final handler = PodcastAudioHandler(
        progressStore: FakeProgressStore(),
        skipForward: () => Duration(seconds: prefs.skipForwardSeconds),
        skipBack: () => Duration(seconds: prefs.skipBackSeconds),
        player: player,
      );
      addTearDown(handler.dispose);

      final c = await pumpApp(
        tester,
        initialLocation: '/settings',
        store: store,
        overrides: [
          wallpaperColorsSupportedProvider.overrideWith((_) async => false),
        ],
      );
      await settle(tester);

      await _scrollTo(tester, find.text('Skip back'));
      await tester.tap(find.text('Skip back'));
      await settle(tester);
      await tester.tap(find.text('30 seconds'));
      await settle(tester);
      expect(c.read(playbackSettingsProvider).skipBackSeconds, 30);
      expect(store.getInt('skip_back_seconds'), 30);

      await _scrollTo(tester, find.text('Skip forward'));
      await tester.tap(find.text('Skip forward'));
      await settle(tester);
      await tester.tap(find.text('45 seconds'));
      await settle(tester);
      expect(c.read(playbackSettingsProvider).skipForwardSeconds, 45);
      expect(store.getInt('skip_forward_seconds'), 45);

      // Skipping needs an episode in the player.
      await handler.playEpisode(
        testEpisode('https://feeds.test/1.xml', 1),
        startAt: const Duration(minutes: 1),
        autoplay: false,
      );
      await handler.fastForward();
      expect(player.seeks.last, const Duration(seconds: 105));
      await handler.rewind();
      expect(player.seeks.last, const Duration(seconds: 75));
    },
  );

  for (final fails in [false, true]) {
    test('a refresh switches the skip controls off and on again'
        '${fails ? ', even if sending fails' : ''}', () async {
      var sent = 0;
      final handler = PodcastAudioHandler(
        progressStore: FakeProgressStore(),
        skipForward: () => const Duration(seconds: 30),
        skipBack: () => const Duration(seconds: 10),
        sendSkipIntervals: () async {
          sent++;
          if (fails) throw StateError('no platform');
        },
        player: _SeekRecordingPlayer(),
      );
      addTearDown(handler.dispose);
      handler.refreshControls();
      await pumpEventQueue();

      final published = <List<MediaAction>>[];
      final sub = handler.playbackState
          .skip(1)
          .listen((s) => published.add([for (final c in s.controls) c.action]));
      addTearDown(sub.cancel);
      handler.refreshControls();
      await pumpEventQueue();

      expect(sent, 2);
      expect(published, [
        [MediaAction.play],
        [MediaAction.rewind, MediaAction.play, MediaAction.fastForward],
      ]);
    });
  }

  testWidgets('notification skip labels follow the chosen intervals', (
    tester,
  ) async {
    final prefs = AppPreferences(InMemoryKeyValueStore(onboardingDone: true));
    final handler = PodcastAudioHandler(
      progressStore: FakeProgressStore(),
      skipForward: () => Duration(seconds: prefs.skipForwardSeconds),
      skipBack: () => Duration(seconds: prefs.skipBackSeconds),
      skipForwardLabel: (s) => 'forward $s',
      skipBackLabel: (s) => 'back $s',
      player: _SeekRecordingPlayer(),
    );
    addTearDown(handler.dispose);
    List<String> labels() => [
      for (final c in handler.playbackState.value.controls) c.label,
    ];

    handler.refreshControls();
    expect(labels(), ['back 10', 'Play', 'forward 30']);

    await prefs.setSkipBackSeconds(15);
    await prefs.setSkipForwardSeconds(45);
    handler.refreshControls();
    expect(labels(), ['back 15', 'Play', 'forward 45']);

    // The app asks for that refresh when a setting changes.
    final engine = FakePlaybackEngine();
    final c = await pumpApp(tester, engine: engine);
    await settle(tester);
    expect(engine.calls, isNot(contains('refreshControls')));
    await c.read(playbackSettingsProvider.notifier).setSkipForwardSeconds(60);
    await tester.pump();
    expect(engine.calls, contains('refreshControls'));
  });

  testWidgets(
    'MiniPlayer and NowPlayingScreen react to skip interval changes',
    (tester) async {
      final engine = FakePlaybackEngine();
      final c = await pumpApp(tester, engine: engine);
      await engine.playEpisode(testEpisode('https://feeds.test/1.xml', 1));
      await settle(tester);

      expect(find.byTooltip('Skip forward 30 seconds'), findsOneWidget);

      await c.read(playbackSettingsProvider.notifier).setSkipForwardSeconds(45);
      await c.read(playbackSettingsProvider.notifier).setSkipBackSeconds(15);
      await tester.pump();
      expect(find.byTooltip('Skip forward 45 seconds'), findsOneWidget);

      // Expand panel to verify NowPlayingScreen transport tooltips too.
      await tester.tap(find.text('Episode 1'));
      await settle(tester);
      expect(find.byTooltip('Skip back 15 seconds'), findsOneWidget);
      expect(find.byTooltip('Skip forward 45 seconds'), findsWidgets);
    },
  );

  testWidgets('the continuous playback switch persists', (tester) async {
    final store = InMemoryKeyValueStore(onboardingDone: true);
    final c = await pumpApp(
      tester,
      initialLocation: '/settings',
      store: store,
      overrides: [
        wallpaperColorsSupportedProvider.overrideWith((_) async => false),
      ],
    );
    await settle(tester);

    await _scrollTo(tester, find.text('Continuous playback'));
    await tester.tap(find.text('Continuous playback'));
    await settle(tester);

    expect(c.read(playbackSettingsProvider).continuousPlayback, isFalse);
    expect(store.getBool('continuous_playback'), isFalse);
  });

  testWidgets('default speed sheet presets and slider clamping', (
    tester,
  ) async {
    final store = InMemoryKeyValueStore(onboardingDone: true);
    final c = await pumpApp(
      tester,
      initialLocation: '/settings',
      store: store,
      overrides: [
        wallpaperColorsSupportedProvider.overrideWith((_) async => false),
      ],
    );
    await settle(tester);

    await _scrollTo(tester, find.text('Default speed'));
    await tester.tap(find.text('Default speed'));
    await settle(tester);

    await tester.tap(find.widgetWithText(ChoiceChip, '1.5×'));
    await settle(tester);
    expect(c.read(playbackSettingsProvider).playbackSpeed, 1.5);
    expect(store.getDouble('playback_speed'), 1.5);

    await tester.tap(find.text('Reset'));
    await settle(tester);
    expect(c.read(playbackSettingsProvider).playbackSpeed, 1.0);

    await tester.tap(find.text('Done'));
    await settle(tester);

    await c.read(playbackSettingsProvider.notifier).setPlaybackSpeed(9.0);
    expect(c.read(playbackSettingsProvider).playbackSpeed, kMaxPlaybackSpeed);
    await c.read(playbackSettingsProvider.notifier).setPlaybackSpeed(0.1);
    expect(c.read(playbackSettingsProvider).playbackSpeed, kMinPlaybackSpeed);

    // Back with the Up next queue (#7).
    expect(find.text('Continue playing'), findsNothing);
  });

  testWidgets('wi-fi, reduce animations, and haptics persist and apply', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: false);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    addTearDown(() => AppHaptics.enabled = true);

    final store = InMemoryKeyValueStore(onboardingDone: true);
    final engine = FakeDownloadEngine();
    final c = await pumpApp(
      tester,
      initialLocation: '/settings',
      store: store,
      downloadEngine: engine,
      overrides: [
        wallpaperColorsSupportedProvider.overrideWith((_) async => false),
      ],
    );
    await settle(tester);

    await _scrollTo(tester, find.text('Download on Wi-Fi only'));
    await tester.tap(find.text('Download on Wi-Fi only'));
    await settle(tester);
    expect(store.getBool('download_wifi_only'), isFalse);
    // The platform and the Downloads screen see the change too.
    expect(engine.wifiSettings, [false]);
    expect(c.read(downloadWifiOnlyProvider), isFalse);

    await _scrollTo(tester, find.text('Reduce animations'));
    final beforeCtx = tester.element(find.byType(SettingsScreen));
    expect(MediaQuery.disableAnimationsOf(beforeCtx), isFalse);

    await tester.tap(find.text('Reduce animations'));
    await settle(tester);
    final afterCtx = tester.element(find.byType(SettingsScreen));
    expect(store.getBool('reduce_animations'), isTrue);
    expect(MediaQuery.disableAnimationsOf(afterCtx), isTrue);
    expect(
      Theme.of(afterCtx).pageTransitionsTheme.builders[TargetPlatform.android],
      isA<FadePageTransitionsBuilder>(),
    );

    await _scrollTo(tester, find.text('Haptic feedback'));
    expect(AppHaptics.enabled, isTrue);
    await tester.tap(find.text('Haptic feedback'));
    await settle(tester);
    expect(store.getBool('haptic_feedback'), isFalse);
    expect(AppHaptics.enabled, isFalse);
    expect(c.read(appBehaviorSettingsProvider).hapticFeedback, isFalse);
  });

  testWidgets('storage usage, delete played, and delete all confirmations', (
    tester,
  ) async {
    final (repo, files) = _downloads(3, played: 1);
    await pumpApp(
      tester,
      initialLocation: '/settings',
      downloads: repo,
      downloadFiles: files,
      overrides: [
        wallpaperColorsSupportedProvider.overrideWith((_) async => false),
      ],
    );
    await settle(tester);

    await _scrollTo(tester, find.text('Delete all downloads'));
    expect(find.text('3.0 MB · 3 episodes'), findsOneWidget);

    await _scrollTo(tester, find.text('Delete played downloads'));
    await tester.tap(find.text('Delete played downloads'));
    await settle(tester);
    expect(find.text('Delete played downloads?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(repo.rows, hasLength(3));

    await tester.tap(find.text('Delete played downloads'));
    await settle(tester);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(repo.rows.keys, ['e1', 'e2']);
    expect(files.sizes, hasLength(2));
    expect(find.text('Deleted 1 download'), findsOneWidget);
    expect(find.text('2.0 MB · 2 episodes'), findsOneWidget);

    // Dismiss previous snackbar so the next message is visible cleanly.
    ScaffoldMessenger.of(tester.element(find.byType(SettingsScreen)))
        .clearSnackBars();
    await tester.pump();

    await tester.tap(find.text('Delete all downloads'));
    await settle(tester);
    expect(find.text('Delete all downloads?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(repo.rows, isEmpty);
    expect(files.sizes, isEmpty);
    expect(find.text('Deleted 2 downloads'), findsOneWidget);
    expect(find.text('0 KB · No episodes'), findsOneWidget);
  });

  testWidgets('a file that cannot be deleted is reported as a failure', (
    tester,
  ) async {
    final (repo, files) = _downloads(2);
    files.undeletable.add('/files/episodes/e0.mp3');
    await pumpApp(
      tester,
      initialLocation: '/settings',
      downloads: repo,
      downloadFiles: files,
      overrides: [
        wallpaperColorsSupportedProvider.overrideWith((_) async => false),
      ],
    );
    await settle(tester);

    await _scrollTo(tester, find.text('Delete all downloads'));
    await tester.tap(find.text('Delete all downloads'));
    await settle(tester);
    await tester.tap(find.text('Delete'));
    await settle(tester);

    expect(find.text("Couldn't delete 1 download"), findsOneWidget);
    expect(find.textContaining('Deleted'), findsNothing);
    expect(find.text('1.0 MB · 1 episode'), findsOneWidget);
  });

  testWidgets(
    'about section displays version, opens licenses, and launches source repo',
    (tester) async {
      Uri? launched;
      var shouldFail = false;

      await pumpApp(
        tester,
        initialLocation: '/settings',
        overrides: [
          wallpaperColorsSupportedProvider.overrideWith((_) async => false),
          appVersionProvider.overrideWith((_) async => '2.4.1'),
          openUrlProvider.overrideWithValue((uri) async {
            launched = uri;
            return !shouldFail;
          }),
        ],
      );
      await settle(tester);

      await _scrollTo(tester, find.text('Source repository'));
      expect(find.text('2.4.1'), findsOneWidget);

      await tester.tap(find.text('Source repository'));
      await settle(tester);
      expect(launched.toString(), kSourceRepoUrl);

      shouldFail = true;
      await tester.tap(find.text('Source repository'));
      await settle(tester);
      expect(find.text("Couldn't open that link."), findsOneWidget);

      await tester.tap(find.text('Open-source licenses'));
      await settle(tester);
      expect(find.byType(LicensePage), findsOneWidget);
    },
  );

  testWidgets(
    'wide layout shows list-detail navigation and switches sections',
    (tester) async {
      await pumpApp(
        tester,
        initialLocation: '/settings',
        size: const Size(840, 800),
        overrides: [
          wallpaperColorsSupportedProvider.overrideWith((_) async => true),
        ],
      );
      await settle(tester);

      expect(find.byType(VerticalDivider), findsOneWidget);
      expect(find.text('Sign in to sync'), findsOneWidget);

      await tester.tap(find.text('Appearance'));
      await settle(tester);
      expect(find.byType(SegmentedButton<ThemeMode>), findsOneWidget);
      expect(find.text('Use wallpaper colors'), findsOneWidget);

      await tester.tap(find.text('Notifications'));
      await settle(tester);
      expect(find.text('New episodes'), findsOneWidget);

      await tester.tap(find.text('About'));
      await settle(tester);
      expect(find.text('Source repository'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'meets accessibility guidelines in light, dark, and 2x text scale',
    (tester) async {
      final (repo, files) = _downloads(4, played: 2, bytes: 3000000);

      for (final mode in ['light', 'dark']) {
        final handle = tester.ensureSemantics();
        try {
          await pumpApp(
            tester,
            initialLocation: '/settings',
            store: InMemoryKeyValueStore(
              onboardingDone: true,
              values: {'theme_mode': mode},
            ),
            downloads: repo,
            downloadFiles: files,
            size: const Size(412, 915),
            overrides: [
              wallpaperColorsSupportedProvider.overrideWith((_) async => true),
            ],
          );
          await settle(tester);
          // Let nested ButtonStyleButton AnimatedDefaultTextStyle settle after
          // AnimatedTheme finishes switching from light to dark.
          await tester.pump(const Duration(milliseconds: 400));

          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(
            tester,
            meetsGuideline(textContrastGuideline),
            reason: 'mode=$mode',
          );
        } finally {
          handle.dispose();
        }
      }

      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final size in [const Size(360, 640), const Size(700, 800)]) {
        await pumpApp(
          tester,
          initialLocation: '/settings',
          downloads: repo,
          downloadFiles: files,
          size: size,
          overrides: [
            wallpaperColorsSupportedProvider.overrideWith((_) async => true),
          ],
        );
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'Settings @ $size 2x');
      }
    },
  );

  testWidgets('a confirmed delete survives a resize across 600dp', (
    tester,
  ) async {
    final (repo, files) = _downloads(2);
    await pumpApp(
      tester,
      initialLocation: '/settings',
      downloads: repo,
      downloadFiles: files,
      overrides: [
        wallpaperColorsSupportedProvider.overrideWith((_) async => false),
      ],
    );
    await settle(tester);

    await _scrollTo(tester, find.text('Delete all downloads'));
    await tester.tap(find.text('Delete all downloads'));
    await settle(tester);

    tester.view.physicalSize = const Size(840, 892);
    await settle(tester);
    await tester.tap(find.text('Delete'));
    await settle(tester);

    expect(repo.rows, isEmpty);
    expect(files.sizes, isEmpty);
    expect(find.text('Deleted 2 downloads'), findsOneWidget);
  });

  testWidgets('the selected category survives a resize across 600dp', (
    tester,
  ) async {
    await pumpApp(
      tester,
      initialLocation: '/settings',
      size: const Size(840, 892),
      overrides: [
        wallpaperColorsSupportedProvider.overrideWith((_) async => false),
      ],
    );
    await settle(tester);
    await tester.tap(find.text('Playback'));
    await settle(tester);

    for (final width in [412.0, 840.0]) {
      tester.view.physicalSize = Size(width, 892);
      await settle(tester);
    }

    expect(find.byType(VerticalDivider), findsOneWidget);
    expect(find.text('Default speed'), findsOneWidget);
    expect(find.text('Sign in to sync'), findsNothing);
  });

  testWidgets('the default speed is applied at launch and on change', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    final c = await pumpApp(
      tester,
      engine: engine,
      store: InMemoryKeyValueStore(
        onboardingDone: true,
        values: {'playback_speed': 1.5},
      ),
    );
    await settle(tester);
    expect(engine.speeds, [1.5]);

    await c.read(playbackSettingsProvider.notifier).setPlaybackSpeed(2);
    await tester.pump();
    expect(engine.speeds, [1.5, 2.0]);
  });

  testWidgets('the speed slider reads its value as a multiplier', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpApp(
      tester,
      initialLocation: '/settings',
      overrides: [
        wallpaperColorsSupportedProvider.overrideWith((_) async => false),
      ],
    );
    await settle(tester);
    await _scrollTo(tester, find.text('Default speed'));
    await tester.tap(find.text('Default speed'));
    await settle(tester);

    expect(
      tester.getSemantics(find.byType(Slider)),
      matchesSemantics(
        label: 'Playback speed',
        value: '1.0×',
        increasedValue: '1.05×',
        decreasedValue: '0.95×',
        isSlider: true,
        isFocusable: true,
        hasEnabledState: true,
        isEnabled: true,
        hasIncreaseAction: true,
        hasDecreaseAction: true,
        hasFocusAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('toggling Reduce animations keeps the router state', (
    tester,
  ) async {
    final c = await pumpApp(tester, initialLocation: '/settings');
    await settle(tester);
    final router = find.byWidgetPredicate((w) => w is Router);
    final before = tester.state(router);

    for (final value in [true, false]) {
      await c.read(appearanceProvider.notifier).setReduceAnimations(value);
      await settle(tester);
      expect(tester.state(router), same(before));
    }
  });
}

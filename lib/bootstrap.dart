import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:cloud_firestore/cloud_firestore.dart' hide Transaction;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:just_audio/just_audio.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/app.dart';
import 'package:pod_cast_app/app/startup_error_app.dart';
import 'package:pod_cast_app/core/database/app_database.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/logging/log.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/account/data/auth_providers.dart';
import 'package:pod_cast_app/features/downloads/data/background_download_engine.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/downloads/data/sqflite_download_repository.dart';
import 'package:pod_cast_app/features/downloads/domain/download_manager.dart';
import 'package:pod_cast_app/features/inbox/data/app_refresh_port.dart';
import 'package:pod_cast_app/features/inbox/data/background_refresh.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/player/data/podcast_audio_handler.dart';
import 'package:pod_cast_app/features/player/data/skip_intervals.dart';
import 'package:pod_cast_app/features/player/data/sqflite_progress_store.dart';
import 'package:pod_cast_app/features/player/data/sqflite_show_speed_store.dart';
import 'package:pod_cast_app/features/player/domain/playback_speed.dart';
import 'package:pod_cast_app/features/player/domain/progress_store.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/queue/data/queue_providers.dart';
import 'package:pod_cast_app/features/queue/data/sqflite_queue_repository.dart';
import 'package:pod_cast_app/features/queue/domain/queue_repository.dart';
import 'package:pod_cast_app/firebase_options.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Initializes services, then runs the app.
Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  setUpLogging();
  // Early, so a background refresh finds the app while it starts.
  final refreshPort = AppRefreshPort.register();
  final prefs = await openOrRetry(
    () => SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(),
    ),
  );
  final firebaseAvailable = await _initFirebase();
  final db = await openOrRetry(AppDatabase.open);
  final bus = TableChangeBus();
  final appPrefs = AppPreferences(SharedPrefsKeyValueStore(prefs));
  AppHaptics.enabled = appPrefs.hapticFeedback;
  await appPrefs.ensureAutoDeleteSince(DateTime.now());
  final downloads = DownloadManager(
    repo: SqfliteDownloadRepository(db, bus),
    engine: BackgroundDownloadEngine(),
    files: AppSupportDownloadFiles(),
    clock: DateTime.now,
    wifiOnly: () => appPrefs.downloadWifiOnly,
  );
  final queue = SqfliteQueueRepository(db, bus);
  final engine = await _initAudio(
    SqfliteProgressStore(db, bus),
    queue,
    appPrefs,
    downloads,
    PlaybackSpeeds(
      defaultSpeed: () => appPrefs.playbackSpeed,
      shows: SqfliteShowSpeedStore(db, bus),
    ),
  );
  downloads.onBeforeFileRemoval = (id) => leaveDownloadedFile(engine, id);
  unawaited(_startDownloads(downloads));
  unawaited(_scheduleRefresh());
  runApp(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        appPreferencesProvider.overrideWithValue(appPrefs),
        databaseProvider.overrideWithValue(db),
        downloadManagerProvider.overrideWithValue(downloads),
        tableChangeBusProvider.overrideWithValue(bus),
        playbackEngineProvider.overrideWithValue(engine),
        queueRepositoryProvider.overrideWithValue(queue),
        firebaseAvailableProvider.overrideWithValue(firebaseAvailable),
        appRefreshPortProvider.overrideWithValue(refreshPort),
      ],
      child: const PodcastApp(),
    ),
  );
}

/// Opens something startup cannot do without. If that fails, shows why with a
/// way to try again, so the app never stays blank.
@visibleForTesting
Future<T> openOrRetry<T>(Future<T> Function() open) async {
  while (true) {
    try {
      return await open();
    } on Object catch (e, s) {
      _log.severe('Startup failed', e, s);
      final retry = Completer<void>();
      runApp(
        StartupErrorApp(
          onRetry: () {
            if (!retry.isCompleted) retry.complete();
          },
        ),
      );
      await retry.future;
    }
  }
}

/// Audio session (ducking, interruptions, becoming-noisy pause) and the
/// audio_service handler. Called exactly once.
Future<PodcastAudioHandler> _initAudio(
  ProgressStore store,
  QueueRepository queue,
  AppPreferences prefs,
  DownloadManager downloads,
  PlaybackSpeeds speeds,
) async {
  PodcastAudioHandler create() {
    // Audio effects exist on Android only.
    final loudness = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? AndroidLoudnessEnhancer()
        : null;
    return PodcastAudioHandler(
      player: AudioPlayer(
        audioPipeline: AudioPipeline(androidAudioEffects: [?loudness]),
      ),
      loudness: loudness,
      speedFor: speeds.forShow,
      progressStore: store,
      localFiles: downloads.localFile,
      queue: queue,
      sendSkipIntervals: defaultTargetPlatform == TargetPlatform.iOS
          ? () => sendSkipIntervals(prefs)
          : null,
      continuousPlayback: () => prefs.continuousPlayback,
      skipNextLabel: () => deviceL10n().playerNextEpisode,
      skipForward: () => Duration(seconds: prefs.skipForwardSeconds),
      skipBack: () => Duration(seconds: prefs.skipBackSeconds),
      skipForwardLabel: (s) => deviceL10n().playerSkipForwardTooltip(s),
      skipBackLabel: (s) => deviceL10n().playerSkipBackTooltip(s),
    );
  }

  try {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.speech());
  } on Object catch (e) {
    _log.warning('Audio session setup failed', e);
  }
  try {
    return await AudioService.init(
      builder: create,
      config: AudioServiceConfig(
        androidNotificationChannelId:
            'com.mazivanhanga.tanaka.pod_cast_app.playback',
        androidNotificationChannelName: deviceL10n().notificationChannelName,
        androidNotificationIcon: 'drawable/ic_stat_podcast',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
        // The iOS lock screen shows these numbers; a changed setting is sent
        // again by [sendSkipIntervals].
        fastForwardInterval: Duration(seconds: prefs.skipForwardSeconds),
        rewindInterval: Duration(seconds: prefs.skipBackSeconds),
      ),
    );
  } on Object catch (e) {
    // Playback still works in the foreground without the service.
    _log.severe('AudioService.init failed', e);
    return create();
  }
}

/// Hooks up the download service and repairs stale rows; a failure only
/// disables downloads, never startup.
Future<void> _startDownloads(DownloadManager downloads) async {
  try {
    await downloads.start();
  } on Object catch (e) {
    _log.warning('Download service unavailable', e);
  }
}

/// A failure only means shows refresh when the app is opened.
Future<void> _scheduleRefresh() async {
  try {
    await scheduleBackgroundRefresh();
  } on Object catch (e) {
    _log.warning('Background refresh unavailable', e);
  }
}

/// Firebase is optional: without it sign-in is hidden and everything else
/// keeps working.
Future<bool> _initFirebase() async {
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    // The app's own database is the offline copy (ARCHITECTURE 9.1).
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: false,
    );
    return true;
  } on Object catch (e) {
    _log.warning('Firebase unavailable: ${e.runtimeType}');
    return false;
  }
}

final _log = Logger('bootstrap');

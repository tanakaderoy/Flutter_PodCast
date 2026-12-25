import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:pod_cast_app/core/database/app_database.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/core/logging/log.dart';
import 'package:pod_cast_app/core/network/http_providers.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/inbox/data/app_refresh_port.dart';
import 'package:pod_cast_app/features/inbox/data/local_episode_notifier.dart';
import 'package:pod_cast_app/features/inbox/data/sqflite_inbox_repository.dart';
import 'package:pod_cast_app/features/inbox/domain/feed_refresh_service.dart';
import 'package:pod_cast_app/features/library/data/sqflite_library_repository.dart';
import 'package:pod_cast_app/features/podcast/data/feed_fetcher.dart';
import 'package:pod_cast_app/features/podcast/data/sqflite_podcast_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

/// Also the iOS task identifier: keep in step with `Info.plist` and
/// `AppDelegate.swift`.
const kRefreshTaskId = 'com.mazivanhanga.tanaka.pod_cast_app.refreshFeeds';

/// How often the system is asked to refresh. It decides the actual times.
const kBackgroundRefreshInterval = Duration(hours: 6);

/// Schedules the periodic refresh. Safe to call on every start.
Future<void> scheduleBackgroundRefresh() async {
  final work = Workmanager();
  await work.initialize(backgroundRefreshDispatcher);
  await work.registerPeriodicTask(
    kRefreshTaskId,
    kRefreshTaskId,
    frequency: kBackgroundRefreshInterval,
    // The app refreshes itself on start.
    initialDelay: kBackgroundRefreshInterval,
    existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    constraints: Constraints(
      networkType: NetworkType.connected,
      requiresBatteryNotLow: true,
    ),
  );
}

/// Entry point of the background isolate.
@pragma('vm:entry-point')
void backgroundRefreshDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    setUpLogging();
    try {
      if (!await AppRefreshPort.requestFromApp()) await _refreshWithoutApp();
      return true;
    } on Object catch (e, s) {
      Logger('BackgroundRefresh').warning('Background refresh failed', e, s);
      return false; // The system retries later.
    }
  });
}

/// The app is not running: open everything, refresh, notify, close. There is
/// no provider container here and no sync.
Future<void> _refreshWithoutApp() async {
  final prefs = AppPreferences(
    SharedPrefsKeyValueStore(
      await SharedPreferencesWithCache.create(
        cacheOptions: const SharedPreferencesWithCacheOptions(),
      ),
    ),
  );
  final db = await AppDatabase.open(singleInstance: false);
  final bus = TableChangeBus();
  final client = createHttpClient();
  try {
    final summary = await FeedRefreshService(
      library: SqfliteLibraryRepository(db, bus),
      podcasts: SqflitePodcastRepository(db, HttpFeedFetcher(client), bus),
      inbox: SqfliteInboxRepository(db, bus),
      onRefreshed: prefs.setLastFeedRefreshAt,
      // Leave the rest to the app if it is opened meanwhile.
    ).refreshAll(shouldStop: () => AppRefreshPort.appIsRunning);
    if (prefs.newEpisodeNotifications) {
      await LocalEpisodeNotifier().show(summary.newEpisodes);
    }
  } finally {
    client.close();
    await bus.dispose();
    await db.close();
  }
}

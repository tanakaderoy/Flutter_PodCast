import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:pod_cast_app/core/logging/log.dart';
import 'package:pod_cast_app/features/inbox/data/app_refresh_port.dart';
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
///
/// It never opens the database or does the work itself. Registering the
/// plugins in this isolate's engine makes audio_service start the app (`main`)
/// in the same process, if it is not running already, so the refresh is always
/// the app's: there is only ever one connection to the database.
@pragma('vm:entry-point')
void backgroundRefreshDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    setUpLogging();
    try {
      // False: the system retries later.
      return await AppRefreshPort.requestFromApp();
    } on Object catch (e, s) {
      Logger('BackgroundRefresh').warning('Background refresh failed', e, s);
      return false;
    }
  });
}

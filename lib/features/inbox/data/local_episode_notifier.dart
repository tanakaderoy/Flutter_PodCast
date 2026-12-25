import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/features/inbox/domain/episode_notifier.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';

/// [EpisodeNotifier] over flutter_local_notifications.
final class LocalEpisodeNotifier implements EpisodeNotifier {
  LocalEpisodeNotifier({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final _plugin = FlutterLocalNotificationsPlugin();
  final _opened = StreamController<void>.broadcast();
  Future<void>? _ready;

  static const _channelId = 'new_episodes';
  static const _payload = 'inbox';

  /// Lines listed in the expanded notification.
  static const _maxLines = 5;

  Future<void> _initialize() => _ready ??= _plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('ic_stat_new_episodes'),
      // Permission is asked only when the user turns notifications on.
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    ),
    onDidReceiveNotificationResponse: (response) {
      if (response.payload == _payload) _opened.add(null);
    },
  );

  @override
  Stream<void> get opened {
    unawaited(_emitLaunch());
    return _opened.stream;
  }

  Future<void> _emitLaunch() async {
    try {
      await _initialize();
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if ((launch?.didNotificationLaunchApp ?? false) &&
          launch?.notificationResponse?.payload == _payload) {
        _opened.add(null);
      }
    } on Object catch (e) {
      debugPrint('Notifications unavailable: ${e.runtimeType}');
    }
  }

  @override
  Future<bool> hasPermission() async {
    await _initialize();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) return await android.areNotificationsEnabled() ?? true;
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    return (await ios?.checkPermissions())?.isEnabled ?? false;
  }

  @override
  Future<bool> requestPermission() async {
    await _initialize();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      // Null before Android 13, where no permission is needed.
      final granted = await android.requestNotificationsPermission();
      return granted ?? await android.areNotificationsEnabled() ?? true;
    }
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    return await ios?.requestPermissions(alert: true, sound: true) ?? false;
  }

  @override
  Future<void> show(List<NewEpisode> episodes) async {
    if (episodes.isEmpty) return;
    await _initialize();
    final l10n = deviceL10n();
    final single = episodes.length == 1;
    final title = single
        ? episodes.first.podcastTitle
        : l10n.inboxNewEpisodesCount(episodes.length);
    final lines = [
      for (final e in episodes.take(_maxLines))
        l10n.notificationEpisodeLine(e.podcastTitle, e.title),
    ];
    final body = single ? episodes.first.title : lines.join('\n');
    await _plugin.show(
      // A new id each time, so an unread notification is not replaced.
      id: (_clock().millisecondsSinceEpoch ~/ 1000) & 0x7fffffff,
      title: title,
      body: body,
      payload: _payload,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          l10n.notificationEpisodesChannelName,
          styleInformation: BigTextStyleInformation(body),
        ),
        iOS: const DarwinNotificationDetails(),
      ),
    );
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/features/inbox/data/local_episode_notifier.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';

const _channel = MethodChannel('dexterous.com/flutter/local_notifications');
const _episode = NewEpisode(id: 'a', title: 'A', podcastTitle: 'Show');

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  test('a later notification does not replace an unread one', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    final ids = <int>[];
    Object? defaultIcon;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
      call,
    ) async {
      if (call.method == 'initialize') {
        defaultIcon = (call.arguments as Map)['defaultIcon'];
      }
      if (call.method == 'show') {
        ids.add((call.arguments as Map)['id'] as int);
      }
      return true;
    });
    addTearDown(
      () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _channel,
        null,
      ),
    );
    var now = DateTime.utc(2026, 1, 1);
    final notifier = LocalEpisodeNotifier(clock: () => now);

    await notifier.show(const [_episode]);
    now = now.add(const Duration(hours: 6));
    await notifier.show(const [_episode]);

    expect(defaultIcon, 'ic_stat_podcast');
    expect(ids.toSet(), hasLength(2));
  });
}

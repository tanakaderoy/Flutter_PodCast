import 'package:audio_service_platform_interface/audio_service_platform_interface.dart';
import 'package:audio_service_platform_interface/method_channel_audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/player/data/skip_intervals.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sends the chosen intervals to the platform', () async {
    const channel = MethodChannel('com.ryanheise.audio_service.client.methods');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    // Desktop test hosts default to a platform that does nothing.
    final platform = AudioServicePlatform.instance;
    AudioServicePlatform.instance = MethodChannelAudioService();
    addTearDown(() => AudioServicePlatform.instance = platform);
    final prefs = AppPreferences(InMemoryKeyValueStore());
    await prefs.setSkipBackSeconds(15);
    await prefs.setSkipForwardSeconds(45);

    await sendSkipIntervals(prefs);

    expect(calls.single.method, 'configure');
    final config = (calls.single.arguments as Map)['config'] as Map;
    expect(config['rewindInterval'], 15000);
    expect(config['fastForwardInterval'], 45000);
  });
}

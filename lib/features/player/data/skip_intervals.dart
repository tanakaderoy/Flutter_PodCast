import 'package:audio_service_platform_interface/audio_service_platform_interface.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';

/// Gives iOS the chosen skip intervals. `AudioService.init` sends them once at
/// startup; on iOS `configure` sets nothing but these two, so it can be sent
/// again. Not for Android, where it would replace the whole service setup.
Future<void> sendSkipIntervals(AppPreferences prefs) =>
    AudioServicePlatform.instance.configure(
      ConfigureRequest(
        config: AudioServiceConfigMessage(
          fastForwardInterval: Duration(seconds: prefs.skipForwardSeconds),
          rewindInterval: Duration(seconds: prefs.skipBackSeconds),
        ),
      ),
    );

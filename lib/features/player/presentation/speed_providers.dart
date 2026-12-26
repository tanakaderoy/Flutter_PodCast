import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/features/player/data/sqflite_show_speed_store.dart';
import 'package:pod_cast_app/features/player/domain/playback_speed.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';

final showSpeedStoreProvider = Provider<ShowSpeedStore>(
  (ref) => SqfliteShowSpeedStore(
    ref.watch(databaseProvider),
    ref.watch(tableChangeBusProvider),
  ),
);

/// The own speed of the show at a feed URL; null when it uses the default.
final showSpeedProvider = StreamProvider.family<double?, String>(
  (ref, feedUrl) => ref.watch(showSpeedStoreProvider).watch(feedUrl),
);

/// Whether skip silence and volume boost work here; their controls are hidden
/// otherwise.
final audioEffectsSupportedProvider = Provider<bool>(
  (ref) => ref.watch(playbackEngineProvider).supportsAudioEffects,
);

final speedControllerProvider = Provider<SpeedController>(SpeedController.new);

/// Changes playback speeds and applies them to the loaded episode. The audio
/// handler itself applies the right speed whenever another episode loads.
class SpeedController {
  SpeedController(this._ref);

  static final _log = Logger('SpeedController');

  final Ref _ref;

  /// Sets the speed of the loaded show on the player.
  Future<void> apply() async {
    final engine = _ref.read(playbackEngineProvider);
    final feedUrl = engine.currentNowPlaying?.episode.feedUrl;
    final speeds = PlaybackSpeeds(
      defaultSpeed: () => _ref.read(appPreferencesProvider).playbackSpeed,
      shows: _ref.read(showSpeedStoreProvider),
    );
    final speed = await speeds.forShow(feedUrl);
    // Another show was loaded meanwhile, with its own speed.
    if (engine.currentNowPlaying?.episode.feedUrl != feedUrl) return;
    await engine.setSpeed(speed);
  }

  /// Changing the default applies itself: the app root listens to it.
  Future<void> setDefault(double speed) =>
      _ref.read(playbackSettingsProvider.notifier).setPlaybackSpeed(speed);

  /// Gives the show at [feedUrl] its own speed, or with null the default.
  Future<void> setForShow(String feedUrl, double? speed) async {
    try {
      await _ref
          .read(showSpeedStoreProvider)
          .save(feedUrl, speed == null ? null : normalizePlaybackSpeed(speed));
    } on Exception catch (e, s) {
      _log.warning('Saving the speed of a show failed', e, s);
      return;
    }
    await apply();
  }
}

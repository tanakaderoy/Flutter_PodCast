import 'package:logging/logging.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';

/// The speed a show plays at: its own, or the default without one.
double resolvePlaybackSpeed({
  required double defaultSpeed,
  double? showSpeed,
}) => normalizePlaybackSpeed(showSpeed ?? defaultSpeed);

/// Persists the shows that have their own playback speed.
abstract interface class ShowSpeedStore {
  /// The speed of [feedUrl], or null when it uses the default.
  Future<double?> load(String feedUrl);
  Stream<double?> watch(String feedUrl);

  /// Null makes [feedUrl] use the default again.
  Future<void> save(String feedUrl, double? speed);
}

/// Looks up the speed to play a show at.
final class PlaybackSpeeds {
  PlaybackSpeeds({required this._defaultSpeed, required this._shows});

  static final _log = Logger('PlaybackSpeeds');

  final double Function() _defaultSpeed;
  final ShowSpeedStore _shows;

  /// The speed for [feedUrl] (null: nothing is loaded). Never fails: a speed
  /// that cannot be read must not keep an episode from playing.
  Future<double> forShow(String? feedUrl) async {
    double? own;
    if (feedUrl != null) {
      try {
        own = await _shows.load(feedUrl);
      } on Exception catch (e) {
        _log.warning('Reading the speed of a show failed', e);
      }
    }
    return resolvePlaybackSpeed(defaultSpeed: _defaultSpeed(), showSpeed: own);
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/utils/clock.dart';

/// Downloads the user started in this session, so that only those are
/// confirmed with a haptic when they finish.
class UserDownloads {
  UserDownloads(this._clock);

  /// Later than this the user is no longer waiting for it.
  static const window = Duration(minutes: 2);

  final DateTime Function() _clock;
  final _started = <String, DateTime>{};

  void started(String episodeId) => _started[episodeId] = _clock();

  /// True once per start, if it was recent.
  bool takeRecent(String episodeId) {
    final at = _started.remove(episodeId);
    return at != null && _clock().difference(at) <= window;
  }
}

final userDownloadsProvider = Provider<UserDownloads>(
  (ref) => UserDownloads(ref.watch(clockProvider)),
);

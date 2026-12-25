import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';

/// Local notifications about new episodes.
abstract interface class EpisodeNotifier {
  /// Asks the system for permission; false when it is refused.
  Future<bool> requestPermission();

  /// Whether notifications can be shown now, without asking.
  Future<bool> hasPermission();

  /// Shows one notification summarizing [episodes].
  Future<void> show(List<NewEpisode> episodes);

  /// Emits when the user opens one of these notifications, including the one
  /// that launched the app.
  Stream<void> get opened;
}

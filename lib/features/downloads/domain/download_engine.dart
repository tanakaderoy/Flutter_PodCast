import 'package:flutter/foundation.dart' show immutable;
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';

/// State of a platform task as reported by a [DownloadEngine].
enum EngineState {
  enqueued,
  running,
  paused,
  waitingToRetry,
  complete,
  failed,
  canceled,
}

/// Something a [DownloadEngine] reports about one task.
@immutable
sealed class EngineEvent {
  const EngineEvent(this.taskId);

  final String taskId;
}

final class EngineProgress extends EngineEvent {
  const EngineProgress(super.taskId, this.fraction, {this.expectedBytes});

  /// 0..1.
  final double fraction;

  /// Total size when the server told us.
  final int? expectedBytes;
}

final class EngineStatus extends EngineEvent {
  const EngineStatus(super.taskId, this.state, {this.error});

  final EngineState state;
  final DownloadErrorKind? error;
}

/// What to download, and where below the downloads directory.
@immutable
final class EngineRequest {
  const EngineRequest({
    required this.taskId,
    required this.url,
    required this.relativePath,
    required this.title,
    required this.wifiOnly,
  });

  final String taskId;
  final Uri url;
  final String relativePath;

  /// Shown in the system notification.
  final String title;
  final bool wifiOnly;
}

/// The platform download service (background-capable). The app talks to this
/// interface only, so the state machine is testable with a fake.
abstract interface class DownloadEngine {
  /// Task updates, including ones that happened while the app was not running.
  Stream<EngineEvent> get events;

  /// Hooks up the platform service and replays missed updates.
  Future<void> start();

  /// Returns false when the task could not be scheduled.
  Future<bool> enqueue(EngineRequest request);

  Future<void> cancel(String taskId);

  /// Continues a paused task; false when it cannot be resumed.
  Future<bool> resume(String taskId);

  /// Applies the Wi-Fi-only setting to every task, including queued ones.
  Future<void> setWifiOnly(bool wifiOnly);

  /// Asks for the notification permission once (Android 13+). Never throws;
  /// downloads work without it, only silently.
  Future<void> requestNotificationPermission();

  /// Ids of tasks the platform still knows about.
  Future<Set<String>> activeTaskIds();
}

/// Where downloaded files live and how to touch them.
abstract interface class DownloadFiles {
  /// Absolute path for a stored relative path.
  Future<String> resolve(String relativePath);

  Future<bool> exists(String absolutePath);

  Future<int?> length(String absolutePath);

  /// Relative paths (`/`-separated) of the regular files directly inside
  /// [relativeDirectory]; empty when it does not exist.
  Future<List<String>> list(String relativeDirectory);

  /// Deletes if present; never throws for a missing file.
  Future<void> delete(String absolutePath);
}

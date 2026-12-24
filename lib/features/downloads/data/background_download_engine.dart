import 'dart:async';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/features/downloads/domain/download_engine.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';

/// [DownloadEngine] over `background_downloader`: downloads keep running (and
/// finish) while the app is in the background or killed, and are replayed to
/// the listener on the next start.
final class BackgroundDownloadEngine implements DownloadEngine {
  BackgroundDownloadEngine({FileDownloader? downloader})
    : _downloader = downloader ?? FileDownloader();

  static final _log = Logger('BackgroundDownloadEngine');

  final FileDownloader _downloader;
  final _events = StreamController<EngineEvent>.broadcast();
  final _subs = <StreamSubscription<TaskUpdate>>[];
  var _askedNotifications = false;

  @override
  Stream<EngineEvent> get events => _events.stream;

  @override
  Future<void> start() async {
    if (_subs.isEmpty) {
      _subs.add(_downloader.updates.listen(_onUpdate, onError: _onError));
    }
    final l10n = deviceL10n();
    _downloader.configureNotification(
      running: TaskNotification(
        l10n.downloadNotificationRunning,
        '{displayName}',
      ),
      complete: TaskNotification(
        l10n.downloadNotificationComplete,
        '{displayName}',
      ),
      error: TaskNotification(l10n.downloadNotificationFailed, '{displayName}'),
      progressBar: true,
    );
    await _downloader.start();
  }

  void _onError(Object e, StackTrace s) => _log.warning('Update error', e, s);

  void _onUpdate(TaskUpdate update) {
    switch (update) {
      case TaskProgressUpdate(:final progress, :final expectedFileSize):
        // Negative progress values are the downloader's status markers.
        if (progress >= 0 && progress < 1) {
          _events.add(
            EngineProgress(
              update.task.taskId,
              progress,
              expectedBytes: expectedFileSize > 0 ? expectedFileSize : null,
            ),
          );
        }
      case TaskStatusUpdate(:final status, :final exception):
        _events.add(
          EngineStatus(
            update.task.taskId,
            _state(status),
            error: status == TaskStatus.failed || status == TaskStatus.notFound
                ? _kind(status, exception)
                : null,
          ),
        );
    }
  }

  static EngineState _state(TaskStatus s) => switch (s) {
    TaskStatus.enqueued => EngineState.enqueued,
    TaskStatus.running => EngineState.running,
    TaskStatus.complete => EngineState.complete,
    TaskStatus.notFound || TaskStatus.failed => EngineState.failed,
    TaskStatus.canceled => EngineState.canceled,
    TaskStatus.waitingToRetry => EngineState.waitingToRetry,
    TaskStatus.paused => EngineState.paused,
  };

  static DownloadErrorKind _kind(TaskStatus status, TaskException? e) {
    if (status == TaskStatus.notFound) return DownloadErrorKind.http;
    return switch (e) {
      TaskFileSystemException() => DownloadErrorKind.storage,
      TaskConnectionException() => DownloadErrorKind.network,
      TaskHttpException() => DownloadErrorKind.http,
      _ => DownloadErrorKind.unknown,
    };
  }

  @override
  Future<bool> enqueue(EngineRequest request) {
    final task = DownloadTask(
      taskId: request.taskId,
      url: request.url.toString(),
      directory: p.dirname(request.relativePath),
      filename: p.basename(request.relativePath),
      baseDirectory: BaseDirectory.applicationSupport,
      updates: Updates.statusAndProgress,
      requiresWiFi: request.wifiOnly,
      allowPause: true,
      retries: 3,
      displayName: request.title,
    );
    return _downloader.enqueue(task);
  }

  @override
  Future<void> cancel(String taskId) async {
    await _downloader.cancelTaskWithId(taskId);
  }

  @override
  Future<bool> resume(String taskId) async {
    final task = await _downloader.taskForId(taskId);
    if (task is! DownloadTask) return false;
    return _downloader.resume(task);
  }

  @override
  Future<void> setWifiOnly(bool wifiOnly) async {
    await _downloader.requireWiFi(
      wifiOnly ? RequireWiFi.forAllTasks : RequireWiFi.forNoTasks,
    );
  }

  @override
  Future<void> requestNotificationPermission() async {
    if (_askedNotifications) return;
    _askedNotifications = true;
    try {
      final permissions = _downloader.permissions;
      final status = await permissions.status(PermissionType.notifications);
      if (status == PermissionStatus.undetermined ||
          status == PermissionStatus.denied) {
        await permissions.request(PermissionType.notifications);
      }
    } on Object catch (e) {
      _log.info('Notification permission request failed', e);
    }
  }

  @override
  Future<Set<String>> activeTaskIds() async =>
      (await _downloader.allTaskIds()).toSet();
}

/// Files under `<application support>/` (app-private, not user visible).
final class AppSupportDownloadFiles implements DownloadFiles {
  /// [root] replaces the application support directory (tests).
  AppSupportDownloadFiles({Directory? root})
    : _root = root == null ? null : Future.value(root);

  Future<Directory>? _root;

  Future<Directory> get _dir => _root ??= getApplicationSupportDirectory();

  @override
  Future<String> resolve(String relativePath) async =>
      p.join((await _dir).path, relativePath);

  @override
  Future<bool> exists(String absolutePath) => File(absolutePath).exists();

  @override
  Future<int?> length(String absolutePath) async {
    final f = File(absolutePath);
    return await f.exists() ? f.length() : null;
  }

  @override
  Future<List<String>> list(String relativeDirectory) async {
    final dir = Directory(await resolve(relativeDirectory));
    if (!await dir.exists()) return const [];
    return [
      await for (final entity in dir.list(followLinks: false))
        if (entity is File) '$relativeDirectory/${p.basename(entity.path)}',
    ];
  }

  @override
  Future<void> delete(String absolutePath) async {
    final f = File(absolutePath);
    if (await f.exists()) await f.delete();
  }
}

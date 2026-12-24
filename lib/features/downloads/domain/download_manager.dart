import 'dart:async';

import 'package:logging/logging.dart';
import 'package:pod_cast_app/features/downloads/domain/download_engine.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/downloads/domain/download_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// The download state machine: turns user commands and [DownloadEngine]
/// events into `downloads` rows.
///
/// ```
/// (none) -> queued -> running -> complete
///              |         |  \-> paused -> running
///              |         \----> failed -> (retry) queued
/// any active state --cancel/delete--> (none)
/// ```
///
/// Only one download per episode can exist: [download] is a no-op while one
/// is active or complete. Every task gets a fresh id, so late events of a
/// canceled task never touch a newer one.
class DownloadManager {
  DownloadManager({
    required DownloadRepository repository,
    required DownloadEngine engine,
    required DownloadFiles files,
    required DateTime Function() clock,
    required bool Function() wifiOnly,
  }) : _repo = repository,
       _engine = engine,
       _files = files,
       _clock = clock,
       _wifiOnly = wifiOnly;

  static final _log = Logger('DownloadManager');

  /// Directory below the downloads root that holds episode files.
  static const directory = 'episodes';

  /// Progress writes smaller than this fraction are skipped.
  static const _progressStep = 0.01;

  final DownloadRepository _repo;
  final DownloadEngine _engine;
  final DownloadFiles _files;
  final DateTime Function() _clock;
  final bool Function() _wifiOnly;

  StreamSubscription<EngineEvent>? _sub;
  Future<void> _events = Future.value();
  final _lastWrittenFraction = <String, double>{};
  var _taskCounter = 0;

  /// Completes when every event received so far has been applied (tests).
  Future<void> get idle => _events;

  /// Subscribes to engine events, starts the engine and repairs rows that
  /// no longer match reality (killed tasks, deleted files).
  Future<void> start() async {
    _sub ??= _engine.events.listen(
      (e) => _events = _events.then((_) => _apply(e)),
    );
    await _engine.start();
    await _events;
    await _reconcile();
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
  }

  /// Absolute path of the downloaded file for [episodeId], or `null` when it
  /// is not (fully) downloaded. Used by playback to prefer local audio.
  Future<String?> localFile(String episodeId) async {
    final info = await _repo.get(episodeId);
    final rel = info?.relativePath;
    if (info == null || !info.isComplete || rel == null) return null;
    final path = await _files.resolve(rel);
    return await _files.exists(path) ? path : null;
  }

  /// Starts, resumes or retries the download of [episode].
  Future<void> download(Episode episode) async {
    final existing = await _repo.get(episode.id);
    if (existing != null) {
      if (existing.status == DownloadStatus.queued ||
          existing.status == DownloadStatus.running) {
        return;
      }
      if (existing.isComplete && await localFile(episode.id) != null) return;
      if (existing.status == DownloadStatus.paused &&
          existing.taskId != null &&
          await _engine.resume(existing.taskId!)) {
        await _repo.upsert(
          existing.copyWith(
            status: DownloadStatus.queued,
            updatedAt: _clock().toUtc(),
          ),
        );
        return;
      }
      await _discard(existing);
    }
    final now = _clock().toUtc();
    final url = SafeUrl.parseHttps(episode.audioUrl);
    final relative = relativePathFor(episode);
    final base = DownloadInfo(
      episodeId: episode.id,
      status: DownloadStatus.queued,
      relativePath: relative,
      bytesTotal: episode.lengthBytes,
      taskId: _newTaskId(),
      updatedAt: now,
    );
    if (url == null) {
      await _repo.upsert(
        base.copyWith(
          status: DownloadStatus.failed,
          error: DownloadErrorKind.unknown,
        ),
      );
      return;
    }
    await _repo.upsert(base);
    var scheduled = false;
    try {
      scheduled = await _engine.enqueue(
        EngineRequest(
          taskId: base.taskId!,
          url: url,
          relativePath: relative,
          title: episode.title,
          wifiOnly: _wifiOnly(),
        ),
      );
    } on Object catch (e, s) {
      _log.warning('Could not enqueue ${episode.id}', e, s);
    }
    if (!scheduled) {
      await _repo.upsert(
        base.copyWith(
          status: DownloadStatus.failed,
          error: DownloadErrorKind.unknown,
          updatedAt: _clock().toUtc(),
        ),
      );
    }
  }

  /// Stops an active download and removes its partial file and row.
  Future<void> cancel(String episodeId) => remove(episodeId);

  /// Removes the download (active, failed or complete): task, file and row.
  Future<void> remove(String episodeId) async {
    final info = await _repo.get(episodeId);
    if (info != null) await _discard(info);
  }

  /// Removes every download of [feedUrl] (after unfollowing).
  Future<void> removeForPodcast(String feedUrl) async {
    for (final id in await _repo.episodeIdsForFeed(feedUrl)) {
      await remove(id);
    }
  }

  /// Stable, filesystem-safe location for [episode]'s audio.
  static String relativePathFor(Episode episode) =>
      '$directory/${_fnv(episode.id)}${_extension(episode)}';

  static String _fnv(String s) {
    var h = 0xcbf29ce484222325;
    for (final unit in s.codeUnits) {
      h ^= unit;
      h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    return h.toUnsigned(64).toRadixString(16).padLeft(16, '0');
  }

  static String _extension(Episode e) {
    final path = Uri.tryParse(e.audioUrl)?.path.toLowerCase() ?? '';
    for (final ext in const ['.mp3', '.m4a', '.aac', '.ogg', '.opus', '.wav']) {
      if (path.endsWith(ext)) return ext;
    }
    return switch (e.mimeType?.toLowerCase()) {
      'audio/mp4' || 'audio/x-m4a' || 'audio/m4a' => '.m4a',
      'audio/aac' => '.aac',
      'audio/ogg' => '.ogg',
      _ => '.mp3',
    };
  }

  String _newTaskId() =>
      'dl-${_clock().microsecondsSinceEpoch}-${_taskCounter++}';

  Future<void> _discard(DownloadInfo info) async {
    final taskId = info.taskId;
    if (info.isActive && taskId != null) {
      try {
        await _engine.cancel(taskId);
      } on Object catch (e) {
        _log.warning('Canceling ${info.episodeId} failed', e);
      }
    }
    await _deleteFile(info);
    _lastWrittenFraction.remove(taskId);
    await _repo.delete(info.episodeId);
  }

  Future<void> _deleteFile(DownloadInfo info) async {
    final rel = info.relativePath;
    if (rel == null) return;
    try {
      await _files.delete(await _files.resolve(rel));
    } on Object catch (e) {
      _log.warning('Deleting file of ${info.episodeId} failed', e);
    }
  }

  Future<void> _reconcile() async {
    final known = await _engine.activeTaskIds();
    for (final info in await _repo.all()) {
      if (info.isComplete) {
        final rel = info.relativePath;
        final present =
            rel != null && await _files.exists(await _files.resolve(rel));
        if (!present) await _repo.delete(info.episodeId);
      } else if (info.isActive &&
          (info.taskId == null || !known.contains(info.taskId))) {
        // The platform lost the task (data cleared, app reinstalled).
        await _deleteFile(info);
        await _repo.upsert(
          info.copyWith(
            status: DownloadStatus.failed,
            error: DownloadErrorKind.unknown,
            updatedAt: _clock().toUtc(),
          ),
        );
      }
    }
  }

  Future<void> _apply(EngineEvent event) async {
    try {
      final info = await _repo.byTaskId(event.taskId);
      if (info == null) return; // an older or foreign task
      switch (event) {
        case EngineProgress():
          await _onProgress(info, event);
        case EngineStatus():
          await _onStatus(info, event);
      }
    } on Object catch (e, s) {
      _log.warning('Applying $event failed', e, s);
    }
  }

  Future<void> _onProgress(DownloadInfo info, EngineProgress e) async {
    if (info.isComplete || info.status == DownloadStatus.failed) return;
    final last = _lastWrittenFraction[e.taskId] ?? -1;
    final started = info.status == DownloadStatus.queued;
    if (!started && e.fraction - last < _progressStep) return;
    _lastWrittenFraction[e.taskId] = e.fraction;
    final expected = e.expectedBytes;
    final total = expected != null && expected > 0 ? expected : info.bytesTotal;
    await _repo.upsert(
      info.copyWith(
        status: DownloadStatus.running,
        bytesTotal: total,
        bytesDone: total == null ? 0 : (e.fraction * total).round(),
        updatedAt: _clock().toUtc(),
      ),
    );
  }

  Future<void> _onStatus(DownloadInfo info, EngineStatus e) async {
    final now = _clock().toUtc();
    switch (e.state) {
      case EngineState.enqueued || EngineState.waitingToRetry:
        if (info.status == DownloadStatus.paused) {
          await _repo.upsert(
            info.copyWith(status: DownloadStatus.queued, updatedAt: now),
          );
        }
      case EngineState.running:
        await _repo.upsert(
          info.copyWith(
            status: DownloadStatus.running,
            clearError: true,
            updatedAt: now,
          ),
        );
      case EngineState.paused:
        await _repo.upsert(
          info.copyWith(status: DownloadStatus.paused, updatedAt: now),
        );
      case EngineState.complete:
        await _onComplete(info, now);
      case EngineState.failed:
        await _deleteFile(info);
        _lastWrittenFraction.remove(info.taskId);
        await _repo.upsert(
          info.copyWith(
            status: DownloadStatus.failed,
            bytesDone: 0,
            error: e.error ?? DownloadErrorKind.unknown,
            updatedAt: now,
          ),
        );
      case EngineState.canceled:
        // Canceled outside the app (system notification): forget it.
        await _deleteFile(info);
        _lastWrittenFraction.remove(info.taskId);
        await _repo.delete(info.episodeId);
    }
  }

  Future<void> _onComplete(DownloadInfo info, DateTime now) async {
    final rel = info.relativePath;
    final path = rel == null ? null : await _files.resolve(rel);
    final size = path == null ? null : await _files.length(path);
    _lastWrittenFraction.remove(info.taskId);
    if (path == null || size == null || size <= 0) {
      await _repo.upsert(
        info.copyWith(
          status: DownloadStatus.failed,
          bytesDone: 0,
          error: DownloadErrorKind.storage,
          updatedAt: now,
        ),
      );
      return;
    }
    await _repo.upsert(
      info.copyWith(
        status: DownloadStatus.complete,
        bytesTotal: size,
        bytesDone: size,
        clearError: true,
        updatedAt: now,
      ),
    );
  }
}

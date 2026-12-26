import 'dart:async';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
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
    required this._repo,
    required this._engine,
    required this._files,
    required this._clock,
    required this._wifiOnly,
  });

  static final _log = Logger('DownloadManager');

  /// Directory below the downloads root that holds episode files.
  static const directory = 'episodes';

  static const _extensions = ['.mp3', '.m4a', '.aac', '.ogg', '.opus', '.wav'];

  /// Progress writes smaller than this fraction are skipped.
  static const _progressStep = 0.01;

  final DownloadRepository _repo;
  final DownloadEngine _engine;
  final DownloadFiles _files;
  final DateTime Function() _clock;
  final bool Function() _wifiOnly;

  StreamSubscription<EngineEvent>? _sub;

  /// Tail of the serial queue every command and engine event runs through,
  /// so two operations never interleave their read-modify-write cycles.
  Future<void> _tail = Future.value();
  final _lastWrittenFraction = <String, double>{};
  var _taskCounter = 0;

  /// Called after a completed download's row is gone and right before its
  /// file is deleted, so playback can leave the file first.
  Future<void> Function(String episodeId)? onBeforeFileRemoval;

  /// Completes when everything queued so far has been applied (tests).
  Future<void> get idle => _tail;

  Future<T> _serial<T>(Future<T> Function() op) {
    final result = _tail.then((_) => op());
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// Subscribes to engine events, starts the engine, repairs rows that no
  /// longer match reality (killed tasks, deleted files) and removes tasks and
  /// files that have no row.
  Future<void> start() async {
    _sub ??= _engine.events.listen((e) => unawaited(_serial(() => _apply(e))));
    await _engine.start();
    await _applyWifiOnly();
    await _serial(_reconcile);
  }

  /// Pushes the current Wi-Fi-only setting to the platform, which also
  /// reschedules tasks that are already queued.
  Future<void> wifiOnlyChanged() => _applyWifiOnly();

  Future<void> _applyWifiOnly() async {
    try {
      await _engine.setWifiOnly(_wifiOnly());
    } on Object catch (e) {
      _log.warning('Applying the Wi-Fi setting failed', e);
    }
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

  /// Starts, resumes or retries the download of [episode]. [automatic] marks
  /// one the user did not ask for; a download the user asked for stays theirs.
  Future<void> download(Episode episode, {bool automatic = false}) =>
      _serial(() => _download(episode, automatic));

  Future<void> _download(Episode episode, bool automatic) async {
    var existing = await _repo.get(episode.id);
    if (existing != null) {
      if (!automatic && existing.automatic) {
        existing = existing.copyWith(automatic: false);
        await _repo.upsert(existing);
      }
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
      automatic: automatic && (existing?.automatic ?? true),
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
    await _engine.requestNotificationPermission();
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
  Future<void> remove(String episodeId) => _serial(() => _remove(episodeId));

  Future<void> _remove(String episodeId) async {
    final info = await _repo.get(episodeId);
    if (info != null) await _discard(info);
  }

  /// Removes every download of [feedUrl] (after unfollowing).
  Future<void> removeForPodcast(String feedUrl) => _serial(() async {
    for (final id in await _repo.episodeIdsForFeed(feedUrl)) {
      await _remove(id);
    }
  });

  /// Removes every download, including active and failed ones.
  Future<DownloadRemoval> removeAll() =>
      _serial(() async => _removeEach(await _repo.all()));

  /// Removes the complete downloads of played episodes.
  Future<DownloadRemoval> removePlayed() => _serial(() async {
    final ids = await _repo.playedEpisodeIds();
    return _removeEach([for (final id in ids) ?await _repo.get(id)]);
  });

  /// Removes downloads for the specified [episodeIds].
  Future<DownloadRemoval> removeIds(Iterable<String> episodeIds) =>
      _serial(() async {
        final targets = [for (final id in episodeIds) ?await _repo.get(id)];
        return _removeEach(targets);
      });

  Future<DownloadRemoval> _removeEach(List<DownloadInfo> downloads) async {
    var removed = 0;
    var failed = 0;
    for (final info in downloads) {
      if (!await _discard(info)) {
        failed++;
      } else if (info.isComplete) {
        removed++;
      }
    }
    return (removed: removed, failed: failed);
  }

  /// Stable, filesystem-safe location for [episode]'s audio.
  static String relativePathFor(Episode episode) =>
      '$directory/${_fnv(episode.id)}${_extension(episode)}';

  static String _fnv(String s) {
    var h = 0xcbf29ce484222325;
    for (final unit in s.codeUnits) {
      h ^= unit;
      h *= 0x100000001b3; // wraps at 64 bits
    }
    String half(int v) => (v & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
    return half(h >> 32) + half(h);
  }

  static String _extension(Episode e) {
    final path = Uri.tryParse(e.audioUrl)?.path.toLowerCase() ?? '';
    for (final ext in _extensions) {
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

  /// Cancels the task, deletes the row and the file of [info]. Returns false,
  /// keeping a row so it can be deleted again, when the file would not go.
  Future<bool> _discard(DownloadInfo info) async {
    final taskId = info.taskId;
    if (info.isActive && taskId != null) {
      try {
        await _engine.cancel(taskId);
      } on Object catch (e) {
        _log.warning('Canceling ${info.episodeId} failed', e);
      }
    }
    _lastWrittenFraction.remove(taskId);
    await _repo.delete(info.episodeId);
    if (info.isComplete) {
      try {
        await onBeforeFileRemoval?.call(info.episodeId);
      } on Object catch (e) {
        _log.warning('Leaving ${info.episodeId} before deleting failed', e);
      }
    }
    if (await _deleteFile(info)) return true;
    try {
      await _repo.upsert(
        info.isActive
            // Its task is canceled, so it cannot stay active.
            ? info.copyWith(
                status: DownloadStatus.failed,
                error: DownloadErrorKind.storage,
                updatedAt: _clock().toUtc(),
              )
            : info,
      );
    } on Object catch (e) {
      _log.warning('Keeping the row of ${info.episodeId} failed', e);
    }
    return false;
  }

  Future<bool> _deleteFile(DownloadInfo info) async {
    final rel = info.relativePath;
    if (rel == null) return true;
    try {
      await _files.delete(await _files.resolve(rel));
      return true;
    } on Object catch (e) {
      _log.warning('Deleting file of ${info.episodeId} failed', e);
      return false;
    }
  }

  Future<void> _reconcile() async {
    final known = await _engine.activeTaskIds();
    final rows = await _repo.all();
    final referenced = _referencedPaths(rows);
    for (final info in rows) {
      final rel = info.relativePath;
      final path = rel == null ? null : await _files.resolve(rel);
      if (info.isComplete) {
        final present = path != null && await _files.exists(path);
        if (!present && !await _adoptLeftover(info, referenced)) {
          await _repo.delete(info.episodeId);
        }
      } else if (info.isActive &&
          (info.taskId == null || !known.contains(info.taskId))) {
        // The platform no longer lists the task. It may have finished while
        // the app was not running (its final update is replayed later), so a
        // complete file wins over failing and deleting it.
        final size = path == null ? null : await _files.length(path);
        final expected = info.bytesTotal;
        if (size != null &&
            size > 0 &&
            (expected == null || expected <= 0 || expected == size)) {
          await _repo.upsert(
            info.copyWith(
              status: DownloadStatus.complete,
              bytesTotal: size,
              bytesDone: size,
              clearError: true,
              updatedAt: _clock().toUtc(),
            ),
          );
          continue;
        }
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
    await _removeOrphans(known);
  }

  static Set<String> _referencedPaths(List<DownloadInfo> rows) => {
    for (final info in rows)
      if (info.relativePath case final rel?) p.posix.normalize(rel),
  };

  /// Points a complete row whose file is gone at an unused file of the same
  /// episode. Merging an http and an https copy (schema v3) keeps one row, and
  /// the good file may be the other copy's. False when there is none.
  Future<bool> _adoptLeftover(DownloadInfo info, Set<String> referenced) async {
    final id = info.episodeId;
    final ids = [
      id,
      if (id.startsWith('https://')) id.replaceFirst('https://', 'http://'),
    ];
    for (final candidateId in ids) {
      for (final ext in _extensions) {
        final rel = '$directory/${_fnv(candidateId)}$ext';
        if (referenced.contains(rel)) continue;
        final size = await _files.length(await _files.resolve(rel));
        if (size == null || size <= 0) continue;
        await _repo.upsert(
          info.copyWith(
            relativePath: rel,
            bytesTotal: size,
            bytesDone: size,
            updatedAt: _clock().toUtc(),
          ),
        );
        referenced.add(rel);
        return true;
      }
    }
    return false;
  }

  /// Cancels platform tasks and deletes episode files that no row refers to,
  /// such as those of a duplicate download dropped by a database migration.
  ///
  /// Must run on the serial queue: a new download writes its row and schedules
  /// its task in one step there, so it is never mistaken for an orphan.
  /// Removes nothing when the rows cannot be read.
  Future<void> _removeOrphans(Set<String> known) async {
    try {
      final rows = await _repo.all();
      final taskIds = {for (final info in rows) info.taskId};
      for (final taskId in known.difference(taskIds)) {
        try {
          await _engine.cancel(taskId);
        } on Object catch (e) {
          _log.warning('Canceling orphaned task $taskId failed', e);
        }
      }
      final referenced = _referencedPaths(rows);
      for (final file in await _files.list(directory)) {
        final rel = p.posix.normalize(file);
        if (!p.posix.isWithin(directory, rel) || referenced.contains(rel)) {
          continue;
        }
        try {
          await _files.delete(await _files.resolve(rel));
        } on Object catch (e) {
          _log.warning('Deleting orphaned $rel failed', e);
        }
      }
    } on Object catch (e, s) {
      _log.warning('Removing orphaned downloads failed', e, s);
    }
  }

  /// Writes [updated] unless the row was removed or replaced by a newer task
  /// since [original] was read.
  Future<void> _save(DownloadInfo original, DownloadInfo updated) async {
    final current = await _repo.get(original.episodeId);
    if (current == null || current.taskId != original.taskId) return;
    await _repo.upsert(updated);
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
    await _save(
      info,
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
          await _save(
            info,
            info.copyWith(status: DownloadStatus.queued, updatedAt: now),
          );
        }
      case EngineState.running:
        await _save(
          info,
          info.copyWith(
            status: DownloadStatus.running,
            clearError: true,
            updatedAt: now,
          ),
        );
      case EngineState.paused:
        await _save(
          info,
          info.copyWith(status: DownloadStatus.paused, updatedAt: now),
        );
      case EngineState.complete:
        await _onComplete(info, now);
      case EngineState.failed:
        await _deleteFile(info);
        _lastWrittenFraction.remove(info.taskId);
        await _save(
          info,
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
      await _save(
        info,
        info.copyWith(
          status: DownloadStatus.failed,
          bytesDone: 0,
          error: DownloadErrorKind.storage,
          updatedAt: now,
        ),
      );
      return;
    }
    await _save(
      info,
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

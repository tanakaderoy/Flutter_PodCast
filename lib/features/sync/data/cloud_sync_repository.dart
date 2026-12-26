import 'dart:async';

import 'package:logging/logging.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/utils/streams.dart';
import 'package:pod_cast_app/features/sync/data/sync_engine.dart';
import 'package:pod_cast_app/features/sync/domain/sync_merge.dart';
import 'package:pod_cast_app/features/sync/domain/sync_records.dart';
import 'package:pod_cast_app/features/sync/domain/sync_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// Decides when [SyncEngine] runs: on sign-in and resume, live while the app
/// is on screen, and soon after local changes.
///
/// Callers never wait for the network. What cannot be uploaded stays pending
/// in the local database.
final class CloudSyncRepository implements SyncRepository {
  CloudSyncRepository({
    required this._engine,
    required this._prefs,
    required TableChangeBus bus,
    required Stream<String?> uids,
    required this._signOut,
    this._foreground = true,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _subs
      ..add(
        uids.distinct().listen(
          _setUser,
          onError: (Object e) => _log.warning('Reading the account failed', e),
        ),
      )
      ..add(_watchChanges(bus, SyncKind.subscription, 'podcasts'))
      ..add(_watchChanges(bus, SyncKind.progress, 'episode_state'));
  }

  static final _log = Logger('Sync');

  final SyncEngine _engine;
  final AppPreferences _prefs;
  final Future<void> Function() _signOut;
  final DateTime Function() _clock;
  final _subs = <StreamSubscription<void>>[];
  final _live = <StreamSubscription<void>>[];
  final _pushes = <SyncKind, ({Timer timer, DateTime due})>{};
  final _statuses = StreamController<SyncStatus>.broadcast();
  SyncStatus _status = SyncStatus.disabled;

  String? _uid;

  /// Counts sign-ins and sign-outs; work started for an earlier one is
  /// dropped.
  int _session = 0;

  /// The cloud has been merged since signing in or starting the app.
  bool _merged = false;

  /// The cloud data is being deleted, or was: nothing may go up until the next
  /// sign-in.
  bool _suspended = false;

  /// Waiting for [confirmAccount].
  bool _confirming = false;

  /// Counts [_stopWatching]; what an ended listener delivered is dropped.
  int _watchRun = 0;
  bool _foreground;
  bool _playing = false;
  bool _disposed = false;
  int _failures = 0;

  /// After a failure, when to try again at the earliest.
  DateTime? _notBefore;
  DateTime? _lastProgressPush;
  Timer? _retry;
  Future<void>? _syncing;

  /// End of the queue of operations: one runs at a time.
  Future<void> _tail = Future.value();

  StreamSubscription<void> _watchChanges(
    TableChangeBus bus,
    SyncKind kind,
    String table,
  ) => bus.watch<void>({table}, () async {}).listen((_) => _changed(kind));

  @override
  Stream<SyncStatus> get status =>
      currentThen(() => _status, _statuses.stream).distinct();

  void _publish(SyncStatus status) {
    _status = status;
    if (!_disposed) _statuses.add(status);
  }

  bool _isActive(int session) =>
      !_disposed &&
      !_suspended &&
      !_confirming &&
      session == _session &&
      _uid != null;

  void _setUser(String? uid) {
    _session++;
    _stop();
    _uid = uid;
    _merged = false;
    _suspended = false;
    _confirming = false;
    _failures = 0;
    _notBefore = null;
    _lastProgressPush = null;
    _syncing = null;
    final deleting = _prefs.syncDeletingAccount;
    if (deleting != null && deleting != uid) {
      unawaited(_prefs.setSyncDeletingAccount(null));
    }
    if (uid == null) {
      _publish(SyncStatus.disabled);
      return;
    }
    if (deleting == uid) {
      // The app closed before the deletion was done.
      _suspended = true;
      _publish(const SyncStatus(SyncPhase.idle));
      if (_foreground) unawaited(_finishDeletion());
      return;
    }
    if ((_prefs.syncAccount ?? uid) != uid) {
      _confirming = true;
      _publish(const SyncStatus(SyncPhase.confirmAccount));
      return;
    }
    _publish(
      SyncStatus(SyncPhase.idle, lastSyncedAt: _prefs.lastSyncedAt(uid)),
    );
    if (_foreground) unawaited(syncNow());
  }

  @override
  Future<void> confirmAccount() async {
    final uid = _uid;
    final session = _session;
    if (uid == null || !_confirming) return;
    // What this device knew of the account is out of date: changes made since
    // for another account must not unfollow its shows.
    await _enqueue(() async {
      try {
        await _engine.forget(uid);
        await _prefs.setSyncAccount(uid);
        if (session == _session) _confirming = false;
      } on Object catch (e, s) {
        _log.warning('Switching accounts failed', e, s);
      }
    });
    if (_isActive(session)) {
      _publish(const SyncStatus(SyncPhase.idle));
      unawaited(syncNow());
    }
  }

  /// The app came on screen, or left it.
  void setForeground(bool value) {
    if (_foreground == value) return;
    _foreground = value;
    if (value) {
      unawaited(_suspended ? _finishDeletion() : syncNow());
      return;
    }
    _stopWatching();
    _retry?.cancel();
    // The process may be frozen soon; leaves time to save the position.
    for (final kind in SyncKind.values) {
      _schedule(kind, const Duration(milliseconds: 300));
    }
  }

  /// Tells whether an episode is playing: positions then go up only every
  /// [PushPolicy.progressInterval].
  void setPlaying(bool value) {
    if (_playing == value) return;
    _playing = value;
    if (!value) episodeChanged();
  }

  /// Playback paused, stopped or moved to another episode.
  void episodeChanged() => _schedule(SyncKind.progress, PushPolicy.settle);

  @override
  void scheduleSync() => _changed(SyncKind.subscription);

  void _changed(SyncKind kind) => _schedule(
    kind,
    PushPolicy.delay(
      kind: kind,
      playing: _playing,
      lastPush: _lastProgressPush,
      now: _clock(),
    ),
  );

  /// Uploads [kind] after [delay], or earlier if already planned.
  void _schedule(SyncKind kind, Duration delay) {
    if (!_isActive(_session)) return;
    final now = _clock();
    // Without a connection, every saved position would be an attempt.
    final held = _notBefore?.difference(now) ?? Duration.zero;
    if (held > delay) delay = held;
    final due = now.add(delay);
    final planned = _pushes[kind];
    if (planned != null) {
      if (!due.isBefore(planned.due)) return;
      planned.timer.cancel();
    }
    _pushes[kind] = (
      timer: Timer(delay, () {
        _pushes.remove(kind);
        unawaited(_push(kind));
      }),
      due: due,
    );
  }

  Future<void> _push(SyncKind kind) {
    // Never upload before having seen what is there.
    if (!_merged) return syncNow();
    final session = _session;
    return _run(session, (uid) async {
      final pushed = await _engine.push(
        uid,
        kind,
        onStart: () {
          if (kind == SyncKind.progress) _lastProgressPush = _clock();
          _publishSyncing();
        },
      );
      return pushed;
    });
  }

  @override
  Future<void> syncNow() {
    final running = _syncing;
    if (running != null) return running;
    final session = _session;
    late final Future<void> run;
    run =
        _run(session, (uid) async {
          _publishSyncing();
          await _prefs.setSyncAccount(uid);
          await _engine.sync(uid, active: () => _isActive(session));
          if (!_isActive(session)) return false;
          _merged = true;
          _watch(uid, session);
          return true;
        }).whenComplete(() {
          if (identical(_syncing, run)) _syncing = null;
        });
    return _syncing = run;
  }

  void _publishSyncing() => _publish(
    SyncStatus(SyncPhase.syncing, lastSyncedAt: _status.lastSyncedAt),
  );

  /// Queues [action]; it returns whether anything was synced.
  Future<void> _run(int session, Future<bool> Function(String uid) action) =>
      _enqueue(() async {
        final uid = _uid;
        if (uid == null || !_isActive(session)) return;
        try {
          final synced = await action(uid);
          if (!_isActive(session)) return;
          if (synced) await _succeeded(uid);
        } on Object catch (e, s) {
          if (_isActive(session)) _failed(e, s);
        }
      });

  Future<void> _enqueue(Future<void> Function() action) =>
      _tail = _tail.then((_) => action());

  Future<void> _succeeded(String uid) async {
    _failures = 0;
    _notBefore = null;
    _retry?.cancel();
    final now = _clock();
    _publish(SyncStatus(SyncPhase.idle, lastSyncedAt: now));
    await _prefs.setLastSyncedAt(uid, now);
  }

  void _failed(Object error, StackTrace trace) {
    final failure = error is Failure ? error : UnexpectedFailure(error, trace);
    if (failure is NetworkFailure) {
      _log.info('Offline, will sync later');
    } else {
      _log.warning('Sync failed', error);
    }
    _publish(
      SyncStatus(
        SyncPhase.error,
        lastSyncedAt: _status.lastSyncedAt,
        failure: failure,
      ),
    );
    _retry?.cancel();
    final delay = PushPolicy.retryDelay(++_failures);
    _notBefore = _clock().add(delay);
    // In the background the next resume or saved position tries again.
    if (!_foreground) return;
    _retry = Timer(delay, () {
      unawaited(syncNow());
    });
  }

  /// Follows cloud changes while the app is on screen.
  void _watch(String uid, int session) {
    if (!_foreground || _live.isNotEmpty) return;
    final watchRun = _watchRun;
    for (final kind in SyncKind.values) {
      _live.add(
        _engine
            .watch(uid, kind)
            .listen(
              (page) {
                if (page.records.isEmpty) return;
                unawaited(
                  _run(session, (uid) async {
                    if (watchRun != _watchRun) return false;
                    try {
                      await _engine.mergePage(uid, kind, page);
                    } on Object {
                      // A later page would move the cursor past this one. The
                      // next sync reads it again.
                      _stopWatching();
                      rethrow;
                    }
                    return true;
                  }),
                );
              },
              onError: (Object e, StackTrace s) {
                if (!_isActive(session)) return;
                _stopWatching();
                _failed(e, s);
              },
            ),
      );
    }
  }

  void _stopWatching() {
    _watchRun++;
    for (final sub in _live) {
      unawaited(sub.cancel());
    }
    _live.clear();
  }

  void _stop() {
    _stopWatching();
    _retry?.cancel();
    for (final push in _pushes.values) {
      push.timer.cancel();
    }
    _pushes.clear();
  }

  @override
  Future<Result<void>> deleteCloudData() async {
    final uid = _uid;
    final session = _session;
    if (uid == null) return const Err(UnexpectedFailure('signed out'));
    _suspended = true;
    _stop();
    await _prefs.setSyncDeletingAccount(uid);
    final result = await _delete(uid);
    if (result is Err && session == _session) {
      // Still signed in, so whatever is left stays a working backup.
      await _prefs.setSyncDeletingAccount(null);
      _suspended = false;
      _merged = false;
      _syncing = null;
      if (_foreground) unawaited(syncNow());
    }
    return result;
  }

  /// Goes on with a deletion the app was closed during. Nothing is uploaded
  /// before it is done.
  Future<void> _finishDeletion() async {
    final uid = _uid;
    final session = _session;
    if (uid == null) return;
    _retry?.cancel();
    final result = await _delete(uid);
    if (_disposed || session != _session || !_suspended) return;
    if (result case Err(:final failure)) {
      _publish(SyncStatus(SyncPhase.error, failure: failure));
      if (!_foreground) return;
      _retry = Timer(
        PushPolicy.retryDelay(++_failures),
        () => unawaited(_finishDeletion()),
      );
    }
  }

  Future<Result<void>> _delete(String uid) async {
    late Result<void> result;
    await _enqueue(() async {
      result = await guardAsync(() => _engine.deleteCloud(uid));
    });
    if (result case Err(:final failure)) {
      _log.warning('Deleting cloud data failed: ${failure.runtimeType}');
      return result;
    }
    // Staying signed in would upload this device's library again.
    if (_uid == uid) {
      try {
        await _signOut();
      } on Object catch (e) {
        _log.warning('Signing out failed: ${e.runtimeType}');
      }
    }
    return result;
  }

  Future<void> dispose() async {
    _disposed = true;
    _stop();
    for (final sub in _subs) {
      await sub.cancel();
    }
    await _statuses.close();
  }
}

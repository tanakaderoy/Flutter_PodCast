import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

/// Lets the background task hand its work to the app, so only one isolate
/// uses the database. Both isolates live in one process, where ports can be
/// looked up by name.
final class AppRefreshPort {
  AppRefreshPort._(this._port);

  static const _name = 'pod_cast_app.feed_refresh';
  static const _accepted = 'accepted';
  static const _finished = 'finished';

  final ReceivePort _port;
  StreamSubscription<Object?>? _subscription;

  /// Announces the app. Call early at startup; requests wait until [serve].
  static AppRefreshPort register() {
    final port = ReceivePort();
    IsolateNameServer.removePortNameMapping(_name);
    IsolateNameServer.registerPortWithName(port.sendPort, _name);
    return AppRefreshPort._(port);
  }

  /// Runs [refresh] for each request of the background task.
  void serve(Future<void> Function() refresh) {
    _subscription ??= _port.listen((reply) async {
      if (reply is! SendPort) return;
      reply.send(_accepted);
      try {
        await refresh();
      } finally {
        reply.send(_finished);
      }
    });
  }

  void close() {
    unawaited(_subscription?.cancel());
    _port.close();
    IsolateNameServer.removePortNameMapping(_name);
  }

  /// From the background task: asks the app to refresh and waits for it.
  ///
  /// The app may still be starting, so this looks for its port until
  /// [startTimeout] and asks again if the app restarts. False when the app
  /// never answers or does not finish within [refreshTimeout].
  static Future<bool> requestFromApp({
    Duration startTimeout = const Duration(seconds: 90),
    Duration refreshTimeout = const Duration(minutes: 8),
    Duration retryEvery = const Duration(milliseconds: 500),
  }) async {
    final reply = ReceivePort();
    final accepted = Completer<void>();
    final finished = Completer<void>();
    final subscription = reply.listen((message) {
      if (message == _accepted && !accepted.isCompleted) accepted.complete();
      if (message == _finished && !finished.isCompleted) finished.complete();
    });
    try {
      final waited = Stopwatch()..start();
      SendPort? asked;
      while (!accepted.isCompleted) {
        if (waited.elapsed >= startTimeout) return false;
        final app = IsolateNameServer.lookupPortByName(_name);
        if (app != null && app != asked) {
          asked = app;
          app.send(reply.sendPort);
        }
        await Future.any([accepted.future, Future<void>.delayed(retryEvery)]);
      }
      await finished.future.timeout(refreshTimeout);
      return true;
    } on TimeoutException {
      return false;
    } finally {
      await subscription.cancel();
      reply.close();
    }
  }
}

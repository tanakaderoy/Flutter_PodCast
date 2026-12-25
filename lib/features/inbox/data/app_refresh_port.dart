import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

/// Lets the background task hand its work to the running app, so the two do
/// not write the database at the same time. Both isolates live in one process,
/// where ports can be looked up by name.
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

  /// Whether an app has announced itself.
  static bool get appIsRunning =>
      IsolateNameServer.lookupPortByName(_name) != null;

  /// From the background task: asks the app to refresh and waits for it.
  /// False when no app answers, so the caller does the work itself.
  static Future<bool> requestFromApp({
    Duration answerTimeout = const Duration(seconds: 10),
    Duration refreshTimeout = const Duration(minutes: 8),
  }) async {
    final app = IsolateNameServer.lookupPortByName(_name);
    if (app == null) return false;
    final reply = ReceivePort();
    final messages = StreamIterator<Object?>(reply);
    var accepted = false;
    try {
      app.send(reply.sendPort);
      accepted = await messages.moveNext().timeout(answerTimeout);
      await messages.moveNext().timeout(refreshTimeout);
      return accepted;
    } on TimeoutException {
      // No answer at all means the port outlived its app. A slow refresh is
      // still the app's to finish.
      if (!accepted) IsolateNameServer.removePortNameMapping(_name);
      return accepted;
    } finally {
      reply.close();
    }
  }
}

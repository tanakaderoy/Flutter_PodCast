import 'dart:async';

/// Broadcasts which tables changed so `watch*` queries can re-run.
final class TableChangeBus {
  final _controller = StreamController<Set<String>>.broadcast(sync: true);

  /// Called by DAOs after writes.
  void notify(Set<String> tables) {
    if (tables.isNotEmpty) _controller.add(tables);
  }

  /// Re-query everything (e.g. after a background isolate wrote).
  void notifyAll() => _controller.add(const {'*'});

  /// Emits [query]'s result now, then again whenever one of [tables]
  /// changes. Bursts of notifications within a microtask run one query.
  Stream<T> watch<T>(Set<String> tables, Future<T> Function() query) {
    late StreamController<T> out;
    StreamSubscription<Set<String>>? sub;
    var scheduled = false;
    var running = false;
    var dirty = false;

    Future<void> run() async {
      if (running) {
        dirty = true;
        return;
      }
      running = true;
      try {
        do {
          dirty = false;
          final result = await query();
          if (!out.isClosed) out.add(result);
        } while (dirty && !out.isClosed);
      } catch (e, s) {
        if (!out.isClosed) out.addError(e, s);
      } finally {
        running = false;
      }
    }

    void schedule() {
      if (scheduled) return;
      scheduled = true;
      scheduleMicrotask(() {
        scheduled = false;
        unawaited(run());
      });
    }

    out = StreamController<T>(
      onListen: () {
        sub = _controller.stream.listen((changed) {
          if (changed.contains('*') || changed.any(tables.contains)) {
            schedule();
          }
        });
        schedule();
      },
      onCancel: () async {
        await sub?.cancel();
        await out.close();
      },
    );
    return out.stream;
  }

  Future<void> dispose() => _controller.close();
}

import 'dart:math' as math;

/// Runs [action] for every item with at most [limit] running at once. No more
/// items are started once [shouldStop] returns true.
///
/// [action] must not throw: handle failures per item so one does not end the
/// rest.
Future<void> forEachLimited<T>(
  List<T> items,
  int limit,
  Future<void> Function(T item) action, {
  bool Function()? shouldStop,
}) async {
  var next = 0;
  Future<void> worker() async {
    while (next < items.length && !(shouldStop?.call() ?? false)) {
      await action(items[next++]);
    }
  }

  await Future.wait([
    for (var i = 0; i < math.min(limit, items.length); i++) worker(),
  ]);
}

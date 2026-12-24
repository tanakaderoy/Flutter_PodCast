import 'dart:async';

/// Emits [current] on listen, then every event of [updates], subscribing to
/// [updates] synchronously so no event is lost in between.
Stream<T> currentThen<T>(T Function() current, Stream<T> updates) {
  late final StreamController<T> controller;
  StreamSubscription<T>? sub;
  controller = StreamController<T>(
    onListen: () {
      controller.add(current());
      sub = updates.listen(controller.add, onError: controller.addError);
    },
    onCancel: () async {
      await sub?.cancel();
      await controller.close();
    },
  );
  return controller.stream;
}

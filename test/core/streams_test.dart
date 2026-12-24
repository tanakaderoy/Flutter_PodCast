import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/utils/streams.dart';

void main() {
  test(
    'currentThen does not drop an event emitted right after listen',
    () async {
      final updates = StreamController<int>.broadcast();
      var current = 1;
      final seen = <int>[];
      final sub = currentThen(() => current, updates.stream).listen(seen.add);
      current = 2;
      updates.add(2);
      await pumpEventQueue();
      expect(seen, [1, 2]);
      await sub.cancel();
      await updates.close();
    },
  );
}

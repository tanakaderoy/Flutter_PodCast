import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/bootstrap.dart';

void main() {
  testWidgets('a failed open shows a retry instead of a blank screen', (
    tester,
  ) async {
    var attempts = 0;
    String? opened;
    final done = openOrRetry(() async {
      if (++attempts < 3) throw StateError('database is locked');
      return 'database';
    }).then((value) => opened = value);

    for (var i = 0; i < 2; i++) {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text("Couldn't start the app"), findsOneWidget);
      expect(opened, isNull);
      await tester.tap(find.text('Retry'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }
    await done;
    expect(opened, 'database');
    expect(attempts, 3);
  });
}

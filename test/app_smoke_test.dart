import 'package:flutter_test/flutter_test.dart';

import 'helpers/pump_app.dart';

void main() {
  testWidgets('app boots into the Home destination', (tester) async {
    await pumpApp(tester);
    expect(find.text('Home'), findsWidgets);
  });
}

import 'package:flutter_test/flutter_test.dart';

/// Expects one live-region node that carries [label] itself: screen readers
/// do not announce a live region with an empty label.
void expectAnnounced(WidgetTester tester, String label) {
  final node = tester.getSemantics(find.bySemanticsLabel(label));
  expect(node.flagsCollection.isLiveRegion, isTrue, reason: label);
  expect(node.label, label);
}

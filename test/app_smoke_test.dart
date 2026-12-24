import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/main.dart';

void main() {
  testWidgets('app boots', (tester) async {
    await tester.pumpWidget(const PodcastApp());
    expect(find.text('Podcasts'), findsOneWidget);
  });
}

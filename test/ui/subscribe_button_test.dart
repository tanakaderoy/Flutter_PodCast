import 'dart:ui' show FakeAccessibilityFeatures;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/l10n/gen/app_localizations.dart';
import 'package:pod_cast_app/ui/components/subscribe_button.dart';

const _burst = ValueKey('subscribe-burst');

Future<void> _pump(WidgetTester tester, {required bool disableAnimations}) {
  var subscribed = false;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: disableAnimations);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  return tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => Center(
            child: SubscribeButton(
              subscribed: subscribed,
              onPressed: () => setState(() => subscribed = !subscribed),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('toggles in place with one button and plays a burst', (
    tester,
  ) async {
    await _pump(tester, disableAnimations: false);
    expect(find.text('Follow'), findsOneWidget);
    expect(find.byType(InkWell), findsOneWidget);

    await tester.tap(find.byType(SubscribeButton));
    await tester.pump(const Duration(milliseconds: 100));
    // Mid-transition: still a single button, burst running.
    expect(find.byType(InkWell), findsOneWidget);
    expect(find.byKey(_burst), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Following'), findsOneWidget);
    expect(find.text('Follow'), findsNothing);
    expect(find.byKey(_burst), findsNothing);

    await tester.tap(find.byType(SubscribeButton));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(_burst), findsNothing); // no burst on unfollow
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Follow'), findsOneWidget);
  });

  testWidgets('reduced motion swaps instantly with no burst', (tester) async {
    await _pump(tester, disableAnimations: true);
    await tester.tap(find.byType(SubscribeButton));
    await tester.pump();
    expect(find.byKey(_burst), findsNothing);
    expect(find.text('Following'), findsOneWidget);
  });
}

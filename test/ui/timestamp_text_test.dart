import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/theme/app_theme.dart';
import 'package:pod_cast_app/l10n/gen/app_localizations.dart';
import 'package:pod_cast_app/ui/components/timestamp_text.dart';

void main() {
  Widget host(Widget child) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: AppTheme.light(),
    home: Scaffold(body: child),
  );

  TextSpan spanOf(WidgetTester tester) =>
      tester
              .widget<Text>(
                find.descendant(
                  of: find.byType(TimestampText),
                  matching: find.byType(Text),
                ),
              )
              .textSpan!
          as TextSpan;

  testWidgets('a parent rebuild keeps the same span instance', (tester) async {
    Widget build() =>
        host(TimestampText(text: 'Intro 0:00 and 12:34', onTimestamp: (_) {}));
    await tester.pumpWidget(build());
    final first = spanOf(tester);
    await tester.pumpWidget(build());
    expect(identical(spanOf(tester), first), isTrue);
  });

  testWidgets('changed text rebuilds the span', (tester) async {
    await tester.pumpWidget(
      host(TimestampText(text: 'a 1:00', onTimestamp: (_) {})),
    );
    final first = spanOf(tester);
    await tester.pumpWidget(
      host(TimestampText(text: 'a 2:00', onTimestamp: (_) {})),
    );
    expect(identical(spanOf(tester), first), isFalse);
  });

  testWidgets('timestamps are exposed to screen readers and tappable', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    Duration? tapped;
    await tester.pumpWidget(
      host(
        TimestampText(
          text: 'Topic at 12:34 here',
          onTimestamp: (p) => tapped = p,
        ),
      ),
    );
    // Span links get semantics nodes from the paragraph itself, not from a
    // widget, so search the semantics tree rather than the widget tree.
    final finder = find.semantics.byLabel('Play from 12:34');
    expect(finder, findsOne);
    final node = finder.evaluate().single;
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    tester.semantics.tap(finder);
    expect(tapped, const Duration(minutes: 12, seconds: 34));
    handle.dispose();
  });

  List<String> linked(WidgetTester tester) {
    final out = <String>[];
    spanOf(tester).visitChildren((s) {
      if (s is TextSpan && s.recognizer != null) out.add(s.text!);
      return true;
    });
    return out;
  }

  testWidgets('maxPosition allows a grace margin for inserted ads', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        TimestampText(
          text: 'End 1:36:42',
          maxPosition: const Duration(minutes: 90),
          onTimestamp: (_) {},
        ),
      ),
    );
    expect(linked(tester), ['1:36:42']);
    await tester.pumpWidget(
      host(
        TimestampText(
          text: 'End 3:00:00',
          maxPosition: const Duration(hours: 1),
          onTimestamp: (_) {},
        ),
      ),
    );
    expect(linked(tester), isEmpty);
  });
}

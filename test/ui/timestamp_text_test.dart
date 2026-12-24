import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/theme/app_theme.dart';
import 'package:pod_cast_app/l10n/gen/app_localizations.dart';
import 'package:pod_cast_app/ui/components/timestamp_text.dart';
import 'package:podcast_core/podcast_core.dart';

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

  group('links', () {
    testWidgets('bare links and timestamps both work in the same notes', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      Duration? tappedTime;
      Uri? tappedLink;
      await tester.pumpWidget(
        host(
          TimestampText(
            text: 'Intro 1:30, show at www.example.com/ep/5:00 end',
            onTimestamp: (p) => tappedTime = p,
            onLink: (u) => tappedLink = u,
          ),
        ),
      );
      expect(linked(tester), ['1:30', 'www.example.com/ep/5:00']);
      final linkFinder = find.semantics.byLabel('Open link www.example.com');
      expect(linkFinder, findsOne);
      expect(
        linkFinder.evaluate().single.getSemanticsData().hasAction(
          SemanticsAction.tap,
        ),
        isTrue,
      );
      tester.semantics.tap(linkFinder);
      expect(tappedLink, Uri.parse('https://www.example.com/ep/5:00'));
      tester.semantics.tap(find.semantics.byLabel('Play from 1:30'));
      expect(tappedTime, const Duration(minutes: 1, seconds: 30));
      handle.dispose();
    });

    testWidgets('anchor ranges are tappable and win over timestamps', (
      tester,
    ) async {
      final notes = RichNotes.fromHtml(
        'Hi <a href="https://sponsor.example/x">sponsor 2:00</a> and 3:00',
      );
      Uri? tapped;
      await tester.pumpWidget(
        host(
          TimestampText(
            text: notes.text,
            links: notes.links,
            onTimestamp: (_) {},
            onLink: (u) => tapped = u,
          ),
        ),
      );
      expect(linked(tester), ['sponsor 2:00', '3:00']);
      final root = spanOf(tester);
      final span =
          (root.children!.firstWhere(
                (c) => c is TextSpan && c.text == 'sponsor 2:00',
              ) as TextSpan).recognizer!
              as TapGestureRecognizer;
      span.onTap!();
      expect(tapped, Uri.parse('https://sponsor.example/x'));
    });

    testWidgets('a rebuilt onLink callback is used at tap time', (
      tester,
    ) async {
      var first = 0;
      var second = 0;
      Widget build(void Function(Uri) cb) => host(
        TimestampText(
          text: 'see https://a.example/x',
          onTimestamp: (_) {},
          onLink: cb,
        ),
      );
      await tester.pumpWidget(build((_) => first++));
      await tester.pumpWidget(build((_) => second++));
      final span = spanOf(tester).children!
          .whereType<TextSpan>()
          .firstWhere((s) => s.recognizer != null);
      (span.recognizer! as TapGestureRecognizer).onTap!();
      expect([first, second], [0, 1]);
    });

    testWidgets('without onLink urls stay plain text', (tester) async {
      await tester.pumpWidget(
        host(TimestampText(text: 'see https://a.example', onTimestamp: (_) {})),
      );
      expect(linked(tester), isEmpty);
    });
  });
}

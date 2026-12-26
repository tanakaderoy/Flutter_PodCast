import 'package:flutter_test/flutter_test.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/announced.dart';
import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  testWidgets('empty: prompts for a query', (tester) async {
    final api = FakeItunesApi();
    final container = await pumpApp(tester, itunes: api);
    routerOf(container).go('/search');
    await settle(tester);
    expect(find.text('Find a podcast'), findsOneWidget);
    expect(api.searches, isEmpty);
  });

  testWidgets('no results: names the term', (tester) async {
    final container = await pumpApp(tester);
    routerOf(container).go('/search?q=zzz');
    await settle(tester);
    expect(find.text('No results'), findsOneWidget);
    expect(find.text('Nothing found for "zzz".'), findsOneWidget);
  });

  testWidgets('no results is announced', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await pumpApp(tester);
    routerOf(container).go('/search?q=zzz');
    await settle(tester);
    expectAnnounced(tester, 'No results\nNothing found for "zzz".');
    semantics.dispose();
  });

  testWidgets('an error is announced and Retry stays a button', (tester) async {
    final semantics = tester.ensureSemantics();
    final api = FakeItunesApi(
      searchResults: {'news': const Err(NetworkFailure('down'))},
    );
    final container = await pumpApp(tester, itunes: api);
    routerOf(container).go('/search?q=news');
    await settle(tester);
    expectAnnounced(
      tester,
      "You're offline\nNetwork error. Check your connection.",
    );
    final retry = tester.getSemantics(find.bySemanticsLabel('Retry'));
    expect(retry.flagsCollection.isButton, isTrue);
    expect(retry.flagsCollection.isLiveRegion, isFalse);
    semantics.dispose();
  });

  testWidgets('error: Retry runs the search again', (tester) async {
    final api = FakeItunesApi(
      searchResults: {'news': const Err(NetworkFailure('down'))},
    );
    final container = await pumpApp(tester, itunes: api);
    routerOf(container).go('/search?q=news');
    await settle(tester);
    expect(find.text("You're offline"), findsOneWidget);

    api.searchResults = {
      'news': Ok([searchResult(1, title: 'Daily News')]),
    };
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(find.text('Daily News'), findsOneWidget);
    expect(api.searches, ['news', 'news']);
  });
}

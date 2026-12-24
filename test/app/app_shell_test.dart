import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';

import '../helpers/pump_app.dart';

void main() {
  testWidgets('shell shows 4 destinations', (tester) async {
    await pumpApp(tester);
    final bar = find.byType(NavigationBar);
    expect(bar, findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    for (final label in ['Home', 'Search', 'Inbox', 'Library']) {
      expect(
        find.descendant(of: bar, matching: find.text(label)),
        findsOneWidget,
      );
    }
  });

  testWidgets('tapping a destination switches branch and keeps state', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Library'),
      ),
    );
    await settle(tester);
    expect(find.text('No shows yet'), findsOneWidget);

    // Push a page inside... the Search branch keeps its location.
    routerOf(container).go('/search?q=news');
    await settle(tester);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Home'),
      ),
    );
    await settle(tester);
    expect(
      routerOf(container).routerDelegate.currentConfiguration.uri.path,
      '/home',
    );
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Search'),
      ),
    );
    await settle(tester);
    expect(
      routerOf(container).routerDelegate.currentConfiguration.uri.toString(),
      '/search?q=news',
    );
  });

  testWidgets('avatar opens Settings', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Settings and account'));
    await settle(tester);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Account'), findsOneWidget);
  });

  testWidgets('first launch redirects to Welcome; Continue lands on Home', (
    tester,
  ) async {
    final store = InMemoryKeyValueStore();
    await pumpApp(tester, store: store);
    expect(find.text('Continue'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await settle(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(store.values['onboarding_done'], isTrue);
  });

  testWidgets('wide layouts use a NavigationRail', (tester) async {
    await pumpApp(tester, size: const Size(1000, 800));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('fold/unfold swaps bar and rail without losing state', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    routerOf(container).go('/search?q=news');
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Library'),
      ),
    );
    await settle(tester);
    final before = tester.element(find.text('No shows yet'));

    tester.view.physicalSize = const Size(1000, 800);
    await settle(tester);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(tester.element(find.text('No shows yet')), same(before));

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Search'),
      ),
    );
    await settle(tester);
    expect(
      routerOf(container).routerDelegate.currentConfiguration.uri.toString(),
      '/search?q=news',
    );

    tester.view.physicalSize = const Size(412, 892);
    await settle(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(
      routerOf(container).routerDelegate.currentConfiguration.uri.toString(),
      '/search?q=news',
    );
  });
}

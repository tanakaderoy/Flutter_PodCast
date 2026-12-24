import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  testWidgets('empty Library links to Home', (tester) async {
    final c = await pumpApp(tester, initialLocation: Routes.library);
    await settle(tester);
    expect(find.text('No shows yet'), findsOneWidget);
    await tester.tap(find.text('Discover podcasts'));
    await settle(tester);
    expect(
      routerOf(c).routerDelegate.currentConfiguration.uri.path,
      Routes.home,
    );
  });

  testWidgets('shows a live unplayed count badge per show', (tester) async {
    const feed = 'https://feeds.test/x.xml';
    final library = FakeLibraryRepository()
      ..subscribed[feed] = const Podcast(
        feedUrl: feed,
        title: 'Busy Show',
        author: 'Ada',
      )
      ..unplayed[feed] = 3;
    await pumpApp(tester, library: library, initialLocation: Routes.library);
    await settle(tester);
    expect(find.widgetWithText(Badge, '3'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Busy Show, Ada, following, 3 unplayed episodes'),
      findsOneWidget,
    );

    library.setUnplayed(feed, 120);
    await settle(tester);
    expect(find.widgetWithText(Badge, '99+'), findsOneWidget);

    library.setUnplayed(feed, 0);
    await settle(tester);
    expect(find.byType(Badge), findsNothing);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
  });

  testWidgets('following from Podcast detail shows the show in Library', (
    tester,
  ) async {
    const feed = 'https://feeds.test/x.xml';
    final library = FakeLibraryRepository();
    final podcasts = FakePodcastRepository()
      ..stale = false
      ..put(const Podcast(feedUrl: feed, title: 'Followed Show'), [
        testEpisode(feed, 1),
      ]);
    final c = await pumpApp(tester, library: library, podcasts: podcasts);
    routerOf(c).go(Routes.podcast(feed));
    await settle(tester);
    await tester.tap(find.text('Follow'));
    await settle(tester);
    expect(find.text('Following'), findsOneWidget);
    expect(library.subscribed.keys, [feed]);

    routerOf(c).go(Routes.library);
    await settle(tester);
    expect(find.text('Followed Show'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
  });
}

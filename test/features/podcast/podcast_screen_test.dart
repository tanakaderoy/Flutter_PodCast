import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const feed = 'https://feeds.test/show.xml';

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('shows header and episodes; refreshes when stale', (
    tester,
  ) async {
    final repo = FakePodcastRepository()
      ..put(const Podcast(feedUrl: feed, title: 'My Show', author: 'Me'), [
        testEpisode(feed, 1),
        testEpisode(feed, 2),
      ]);
    final c = await pumpApp(
      tester,
      overrides: [podcastRepositoryProvider.overrideWithValue(repo)],
    );
    routerOf(c).push(Routes.podcast(feed));
    await settle(tester);
    expect(find.text('My Show'), findsWidgets);
    expect(find.text('Episode 1'), findsOneWidget);
    expect(find.text('Episode 2'), findsOneWidget);
    expect(repo.refreshes, 1);

    await tester.tap(find.text('Episode 2'));
    await settle(tester);
    expect(find.text('Play'), findsOneWidget);
  });

  testWidgets('shows an error with Retry when the first load fails', (
    tester,
  ) async {
    final repo = FakePodcastRepository()
      ..refreshResult = const Err(NetworkFailure('down'));
    final c = await pumpApp(
      tester,
      overrides: [podcastRepositoryProvider.overrideWithValue(repo)],
    );
    routerOf(c).push(Routes.podcast(feed));
    await settle(tester);
    expect(find.text("You're offline"), findsOneWidget);
    repo
      ..refreshResult = const Ok(null)
      ..put(const Podcast(feedUrl: feed, title: 'Back'), [
        testEpisode(feed, 1),
      ]);
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(find.text('Episode 1'), findsOneWidget);
    expect(repo.refreshes, 2);
  });
}

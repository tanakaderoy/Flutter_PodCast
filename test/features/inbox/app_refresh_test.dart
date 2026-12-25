import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/inbox/data/app_refresh_port.dart';
import 'package:pod_cast_app/features/inbox/data/feed_refresh_controller.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const _show = Podcast(feedUrl: 'https://feeds.test/a.xml', title: 'My Show');
const _new = NewEpisode(id: 'n', title: 'Fresh', podcastTitle: 'My Show');

InMemoryKeyValueStore _store({Duration? refreshedAgo, bool notify = false}) =>
    InMemoryKeyValueStore(
      onboardingDone: true,
      values: {
        'new_episode_notifications': notify,
        if (refreshedAgo != null)
          'last_feed_refresh_at': DateTime.now()
              .subtract(refreshedAgo)
              .millisecondsSinceEpoch,
      },
    );

Future<FakeLibraryRepository> _following() async {
  final library = FakeLibraryRepository();
  await library.subscribe(_show);
  return library;
}

void main() {
  group('opening the app', () {
    for (final (name, ago, refreshes) in [
      ('refreshes when the last run is over an hour old', 2, 1),
      ('leaves a recent run alone', 0, 0),
    ]) {
      testWidgets(name, (tester) async {
        final podcasts = FakePodcastRepository();
        await pumpApp(
          tester,
          podcasts: podcasts,
          library: await _following(),
          store: _store(refreshedAgo: Duration(hours: ago)),
        );
        await settle(tester);
        expect(podcasts.refreshes, refreshes);
      });
    }
  });

  for (final (name, notify, state, shown) in [
    ('a background run notifies when on', true, AppLifecycleState.inactive, 1),
    ('not while the app is on screen', true, AppLifecycleState.resumed, 0),
    ('not when notifications are off', false, AppLifecycleState.inactive, 0),
  ]) {
    testWidgets(name, (tester) async {
      final notifier = FakeEpisodeNotifier();
      final c = await pumpApp(
        tester,
        library: await _following(),
        inbox: FakeInboxRepository()..added[_show.feedUrl] = [_new],
        notifier: notifier,
        store: _store(refreshedAgo: Duration.zero, notify: notify),
      );
      await settle(tester);
      tester.binding.handleAppLifecycleStateChanged(state);

      await c.read(feedRefreshProvider.notifier).refreshForBackground();

      expect(notifier.shown, hasLength(shown));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
    });
  }

  testWidgets('opening a notification goes to the Inbox', (tester) async {
    final notifier = FakeEpisodeNotifier();
    final c = await pumpApp(tester, notifier: notifier);
    await settle(tester);

    notifier.open();
    await settle(tester);

    expect(routerOf(c).routeInformationProvider.value.uri.path, '/inbox');
  });

  test('the background task hands the refresh to a running app', () async {
    expect(await AppRefreshPort.requestFromApp(), isFalse);

    final port = AppRefreshPort.register();
    var runs = 0;
    port.serve(() async => runs++);
    expect(AppRefreshPort.appIsRunning, isTrue);
    expect(await AppRefreshPort.requestFromApp(), isTrue);
    expect(runs, 1);
    port.close();
    expect(AppRefreshPort.appIsRunning, isFalse);
  });

  test('a port whose app never answers is dropped', () async {
    final port = AppRefreshPort.register(); // Never served.
    addTearDown(port.close);

    expect(
      await AppRefreshPort.requestFromApp(
        answerTimeout: const Duration(milliseconds: 50),
      ),
      isFalse,
    );
    expect(AppRefreshPort.appIsRunning, isFalse);
  });
}

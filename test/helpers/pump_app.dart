import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pod_cast_app/app/app.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/network/http_providers.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/discover/data/charts_repository.dart';
import 'package:pod_cast_app/features/discover/data/continue_listening_providers.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/player/presentation/speed_providers.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/features/queue/data/queue_providers.dart';
import 'package:pod_cast_app/features/transcripts/data/network_status.dart';

import 'fake_chart_cache.dart';
import 'fakes.dart';

/// Pumps the full app with test overrides. Onboarding is done by default.
Future<ProviderContainer> pumpApp(
  WidgetTester tester, {
  List<Override> overrides = const [],
  String? initialLocation,
  KeyValueStore? store,
  FakeItunesApi? itunes,
  FakeChartCache? chartCache,
  FakePodcastRepository? podcasts,
  FakePlaybackEngine? engine,
  FakeProgressStore? progress,
  FakeLibraryRepository? library,
  FakeDownloadRepository? downloads,
  FakePodcastSettingsRepository? podcastSettings,
  FakeDownloadEngine? downloadEngine,
  FakeDownloadFiles? downloadFiles,
  FakeQueueRepository? queue,
  FakeShowSpeedStore? showSpeeds,
  FakeContinueListeningRepository? continueListening,
  FakeInboxRepository? inbox,
  FakeEpisodeNotifier? notifier,
  FakeNetworkStatus? network,
  Size size = const Size(412, 892),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final downloadRepository = downloads ?? FakeDownloadRepository();
  final container = ProviderContainer.test(
    retry: (_, _) => null,
    overrides: [
      appPreferencesProvider.overrideWithValue(
        AppPreferences(
          store ??
              InMemoryKeyValueStore(
                onboardingDone: true,
                // Shows were just refreshed, so opening the app fetches
                // nothing unless a test passes its own store.
                values: {
                  'last_feed_refresh_at': DateTime.now().millisecondsSinceEpoch,
                },
              ),
        ),
      ),
      itunesApiProvider.overrideWithValue(itunes ?? FakeItunesApi()),
      chartCacheProvider.overrideWithValue(chartCache ?? FakeChartCache()),
      podcastRepositoryProvider.overrideWithValue(
        podcasts ?? FakePodcastRepository(),
      ),
      playbackEngineProvider.overrideWithValue(engine ?? FakePlaybackEngine()),
      progressStoreProvider.overrideWithValue(progress ?? FakeProgressStore()),
      libraryRepositoryProvider.overrideWithValue(
        library ?? FakeLibraryRepository(),
      ),
      showSpeedStoreProvider.overrideWithValue(
        showSpeeds ?? FakeShowSpeedStore(),
      ),
      queueRepositoryProvider.overrideWithValue(queue ?? FakeQueueRepository()),
      continueListeningRepositoryProvider.overrideWithValue(
        continueListening ?? FakeContinueListeningRepository(),
      ),
      downloadRepositoryProvider.overrideWithValue(downloadRepository),
      podcastSettingsRepositoryProvider.overrideWithValue(
        podcastSettings ?? FakePodcastSettingsRepository(),
      ),
      downloadEngineProvider.overrideWithValue(
        downloadEngine ?? FakeDownloadEngine(),
      ),
      downloadFilesProvider.overrideWithValue(
        downloadFiles ?? FakeDownloadFiles(),
      ),
      inboxRepositoryProvider.overrideWithValue(
        (inbox ?? FakeInboxRepository())..downloads = downloadRepository,
      ),
      episodeNotifierProvider.overrideWithValue(
        notifier ?? FakeEpisodeNotifier(),
      ),
      networkStatusProvider.overrideWithValue(network ?? FakeNetworkStatus()),
      ...overrides,
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const PodcastApp()),
  );
  if (initialLocation != null) {
    container.read(routerProvider).go(initialLocation);
  }
  await tester.pump();
  return container;
}

/// The app's router, for navigation in tests.
GoRouter routerOf(ProviderContainer c) => c.read(routerProvider);

/// Lets async work, route transitions and AnimatedSwitcher cross-fades finish
/// (an outgoing child is removed one frame after its animation ends).
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.pump();
}

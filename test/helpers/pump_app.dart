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
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';

import 'fakes.dart';

/// Pumps the full app with test overrides. Onboarding is done by default.
Future<ProviderContainer> pumpApp(
  WidgetTester tester, {
  List<Override> overrides = const [],
  String? initialLocation,
  KeyValueStore? store,
  FakeItunesApi? itunes,
  FakePodcastRepository? podcasts,
  Size size = const Size(412, 892),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer.test(
    overrides: [
      appPreferencesProvider.overrideWithValue(
        AppPreferences(store ?? InMemoryKeyValueStore(onboardingDone: true)),
      ),
      itunesApiProvider.overrideWithValue(itunes ?? FakeItunesApi()),
      podcastRepositoryProvider.overrideWithValue(
        podcasts ?? FakePodcastRepository(),
      ),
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

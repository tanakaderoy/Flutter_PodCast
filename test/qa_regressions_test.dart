import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/app_shell.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/core/theme/app_theme.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/account/data/auth_providers.dart';
import 'package:pod_cast_app/features/account/data/firebase_auth_repository.dart';
import 'package:pod_cast_app/features/account/domain/auth_repository.dart';
import 'package:pod_cast_app/features/player/presentation/mini_player.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/features/podcast/presentation/podcast_screen.dart';
import 'package:pod_cast_app/features/sync/data/sync_providers.dart';
import 'package:pod_cast_app/l10n/gen/app_localizations.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:pod_cast_app/ui/components/podcast_card.dart';
import 'package:pod_cast_app/ui/components/subscribe_button.dart';
import 'package:pod_cast_app/ui/components/user_avatar.dart';
import 'package:podcast_core/podcast_core.dart';

import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';

class _SlowItunesApi extends FakeItunesApi {
  _SlowItunesApi({super.charts, super.lookups});

  final lookupCompleter = Completer<void>();
  int lookupCalls = 0;

  @override
  Future<Result<List<PodcastSearchResult>>> lookup(List<int> ids) async {
    lookupCalls++;
    await lookupCompleter.future;
    return super.lookup(ids);
  }
}

class _SlowLibraryRepository extends FakeLibraryRepository {
  final subscribeCompleter = Completer<void>();
  int subscribeCalls = 0;
  Object? subscribeError;

  @override
  Future<void> subscribe(Podcast podcast) async {
    subscribeCalls++;
    await subscribeCompleter.future;
    if (subscribeError case final err?) throw err;
    await super.subscribe(podcast);
  }
}

class _FakeGoogleSignIn implements GoogleSignIn {
  int initCalls = 0;
  bool failFirstInit = true;

  @override
  Future<void> initialize({
    String? clientId,
    String? serverClientId,
    String? nonce,
    String? hostedDomain,
  }) async {
    initCalls++;
    if (failFirstInit && initCalls == 1) {
      throw StateError('transient init error');
    }
  }

  @override
  Future<void> signOut() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirebaseAuth implements FirebaseAuth {
  @override
  User? get currentUser => null;

  @override
  Future<void> signOut() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _wrap(
  Widget child, {
  double textScale = 1.0,
  Size? size,
  bool accessibleNavigation = false,
}) => MediaQuery(
  data: MediaQueryData(
    size: size ?? const Size(412, 915),
    textScaler: TextScaler.linear(textScale),
    accessibleNavigation: accessibleNavigation,
  ),
  child: MaterialApp(
    theme: AppTheme.light(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  ),
);

void main() {
  testWidgets(
    'BUG-009: UserAvatar and AccountScreen handle blank displayName/email',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          const Row(
            children: [
              UserAvatar(
                user: AppUser(uid: 'u1', displayName: '', email: 'a@b.com'),
              ),
              UserAvatar(
                user: AppUser(uid: 'u2', displayName: '   ', email: ''),
              ),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('A'), findsOneWidget);
      expect(find.text('?'), findsOneWidget);

      final auth = FakeAuthRepository(
        user: const AppUser(uid: 'u3', displayName: '   ', email: ''),
      );
      await pumpApp(
        tester,
        initialLocation: Routes.account,
        overrides: [
          firebaseAvailableProvider.overrideWithValue(true),
          authRepositoryProvider.overrideWithValue(auth),
          syncRepositoryProvider.overrideWithValue(FakeSyncRepository()),
        ],
      );
      await settle(tester);
      expect(find.text('Signed in'), findsOneWidget);
    },
  );

  testWidgets(
    'BUG-010: WelcomeScreen scrolls cleanly at short heights and 2x',
    (tester) async {
      for (final (size, scale) in [
        (const Size(412, 240), 1.0),
        (const Size(412, 240), 2.0),
        (const Size(360, 640), 2.0),
        (const Size(412, 915), 2.0),
        (const Size(915, 412), 2.0),
      ]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpApp(
          tester,
          store: InMemoryKeyValueStore(onboardingDone: false),
          size: size,
        );
        await settle(tester);
        expect(tester.takeException(), isNull, reason: '$size @ ${scale}x');
      }
    },
  );

  testWidgets(
    'BUG-011 & A11Y-007: Home & Library grids fit at 2x text scale and PodcastCard merges semantics',
    (tester) async {
      final handle = tester.ensureSemantics();
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      try {
        final charts = [for (var i = 1; i <= 12; i++) chartEntry(i)];
        final library = FakeLibraryRepository();
        for (var i = 1; i <= 4; i++) {
          await library.subscribe(
            Podcast(
              feedUrl: 'https://feeds.test/$i.xml',
              title: 'Very Long Podcast Title Number $i',
              author: 'Author $i',
            ),
          );
        }

        for (final size in [
          const Size(360, 640),
          const Size(412, 915),
          const Size(700, 840),
        ]) {
          final c = await pumpApp(
            tester,
            itunes: FakeItunesApi(charts: Ok(charts)),
            library: library,
            size: size,
          );
          await settle(tester);
          await tester.drag(
            find.byType(CustomScrollView).first,
            const Offset(0, -400),
          );
          await settle(tester);
          expect(find.byType(PodcastCard), findsWidgets);
          expect(tester.takeException(), isNull, reason: 'Home @ $size 2x');

          routerOf(c).go(Routes.library);
          await settle(tester);
          await settle(tester);
          expect(find.byType(PodcastCard), findsWidgets);
          expect(tester.takeException(), isNull, reason: 'Library @ $size 2x');

          final card = find.byType(PodcastCard).first;
          final node = tester.getSemantics(card);
          final data = node.getSemanticsData();
          expect(
            data.flagsCollection.isButton,
            isTrue,
            reason: 'node=${node.toStringDeep()}',
          );
          expect(data.label, contains('following'));
        }
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'BUG-012, BUG-020 & A11Y-006: EpisodeRow wraps at 2x, clamps remaining, merges semantics',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _wrap(
            EpisodeRow(
              title: 'Deep Dive Episode',
              duration: const Duration(minutes: 30),
              position: const Duration(minutes: 35),
              onTap: () {},
              onPlay: () {},
            ),
            size: const Size(360, 640),
            textScale: 2.0,
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('0 sec left'), findsOneWidget);
        expect(find.textContaining('-300'), findsNothing);

        final data = tester
            .getSemantics(find.byType(EpisodeRow))
            .getSemanticsData();
        expect(data.flagsCollection.isButton, isTrue);
        expect(data.hint, 'Opens episode');
        expect(data.customSemanticsActionIds, isNotEmpty);
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets('BUG-013: SnackBar inside shell renders above MiniPlayer', (
    tester,
  ) async {
    const feed = 'https://feeds.test/snack.xml';
    final repo = FakePodcastRepository()
      ..stale = false
      ..put(const Podcast(feedUrl: feed, title: 'Snack Show'), [
        testEpisode(feed, 1),
      ]);
    final engine = FakePlaybackEngine();
    final c = await pumpApp(
      tester,
      podcasts: repo,
      engine: engine,
      size: const Size(412, 915),
    );
    await engine.playEpisode(testEpisode(feed, 1), autoplay: false);
    unawaited(routerOf(c).push(Routes.podcast(feed)));
    await settle(tester);

    await tester.tap(find.text('Follow'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final miniRect = tester.getRect(find.byType(MiniPlayer));
    final snackRect = tester.getRect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.byType(Material),
      ),
    );
    expect(snackRect.bottom, lessThanOrEqualTo(miniRect.top));
  });

  testWidgets(
    'A11Y-010: accessible navigation keeps SnackBar open with close icon',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      const feed = 'https://feeds.test/a11y-snack.xml';
      final repo = FakePodcastRepository()
        ..stale = false
        ..put(const Podcast(feedUrl: feed, title: 'Show'), [
          testEpisode(feed, 1),
        ]);
      final c = await pumpApp(tester, podcasts: repo);
      unawaited(routerOf(c).push(Routes.podcast(feed)));
      await settle(tester);

      await tester.tap(find.text('Follow'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final snack = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(snack.showCloseIcon, isTrue);
      expect(snack.duration, const Duration(days: 1));
    },
  );

  testWidgets(
    'BUG-014: refreshOnOpenProvider is autoDispose and retries on revisit',
    (tester) async {
      const feed = 'https://feeds.test/retry.xml';
      final repo = FakePodcastRepository()
        ..refreshResult = const Err(NetworkFailure('offline'));
      final c = await pumpApp(tester, podcasts: repo);
      expect(refreshOnOpenProvider(feed).isAutoDispose, isTrue);

      unawaited(routerOf(c).push(Routes.podcast(feed)));
      await settle(tester);
      expect(repo.refreshes, 1);
      expect(find.text("You're offline"), findsOneWidget);

      routerOf(c).pop();
      await settle(tester);

      repo.refreshResult = const Ok(null);
      unawaited(routerOf(c).push(Routes.podcast(feed)));
      await settle(tester);
      expect(repo.refreshes, 2);
    },
  );

  testWidgets(
    'BUG-017: double-tap on chart entry pushes only one PodcastScreen',
    (tester) async {
      final api = _SlowItunesApi(
        charts: Ok([chartEntry(1)]),
        lookups: {1: searchResult(1)},
      );
      await pumpApp(tester, itunes: api);
      await settle(tester);

      await tester.tap(find.text('Chart 1').first);
      await tester.tap(find.text('Chart 1').first);
      await tester.pump();
      api.lookupCompleter.complete();
      await settle(tester);

      expect(api.lookupCalls, 1);
      expect(find.byType(PodcastScreen), findsOneWidget);
    },
  );

  test(
    'BUG-018: FirebaseAuthRepository resets failed initialize Future',
    () async {
      final google = _FakeGoogleSignIn();
      final repo = FirebaseAuthRepository(
        auth: _FakeFirebaseAuth(),
        google: google,
      );
      // First signOut fails initialize; second call must retry initialize().
      await repo.signOut();
      expect(google.initCalls, 1);
      await repo.signOut();
      expect(google.initCalls, 2);
    },
  );

  testWidgets(
    'BUG-023: SubscribeButton is >=48dp and exposes disabled semantics',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _wrap(
            const Center(
              child: SubscribeButton(subscribed: false, onPressed: null),
            ),
          ),
        );
        await tester.pump();

        final size = tester.getSize(find.byType(SubscribeButton));
        expect(size.height, greaterThanOrEqualTo(Sizes.minTouch));

        final data = tester
            .getSemantics(find.byType(SubscribeButton))
            .getSemanticsData();
        expect(data.flagsCollection.isButton, isTrue);
        expect(data.flagsCollection.isEnabled, Tristate.isFalse);
        expect(data.flagsCollection.isToggled, Tristate.isFalse);
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'BUG-024 & A11Y-009: PodcastScreen stacks header at narrow/2x and shows More/Less toggle',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        const feed = 'https://feeds.test/desc.xml';
        final longDesc = List.generate(
          10,
          (i) =>
              'Line ${i + 1} with plenty of description words to wrap onto multiple lines.',
        ).join(' ');
        final repo = FakePodcastRepository()
          ..stale = false
          ..put(
            Podcast(
              feedUrl: feed,
              title: 'Long Desc Show',
              author: 'Host',
              description: longDesc,
            ),
            [testEpisode(feed, 1)],
          );
        final c = await pumpApp(
          tester,
          podcasts: repo,
          size: const Size(360, 640),
        );
        unawaited(routerOf(c).push(Routes.podcast(feed)));
        await settle(tester);

        expect(find.text('More'), findsOneWidget);
        final moreNode = tester.getSemantics(find.text('More'));
        expect(moreNode.flagsCollection.isButton, isTrue);
        expect(moreNode.flagsCollection.isExpanded, Tristate.isFalse);

        await tester.tap(find.text('More'));
        await settle(tester);
        expect(find.text('Less'), findsOneWidget);
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'BUG-025: PodcastApp reacts to runtime disableAnimations change',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: false);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await pumpApp(tester);
      await settle(tester);

      final ctxBefore = tester.element(find.byType(AppShell));
      expect(
        Theme.of(ctxBefore)
            .pageTransitionsTheme
            .builders[TargetPlatform.android],
        isNot(isA<FadePageTransitionsBuilder>()),
      );

      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      await tester.pump();
      await tester.pump();

      final ctxAfter = tester.element(find.byType(AppShell));
      expect(
        Theme.of(ctxAfter)
            .pageTransitionsTheme
            .builders[TargetPlatform.android],
        isA<FadePageTransitionsBuilder>(),
      );
    },
  );

  testWidgets('BUG-026: SearchScreen updates query while mounted', (
    tester,
  ) async {
    final api = FakeItunesApi(
      searchResults: {
        'news': Ok([searchResult(1, title: 'News Show')]),
        'tech': Ok([searchResult(2, title: 'Tech Show')]),
      },
    );
    final c = await pumpApp(tester, itunes: api);
    routerOf(c).go('/search?q=news');
    await settle(tester);
    expect(find.text('News Show'), findsOneWidget);

    routerOf(c).go('/search?q=tech');
    await settle(tester);
    expect(find.text('Tech Show'), findsOneWidget);
    expect(find.text('News Show'), findsNothing);
  });

  testWidgets(
    'BUG-027: empty feedUrl skips refresh and Follow guards double-tap',
    (tester) async {
      final repo = FakePodcastRepository();
      final library = _SlowLibraryRepository();
      final c = await pumpApp(tester, podcasts: repo, library: library);

      unawaited(routerOf(c).push('${Routes.home}${Routes.podcastPath}'));
      await settle(tester);
      expect(repo.refreshes, 0);
      expect(find.text('Podcast unavailable'), findsOneWidget);

      const feed = 'https://feeds.test/follow.xml';
      repo
        ..stale = false
        ..put(const Podcast(feedUrl: feed, title: 'Guard Show'), [
          testEpisode(feed, 1),
        ]);
      unawaited(routerOf(c).push(Routes.podcast(feed)));
      await settle(tester);

      await tester.tap(find.text('Follow'));
      await tester.tap(find.text('Follow'));
      await tester.pump();
      library.subscribeCompleter.complete();
      await settle(tester);
      expect(library.subscribeCalls, 1);
    },
  );

  testWidgets(
    'BUG-028: SettingsScreen uses full-width SegmentedButton at 1x and RadioListTiles at 2x',
    (tester) async {
      await pumpApp(
        tester,
        initialLocation: Routes.settings,
        size: const Size(360, 640),
      );
      await settle(tester);
      final segRect = tester.getRect(find.byType(SegmentedButton<ThemeMode>));
      expect(segRect.left, lessThanOrEqualTo(Space.lg));
      expect(segRect.right, greaterThanOrEqualTo(360 - Space.lg));

      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(RadioListTile<ThemeMode>), findsNWidgets(3));
    },
  );

  testWidgets(
    'A11Y-001, A11Y-002 & A11Y-011: carousel has labeled buttons, inactive tabs exclude focus, guidelines pass',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await pumpApp(
          tester,
          itunes: FakeItunesApi(
            charts: Ok([for (var i = 1; i <= 12; i++) chartEntry(i)]),
          ),
          size: const Size(412, 915),
        );
        await settle(tester);

        final carousel = tester.widget<CarouselView>(find.byType(CarouselView));
        expect(carousel.onTap, isNull);
        expect(carousel.enableSplash, isFalse);

        final excludeFocuses = tester.widgetList<ExcludeFocus>(
          find.descendant(
            of: find.byType(FadeThroughBranches),
            matching: find.byType(ExcludeFocus, skipOffstage: false),
            skipOffstage: false,
          ),
        );
        expect(
          excludeFocuses.where((w) => w.excluding).length,
          3,
          reason:
              'total ExcludeFocus=${excludeFocuses.length}, '
              'excluding=${excludeFocuses.map((w) => w.excluding).toList()}',
        );

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'REG-001: shell SnackBar clears MiniPlayer on compact & wide, never duplicates across tabs, and avoids Hero collision on push',
    (tester) async {
      for (final size in [const Size(412, 915), const Size(700, 840)]) {
        final api = FakeItunesApi(charts: Ok([chartEntry(1)]));
        final engine = FakePlaybackEngine();
        final c = await pumpApp(
          tester,
          itunes: api,
          engine: engine,
          size: size,
        );
        await engine.playEpisode(testEpisode('f', 1), autoplay: false);
        await settle(tester);

        await tester.tap(find.text('Chart 1').first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.byType(SnackBar), findsOneWidget, reason: '$size');
        final miniRect = tester.getRect(find.byType(MiniPlayer));
        final snackRect = tester.getRect(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.byType(Material),
          ),
        );
        expect(
          snackRect.bottom,
          lessThanOrEqualTo(miniRect.top),
          reason: '$size snack=$snackRect mini=$miniRect',
        );

        // Transparent SnackBar margin must not block MiniPlayer taps.
        await tester.tap(
          find.descendant(
            of: find.byType(MiniPlayer),
            matching: find.byTooltip('Play'),
          ),
        );
        await tester.pump();
        expect(engine.calls, contains('play'));

        // Switching tabs while visible must not duplicate the SnackBar.
        routerOf(c).go(Routes.library);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byType(SnackBar, skipOffstage: false),
          findsOneWidget,
          reason: '$size after tab switch',
        );

        // Pushing a root route while visible must not trigger Hero tag collision.
        unawaited(routerOf(c).push(Routes.settings));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: '$size push settings');
      }
    },
  );

  testWidgets(
    'A11Y-NEW-001: EpisodeScreen single-line notes meet androidTapTargetGuideline in light and dark themes',
    (tester) async {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        final handle = tester.ensureSemantics();
        try {
          const feed = 'https://feeds.test/ep-a11y.xml';
          final ep = Episode(
            id: Episode.idOf(feed, 'short'),
            feedUrl: feed,
            guid: 'short',
            title: 'Short Notes Episode',
            description: 'Short note.',
            audioUrl: 'https://cdn.test/short.mp3',
            duration: const Duration(minutes: 20),
          );
          final repo = FakePodcastRepository()
            ..stale = false
            ..put(const Podcast(feedUrl: feed, title: 'Show'), [ep]);
          final c = await pumpApp(
            tester,
            podcasts: repo,
            store: InMemoryKeyValueStore(onboardingDone: true)
              ..values['theme_mode'] = theme.brightness == Brightness.dark
                  ? 'dark'
                  : 'light',
            size: const Size(412, 915),
          );
          unawaited(routerOf(c).push(Routes.episode(ep.id)));
          await settle(tester);
          await settle(tester);

          expect(find.text('Short note.'), findsOneWidget);
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        } finally {
          handle.dispose();
        }
      }
    },
  );

  testWidgets(
    'MINOR-001: Home & Library grids fit without overflow at edge widths 424dp and 620dp',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final charts = [for (var i = 1; i <= 12; i++) chartEntry(i)];
      final library = FakeLibraryRepository();
      for (var i = 1; i <= 4; i++) {
        await library.subscribe(
          Podcast(
            feedUrl: 'https://feeds.test/edge-$i.xml',
            title: 'Edge Show $i',
            author: 'Author $i',
          ),
        );
      }

      for (final size in [const Size(424, 800), const Size(620, 800)]) {
        final c = await pumpApp(
          tester,
          itunes: FakeItunesApi(charts: Ok(charts)),
          library: library,
          size: size,
        );
        await settle(tester);
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -400),
        );
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'Home @ $size 2x');

        routerOf(c).go(Routes.library);
        await settle(tester);
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'Library @ $size 2x');
      }
    },
  );
}

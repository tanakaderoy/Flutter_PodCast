import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/features/library/data/opml_providers.dart';
import 'package:pod_cast_app/features/library/domain/opml_gateway.dart';
import 'package:pod_cast_app/features/library/domain/opml_service.dart';
import 'package:pod_cast_app/features/sync/data/sync_providers.dart';
import 'package:pod_cast_app/features/sync/domain/sync_repository.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

class _FakeOpmlFileGateway implements OpmlFileGateway {
  Result<String>? nextPick;
  Result<void> nextShare = const Ok(null);
  String? sharedXml;
  String? sharedFileName;
  String? sharedSubject;
  int pickCalls = 0;
  int shareCalls = 0;

  @override
  Future<Result<String>?> pickOpmlContent() async {
    pickCalls++;
    return nextPick;
  }

  @override
  Future<Result<void>> shareOpmlFile(
    String xml, {
    required String fileName,
    required String subject,
  }) async {
    shareCalls++;
    sharedXml = xml;
    sharedFileName = fileName;
    sharedSubject = subject;
    return nextShare;
  }
}

class _CountingSyncRepository implements SyncRepository {
  int scheduleSyncCalls = 0;

  @override
  Stream<SyncStatus> get status => const Stream.empty();

  @override
  Future<void> syncNow() async {}

  @override
  void scheduleSync() {
    scheduleSyncCalls++;
  }
}

class _GatedLibraryRepository extends FakeLibraryRepository {
  Completer<void>? gate;

  @override
  Future<void> subscribe(Podcast podcast) async {
    await gate?.future;
    await super.subscribe(podcast);
  }
}

const _sampleOpml = '''
<opml version="2.0">
  <body>
    <outline title="Show One" xmlUrl="https://feeds.example.com/1.xml" />
    <outline title="Show Two" xmlUrl="https://feeds.example.com/2.xml" />
    <outline title="Bad Link" xmlUrl="javascript:alert(1)" />
  </body>
</opml>''';

Future<void> _settleAsync(WidgetTester tester) async {
  // FakeLibraryRepository uses a broadcast StreamController whose cancel future
  // resolves on the root event loop rather than FakeAsync microtasks.
  await tester.runAsync(pumpEventQueue);
  await tester.pump();
  await tester.runAsync(pumpEventQueue);
  await settle(tester);
}

void main() {
  testWidgets('Library empty state shows Import OPML and imports feeds', (
    tester,
  ) async {
    final gateway = _FakeOpmlFileGateway()..nextPick = const Ok(_sampleOpml);
    final library = FakeLibraryRepository();
    final sync = _CountingSyncRepository();

    await pumpApp(
      tester,
      initialLocation: Routes.library,
      library: library,
      overrides: [
        opmlFileGatewayProvider.overrideWithValue(gateway),
        syncRepositoryProvider.overrideWithValue(sync),
        opmlServiceProvider.overrideWithValue(
          OpmlService(
            library,
            sync,
            parse: (xml) async => const OpmlParser().parse(xml),
          ),
        ),
      ],
    );
    await settle(tester);

    expect(find.text('Import OPML'), findsOneWidget);
    await tester.tap(find.text('Import OPML'));
    await _settleAsync(tester);

    expect(find.text('Import complete'), findsOneWidget);
    expect(find.text('Added 2 shows'), findsOneWidget);
    expect(find.text('1 failed to import'), findsOneWidget);
    expect(find.text('View failed'), findsOneWidget);

    await tester.tap(find.text('View failed'));
    await settle(tester);
    expect(find.text('Bad Link'), findsOneWidget);
    expect(find.text('javascript:alert(1)'), findsOneWidget);
    expect(find.text('Hide failed'), findsOneWidget);

    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(find.text('Show One'), findsOneWidget);
    expect(find.text('Show Two'), findsOneWidget);
    expect(sync.scheduleSyncCalls, 1);
  });

  testWidgets('shows live progress dialog while importing feeds', (
    tester,
  ) async {
    final gateway = _FakeOpmlFileGateway()..nextPick = const Ok(_sampleOpml);
    final gate = Completer<void>();
    final library = _GatedLibraryRepository()..gate = gate;
    final sync = _CountingSyncRepository();

    await pumpApp(
      tester,
      initialLocation: Routes.settings,
      library: library,
      overrides: [
        opmlFileGatewayProvider.overrideWithValue(gateway),
        syncRepositoryProvider.overrideWithValue(sync),
        opmlServiceProvider.overrideWithValue(
          OpmlService(
            library,
            sync,
            parse: (xml) async => const OpmlParser().parse(xml),
          ),
        ),
      ],
    );
    await settle(tester);

    await tester.tap(find.text('Import subscriptions (OPML)'));
    await tester.pump();
    await tester.runAsync(pumpEventQueue);
    await tester.pump();

    expect(find.text('Importing subscriptions'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('0 of 2 subscriptions'), findsOneWidget);

    // Tapping outside must not dismiss the progress dialog.
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    expect(find.text('Importing subscriptions'), findsOneWidget);

    gate.complete();
    await _settleAsync(tester);

    expect(find.text('Importing subscriptions'), findsNothing);
    expect(find.text('Import complete'), findsOneWidget);
    expect(find.text('Added 2 shows'), findsOneWidget);
  });

  testWidgets('canceled pick is silent', (tester) async {
    final gateway = _FakeOpmlFileGateway()..nextPick = null;
    await pumpApp(
      tester,
      initialLocation: Routes.settings,
      overrides: [opmlFileGatewayProvider.overrideWithValue(gateway)],
    );
    await settle(tester);

    await tester.tap(find.text('Import subscriptions (OPML)'));
    await settle(tester);

    expect(gateway.pickCalls, 1);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('parse failure shows floating snackbar', (tester) async {
    final gateway = _FakeOpmlFileGateway()
      ..nextPick = const Ok('<rss><channel /></rss>');
    final library = FakeLibraryRepository();
    final sync = _CountingSyncRepository();

    await pumpApp(
      tester,
      initialLocation: Routes.settings,
      library: library,
      overrides: [
        opmlFileGatewayProvider.overrideWithValue(gateway),
        syncRepositoryProvider.overrideWithValue(sync),
        opmlServiceProvider.overrideWithValue(
          OpmlService(
            library,
            sync,
            parse: (xml) async => const OpmlParser().parse(xml),
          ),
        ),
      ],
    );
    await settle(tester);

    await tester.tap(find.text('Import subscriptions (OPML)'));
    await settle(tester);

    expect(
      find.text("This file isn't a valid OPML subscription list."),
      findsOneWidget,
    );
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('oversized file failure shows floating snackbar', (tester) async {
    final gateway = _FakeOpmlFileGateway()
      ..nextPick = const Err(ResponseTooLargeFailure(5 * 1024 * 1024));
    await pumpApp(
      tester,
      initialLocation: Routes.settings,
      overrides: [opmlFileGatewayProvider.overrideWithValue(gateway)],
    );
    await settle(tester);

    await tester.tap(find.text('Import subscriptions (OPML)'));
    await settle(tester);

    expect(
      find.text('This file is too large to import (max 5 MB).'),
      findsOneWidget,
    );
  });

  testWidgets('empty export shows snackbar without sharing', (tester) async {
    final gateway = _FakeOpmlFileGateway();
    await pumpApp(
      tester,
      initialLocation: Routes.settings,
      overrides: [opmlFileGatewayProvider.overrideWithValue(gateway)],
    );
    await settle(tester);

    await tester.tap(find.text('Export subscriptions (OPML)'));
    await _settleAsync(tester);

    expect(find.text('No shows to export yet.'), findsOneWidget);
    expect(gateway.shareCalls, 0);
  });

  testWidgets('export shares OPML 2.0 file with subscriptions', (tester) async {
    final gateway = _FakeOpmlFileGateway();
    final library = FakeLibraryRepository()
      ..subscribed['https://feeds.example.com/a.xml'] = const Podcast(
        feedUrl: 'https://feeds.example.com/a.xml',
        title: 'Exported Show',
      );
    await pumpApp(
      tester,
      initialLocation: Routes.settings,
      library: library,
      overrides: [opmlFileGatewayProvider.overrideWithValue(gateway)],
    );
    await settle(tester);

    await tester.tap(find.text('Export subscriptions (OPML)'));
    await _settleAsync(tester);

    expect(gateway.shareCalls, 1);
    expect(gateway.sharedFileName, 'podcasts.opml');
    expect(gateway.sharedSubject, 'Podcast subscriptions (OPML)');
    expect(gateway.sharedXml, contains('Exported Show'));
    expect(gateway.sharedXml, contains('https://feeds.example.com/a.xml'));
  });

  testWidgets(
    'Settings OPML tiles work in dark mode, 2x text scale, narrow/wide, a11y',
    (tester) async {
      final store = InMemoryKeyValueStore(onboardingDone: true);
      await store.setString('theme_mode', ThemeMode.dark.name);
      final gateway = _FakeOpmlFileGateway();

      // Narrow width + 2x text scale + dark mode.
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await pumpApp(
        tester,
        initialLocation: Routes.settings,
        store: store,
        size: const Size(360, 800),
        overrides: [opmlFileGatewayProvider.overrideWithValue(gateway)],
      );
      await settle(tester);

      expect(find.text('Import subscriptions (OPML)'), findsOneWidget);
      expect(find.text('Export subscriptions (OPML)'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      // Wide layout (> 600dp).
      tester.view.physicalSize = const Size(900, 800);
      await settle(tester);
      expect(find.text('Import subscriptions (OPML)'), findsOneWidget);
      expect(find.text('Export subscriptions (OPML)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

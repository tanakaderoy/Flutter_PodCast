import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/network/connectivity_provider.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/ui/components/offline_banner.dart';
import 'package:podcast_core/podcast_core.dart';

import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';

void main() {
  testWidgets(
    'OfflineBanner appears on NetworkFailure, opens Library Downloads tab, and clears when online',
    (tester) async {
      final api = FakeItunesApi(charts: const Err(NetworkFailure('offline')));
      final c = await pumpApp(tester, itunes: api);
      await settle(tester);

      expect(c.read(isOfflineProvider), isTrue);
      expect(find.byType(OfflineBanner), findsWidgets);
      expect(find.text("You're offline · Showing downloads"), findsWidgets);
      expect(find.widgetWithText(TextButton, 'Downloads'), findsWidgets);

      await tester.tap(find.widgetWithText(TextButton, 'Downloads').first);
      await settle(tester);
      expect(
        routerOf(c).routerDelegate.currentConfiguration.uri.path,
        Routes.library,
      );
      expect(c.read(libraryTabProvider), LibraryTab.downloads);

      // Going online removes the banner.
      c.read(isOfflineProvider.notifier).markOnline();
      await settle(tester);
      expect(find.text("You're offline · Showing downloads"), findsNothing);
    },
  );

  testWidgets('OfflineBanner fits narrow screen at 2x text scale', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await pumpApp(
      tester,
      size: const Size(320, 640),
      itunes: FakeItunesApi(charts: const Err(NetworkFailure('offline'))),
    );
    await settle(tester);

    expect(find.text("You're offline · Showing downloads"), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

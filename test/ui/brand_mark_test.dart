import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/network/http_providers.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/core/theme/app_theme.dart';
import 'package:pod_cast_app/features/settings/data/settings_providers.dart';
import 'package:pod_cast_app/l10n/gen/app_localizations.dart';
import 'package:pod_cast_app/ui/components/brand_mark.dart';

import '../helpers/pump_app.dart';

void main() {
  testWidgets(
    'TanakaCastMark and badges render across light, dark, high-contrast, and wallpaper themes',
    (tester) async {
      final themes = <String, ThemeData>{
        'light': AppTheme.light(),
        'dark': AppTheme.dark(),
        'highContrastLight': AppTheme.light(highContrast: true),
        'highContrastDark': AppTheme.dark(highContrast: true),
        'wallpaperLight': AppTheme.light(
          dynamicPrimary: const Color(0xFF006E1C),
        ),
        'wallpaperDark': AppTheme.dark(dynamicPrimary: const Color(0xFF006E1C)),
      };

      for (final entry in themes.entries) {
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: entry.value,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(
                body: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TanakaCastMark(size: 32),
                    TanakaCastMark.badge(
                      size: 48,
                      shape: BrandBadgeShape.roundedSquare,
                      semanticLabel: 'TanakaCast badge',
                    ),
                    TanakaCastMark.badge(
                      size: 64,
                      shape: BrandBadgeShape.circle,
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull, reason: entry.key);
          expect(find.byType(TanakaCastMark), findsNWidgets(3));
          expect(find.bySemanticsLabel('TanakaCast badge'), findsOneWidget);
        } finally {
          handle.dispose();
        }
      }
    },
  );

  testWidgets('TanakaCastWordmark fits at 320dp and 2.0x text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          appBar: AppBar(title: const TanakaCastWordmark()),
          body: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('TanakaCast'), findsOneWidget);
    expect(find.byType(TanakaCastMark), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'WelcomeScreen displays TanakaCast branding and meets accessibility guidelines',
    (tester) async {
      for (final mode in ['light', 'dark']) {
        final handle = tester.ensureSemantics();
        try {
          await pumpApp(
            tester,
            store: InMemoryKeyValueStore(
              onboardingDone: false,
              values: {'theme_mode': mode},
            ),
            size: const Size(412, 915),
          );
          await settle(tester);
          await tester.pump(const Duration(milliseconds: 400));

          expect(find.text('TanakaCast'), findsOneWidget);
          expect(find.text('Your shows, always ready.'), findsOneWidget);
          expect(find.byType(TanakaCastMark), findsOneWidget);

          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(
            tester,
            meetsGuideline(textContrastGuideline),
            reason: 'WelcomeScreen mode=$mode',
          );
        } finally {
          handle.dispose();
        }
      }

      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(
        tester,
        store: InMemoryKeyValueStore(onboardingDone: false),
        size: const Size(360, 640),
      );
      await settle(tester);

      expect(find.text('TanakaCast'), findsOneWidget);
      expect(find.text('Your shows, always ready.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'HomeScreen shows TanakaCastWordmark on compact and NavigationRail shows mark on wide',
    (tester) async {
      await pumpApp(tester, size: const Size(412, 892));
      await settle(tester);

      expect(find.byType(TanakaCastWordmark), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('TanakaCast'),
        ),
        findsOneWidget,
      );

      await pumpApp(tester, size: const Size(840, 892));
      await settle(tester);

      final rail = find.byType(NavigationRail);
      expect(rail, findsOneWidget);
      expect(
        find.descendant(of: rail, matching: find.byType(TanakaCastMark)),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Settings About shows TanakaCast header, tagline, and LicensePage mark',
    (tester) async {
      await pumpApp(
        tester,
        initialLocation: '/settings',
        overrides: [
          wallpaperColorsSupportedProvider.overrideWith((_) async => false),
          appVersionProvider.overrideWith((_) async => '2.4.1'),
        ],
      );
      await settle(tester);

      await tester.scrollUntilVisible(
        find.text('Offline-first podcast player'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('TanakaCast'), findsOneWidget);
      expect(find.text('Offline-first podcast player'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Open-source licenses'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open-source licenses'));
      await settle(tester);

      final licensePage = find.byType(LicensePage);
      expect(licensePage, findsOneWidget);
      expect(
        find.descendant(of: licensePage, matching: find.byType(TanakaCastMark)),
        findsOneWidget,
      );
    },
  );

  testWidgets('MaterialApp.onGenerateTitle resolves to TanakaCast', (
    tester,
  ) async {
    await pumpApp(tester);
    await settle(tester);

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    final ctx = tester.element(find.byType(Scaffold).first);
    expect(app.onGenerateTitle!(ctx), 'TanakaCast');
  });

  test('kUserAgent starts with TanakaCast/', () {
    expect(kUserAgent, startsWith('TanakaCast/'));
  });
}

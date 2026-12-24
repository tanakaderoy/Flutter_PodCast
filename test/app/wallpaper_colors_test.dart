import 'dart:typed_data';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';
import 'package:pod_cast_app/core/theme/app_theme.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_screen.dart';

import '../helpers/pump_app.dart';

/// Primaries of the fake wallpaper (tones 40 and 80 of its first palette),
/// far from the brand blue.
const _lightSeed = Color(0xFF006E1C);
const _darkSeed = Color(0xFF78DC77);

/// What Android sends: five tonal palettes of 13 tones each.
Int32List _palette(Color tone40, Color tone80) => Int32List.fromList([
  for (var palette = 0; palette < 5; palette++)
    for (var tone = 0; tone < 13; tone++)
      (tone == 8 ? tone80 : tone40).toARGB32(),
]);

/// Stands in for the platform side of dynamic_color.
class _Wallpaper {
  _Wallpaper(WidgetTester tester, {this.palette}) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      DynamicColorPlugin.channel,
      (call) async {
        calls++;
        return palette;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        DynamicColorPlugin.channel,
        null,
      ),
    );
  }

  Int32List? palette;
  int calls = 0;
}

Color _primary(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(Scaffold).last)).colorScheme.primary;

Color _expected(Brightness brightness, [Color? seed]) =>
    AppTheme.scheme(brightness, dynamicPrimary: seed).primary;

Future<void> _resume(WidgetTester tester) async {
  for (final state in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  // Once for the platform's answer, once for the theme animation.
  await settle(tester);
  await settle(tester);
}

void main() {
  testWidgets('the toggle swaps the theme without rebuilding the app', (
    tester,
  ) async {
    _Wallpaper(tester, palette: _palette(_lightSeed, _darkSeed));
    final c = await pumpApp(
      tester,
      initialLocation: '/settings',
      size: const Size(840, 892),
    );
    await settle(tester);
    await tester.tap(find.text('Appearance'));
    await settle(tester);

    final router = find.byWidgetPredicate((w) => w is Router);
    final routerState = tester.state(router);
    final settingsState = tester.state(find.byType(SettingsScreen));
    final appearance = c.read(appearanceProvider.notifier);

    for (final (mode, brightness, seed) in [
      (ThemeMode.light, Brightness.light, _lightSeed),
      (ThemeMode.dark, Brightness.dark, _darkSeed),
    ]) {
      await appearance.setThemeMode(mode);
      await settle(tester);
      expect(_primary(tester), _expected(brightness));

      await tester.tap(find.text('Use wallpaper colors'));
      await settle(tester);
      expect(_primary(tester), _expected(brightness, seed));
      expect(_primary(tester), isNot(_expected(brightness)));

      await tester.tap(find.text('Use wallpaper colors'));
      await settle(tester);
      expect(_primary(tester), _expected(brightness));
    }

    expect(tester.state(router), same(routerState));
    expect(tester.state(find.byType(SettingsScreen)), same(settingsState));
    // Still on the chosen category.
    expect(find.text('Use wallpaper colors'), findsOneWidget);
  });

  testWidgets('the plugin is not called while the setting is off', (
    tester,
  ) async {
    final wallpaper = _Wallpaper(
      tester,
      palette: _palette(_lightSeed, _darkSeed),
    );
    await pumpApp(tester);
    await settle(tester);
    await _resume(tester);

    expect(wallpaper.calls, 0);
  });

  testWidgets('a changed wallpaper is picked up on resume', (tester) async {
    const red = Color(0xFFBA1A1A);
    final wallpaper = _Wallpaper(
      tester,
      palette: _palette(_lightSeed, _darkSeed),
    );
    await pumpApp(
      tester,
      store: InMemoryKeyValueStore(
        onboardingDone: true,
        values: {'use_wallpaper_colors': true, 'theme_mode': 'light'},
      ),
    );
    await settle(tester);
    expect(_primary(tester), _expected(Brightness.light, _lightSeed));

    wallpaper.palette = _palette(red, red);
    await _resume(tester);
    expect(_primary(tester), _expected(Brightness.light, red));
  });

  testWidgets('brand colors are used when there is no palette', (tester) async {
    final wallpaper = _Wallpaper(tester);
    await pumpApp(
      tester,
      store: InMemoryKeyValueStore(
        onboardingDone: true,
        values: {'use_wallpaper_colors': true, 'theme_mode': 'light'},
      ),
    );
    await settle(tester);

    expect(wallpaper.calls, greaterThan(0));
    expect(_primary(tester), _expected(Brightness.light));
    expect(tester.takeException(), isNull);
  });
}

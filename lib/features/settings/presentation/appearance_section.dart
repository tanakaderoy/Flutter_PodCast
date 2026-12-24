import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/settings/data/settings_providers.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_section_card.dart';

/// Theme mode and optional dynamic wallpaper colors.
class AppearanceSection extends ConsumerWidget {
  const AppearanceSection({super.key, this.compact = true});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final appearance = ref.watch(appearanceProvider);
    final wallpaperSupported =
        ref.watch(wallpaperColorsSupportedProvider).value ?? false;
    final largeText = MediaQuery.textScalerOf(context).scale(1.0) > 1.3;
    final horizontal = SettingsSectionCard.innerHorizontalPadding(
      compact: compact,
    );

    void setTheme(ThemeMode mode) {
      if (mode == appearance.themeMode) return;
      unawaited(AppHaptics.selectionClick());
      unawaited(ref.read(appearanceProvider.notifier).setThemeMode(mode));
    }

    return SettingsSectionCard(
      title: l10n.settingsSectionAppearance,
      compact: compact,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.dark_mode_outlined),
              title: Text(l10n.settingsThemeTitle),
            ),
            Semantics(
              container: true,
              label: l10n.settingsThemeTitle,
              child: largeText
                  ? RadioGroup<ThemeMode>(
                      groupValue: appearance.themeMode,
                      onChanged: (mode) {
                        if (mode != null) setTheme(mode);
                      },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          RadioListTile<ThemeMode>(
                            value: ThemeMode.system,
                            title: Text(l10n.settingsThemeSystem),
                          ),
                          RadioListTile<ThemeMode>(
                            value: ThemeMode.light,
                            title: Text(l10n.settingsThemeLight),
                          ),
                          RadioListTile<ThemeMode>(
                            value: ThemeMode.dark,
                            title: Text(l10n.settingsThemeDark),
                          ),
                        ],
                      ),
                    )
                  : Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontal,
                        0,
                        horizontal,
                        Space.md,
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<ThemeMode>(
                          segments: [
                            ButtonSegment(
                              value: ThemeMode.system,
                              label: Text(l10n.settingsThemeSystem),
                            ),
                            ButtonSegment(
                              value: ThemeMode.light,
                              label: Text(l10n.settingsThemeLight),
                            ),
                            ButtonSegment(
                              value: ThemeMode.dark,
                              label: Text(l10n.settingsThemeDark),
                            ),
                          ],
                          selected: {appearance.themeMode},
                          onSelectionChanged: (s) => setTheme(s.first),
                        ),
                      ),
                    ),
            ),
          ],
        ),
        if (wallpaperSupported)
          SwitchListTile(
            secondary: const Icon(Icons.palette_outlined),
            title: Text(l10n.settingsWallpaperColorsTitle),
            subtitle: Text(l10n.settingsWallpaperColorsSubtitle),
            value: appearance.useWallpaperColors,
            onChanged: (value) {
              unawaited(AppHaptics.selectionClick());
              unawaited(
                ref
                    .read(appearanceProvider.notifier)
                    .setUseWallpaperColors(value),
              );
            },
          ),
      ],
    );
  }
}

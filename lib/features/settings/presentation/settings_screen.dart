import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/library/presentation/opml_settings_section.dart';

/// Settings (#12). Foundation: account entry and theme mode.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider);
    final l10n = context.l10n;
    final largeText = MediaQuery.textScalerOf(context).scale(1.0) > 1.3;
    final setTheme = ref.read(appearanceProvider.notifier).setThemeMode;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: Text(l10n.settingsAccountTitle),
            subtitle: Text(l10n.settingsAccountSubtitle),
            onTap: () => context.push(Routes.account),
          ),
          ListTile(
            leading: const Icon(Icons.dark_mode_outlined),
            title: Semantics(
              header: true,
              child: Text(l10n.settingsThemeTitle),
            ),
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
                    padding: const EdgeInsets.fromLTRB(
                      Space.lg,
                      0,
                      Space.lg,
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
          const OpmlSettingsSection(),
          AboutListTile(
            icon: const Icon(Icons.info_outline_rounded),
            applicationName: l10n.appTitle,
          ),
        ],
      ),
    );
  }
}

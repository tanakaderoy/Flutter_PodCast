import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';

/// Settings (#12). Foundation: account entry and theme mode.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.settingsTitle)),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: Text(context.l10n.settingsAccountTitle),
            subtitle: Text(context.l10n.settingsAccountSubtitle),
            onTap: () => context.push(Routes.account),
          ),
          ListTile(
            leading: const Icon(Icons.dark_mode_outlined),
            title: Text(context.l10n.settingsThemeTitle),
            subtitle: SegmentedButton<ThemeMode>(
              segments: [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text(context.l10n.settingsThemeSystem),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  label: Text(context.l10n.settingsThemeLight),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  label: Text(context.l10n.settingsThemeDark),
                ),
              ],
              selected: {appearance.themeMode},
              onSelectionChanged: (s) =>
                  ref.read(appearanceProvider.notifier).setThemeMode(s.first),
            ),
          ),
          AboutListTile(
            icon: const Icon(Icons.info_outline_rounded),
            applicationName: context.l10n.appTitle,
          ),
        ],
      ),
    );
  }
}

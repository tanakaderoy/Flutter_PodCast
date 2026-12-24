import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';

/// Settings (#12). Foundation: account entry and theme mode.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: const Text('Account'),
            subtitle: const Text('Optional sign-in to sync your shows'),
            onTap: () => context.push(Routes.account),
          ),
          ListTile(
            leading: const Icon(Icons.dark_mode_outlined),
            title: const Text('Theme'),
            subtitle: SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(value: ThemeMode.system, label: Text('System')),
                ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
              ],
              selected: {appearance.themeMode},
              onSelectionChanged: (s) =>
                  ref.read(appearanceProvider.notifier).setThemeMode(s.first),
            ),
          ),
          const AboutListTile(
            icon: Icon(Icons.info_outline_rounded),
            applicationName: 'Podcasts',
          ),
        ],
      ),
    );
  }
}

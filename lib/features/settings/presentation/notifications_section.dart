import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_section_card.dart';

/// Notification preference toggles (ready for #9 background refresh).
class NotificationsSection extends ConsumerWidget {
  const NotificationsSection({super.key, this.compact = true});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final behavior = ref.watch(appBehaviorSettingsProvider);

    return SettingsSectionCard(
      title: l10n.settingsSectionNotifications,
      compact: compact,
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.notifications_outlined),
          title: Text(l10n.settingsNotifyNewEpisodesTitle),
          subtitle: Text(l10n.settingsNotifyNewEpisodesSubtitle),
          value: behavior.notifyNewEpisodes,
          onChanged: (value) {
            unawaited(AppHaptics.selectionClick());
            unawaited(
              ref
                  .read(appBehaviorSettingsProvider.notifier)
                  .setNotifyNewEpisodes(value),
            );
          },
        ),
      ],
    );
  }
}

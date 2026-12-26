import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_section_card.dart';
import 'package:pod_cast_app/ui/components/haptic_controls.dart';

/// Motion and haptic feedback preferences.
class AccessibilitySection extends ConsumerWidget {
  const AccessibilitySection({super.key, this.compact = true});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final appearance = ref.watch(appearanceProvider);
    final behavior = ref.watch(appBehaviorSettingsProvider);

    return SettingsSectionCard(
      title: l10n.settingsSectionAccessibility,
      compact: compact,
      children: [
        HapticSwitchListTile(
          secondary: const Icon(Icons.motion_photos_off_outlined),
          title: Text(l10n.settingsReduceAnimationsTitle),
          subtitle: Text(l10n.settingsReduceAnimationsSubtitle),
          value: appearance.reduceAnimations,
          onChanged: (value) {
            unawaited(
              ref.read(appearanceProvider.notifier).setReduceAnimations(value),
            );
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.vibration_rounded),
          title: Text(l10n.settingsHapticFeedbackTitle),
          subtitle: Text(l10n.settingsHapticFeedbackSubtitle),
          value: behavior.hapticFeedback,
          onChanged: (value) async {
            await ref
                .read(appBehaviorSettingsProvider.notifier)
                .setHapticFeedback(value);
            // Not a HapticSwitchListTile: feedback only once it is back on.
            if (value) unawaited(AppHaptics.toggle());
          },
        ),
      ],
    );
  }
}

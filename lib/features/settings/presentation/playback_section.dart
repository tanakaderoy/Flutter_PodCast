import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/theme/typography.dart';
import 'package:pod_cast_app/features/player/presentation/audio_effect_switches.dart';
import 'package:pod_cast_app/features/player/presentation/speed_providers.dart';
import 'package:pod_cast_app/features/player/presentation/speed_sheet.dart';
import 'package:pod_cast_app/features/settings/presentation/format_playback_speed.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_section_card.dart';

/// Skip intervals, default playback speed, skip silence and volume boost.
///
/// Ticket #11 (resume rewind, sleep timer defaults) extends this section.
class PlaybackSection extends ConsumerWidget {
  const PlaybackSection({super.key, this.compact = true});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final playback = ref.watch(playbackSettingsProvider);
    final controller = ref.read(playbackSettingsProvider.notifier);

    return SettingsSectionCard(
      title: l10n.settingsSectionPlayback,
      compact: compact,
      children: [
        ListTile(
          leading: const Icon(Icons.replay_rounded),
          title: Text(l10n.settingsSkipBackTitle),
          trailing: _ValueChevron(
            label: l10n.settingsSkipSecondsValue(playback.skipBackSeconds),
          ),
          onTap: () => unawaited(
            _showSkipSheet(
              context,
              title: l10n.settingsSkipBackTitle,
              options: kSkipBackOptions,
              selected: playback.skipBackSeconds,
              onSelected: controller.setSkipBackSeconds,
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.forward_rounded),
          title: Text(l10n.settingsSkipForwardTitle),
          trailing: _ValueChevron(
            label: l10n.settingsSkipSecondsValue(playback.skipForwardSeconds),
          ),
          onTap: () => unawaited(
            _showSkipSheet(
              context,
              title: l10n.settingsSkipForwardTitle,
              options: kSkipForwardOptions,
              selected: playback.skipForwardSeconds,
              onSelected: controller.setSkipForwardSeconds,
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.speed_rounded),
          title: Text(l10n.settingsPlaybackSpeedTitle),
          trailing: _ValueChevron(
            label: l10n.settingsPlaybackSpeedValue(
              formatPlaybackSpeed(playback.playbackSpeed),
            ),
          ),
          onTap: () => unawaited(showSpeedSheet(context)),
        ),
        if (ref.watch(audioEffectsSupportedProvider)) ...[
          const SkipSilenceSwitch(),
          const VolumeBoostSwitch(),
        ],
        // #11 extends playback with resume rewind and sleep timer defaults.
        SwitchListTile(
          secondary: const Icon(Icons.queue_music_rounded),
          title: Text(l10n.settingsContinuousPlaybackTitle),
          subtitle: Text(l10n.settingsContinuousPlaybackSubtitle),
          value: playback.continuousPlayback,
          onChanged: (value) {
            unawaited(AppHaptics.selectionClick());
            unawaited(controller.setContinuousPlayback(value));
          },
        ),
      ],
    );
  }
}

class _ValueChevron extends StatelessWidget {
  const _ValueChevron({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        label,
        style: context.text.bodyMedium?.copyWith(
          color: context.colors.onSurfaceVariant,
          fontFeatures: tabular,
        ),
      ),
      const SizedBox(width: Space.xs),
      Icon(Icons.chevron_right_rounded, color: context.colors.onSurfaceVariant),
    ],
  );
}

Future<void> _showSkipSheet(
  BuildContext context, {
  required String title,
  required List<int> options,
  required int selected,
  required Future<void> Function(int seconds) onSelected,
}) => showModalBottomSheet<void>(
  context: context,
  anchorPoint: foldAnchorPoint,
  isScrollControlled: true,
  builder: (sheetContext) {
    final l10n = sheetContext.l10n;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.xl,
                0,
                Space.xl,
                Space.sm,
              ),
              child: Semantics(
                header: true,
                child: Text(title, style: sheetContext.text.titleLarge),
              ),
            ),
            RadioGroup<int>(
              groupValue: selected,
              onChanged: (value) {
                if (value == null) return;
                unawaited(AppHaptics.selectionClick());
                unawaited(onSelected(value));
                Navigator.of(sheetContext).pop();
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final seconds in options)
                    RadioListTile<int>(
                      value: seconds,
                      title: Text(l10n.settingsSkipSecondsLabel(seconds)),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  },
);

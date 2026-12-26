import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/theme/typography.dart';
import 'package:pod_cast_app/features/settings/presentation/format_playback_speed.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_section_card.dart';

/// Skip intervals and default playback speed.
///
/// Tickets #10 (skip silence, volume boost) and #11 (resume rewind, sleep
/// timer defaults) extend this section.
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
          onTap: () => unawaited(_showSpeedSheet(context)),
        ),
        // #10 extends playback with skip silence and volume boost toggles.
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

Future<void> _showSpeedSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      anchorPoint: foldAnchorPoint,
      isScrollControlled: true,
      builder: (_) => const _PlaybackSpeedSheet(),
    );

class _PlaybackSpeedSheet extends ConsumerWidget {
  const _PlaybackSpeedSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final speed = ref.watch(playbackSettingsProvider).playbackSpeed;
    final controller = ref.read(playbackSettingsProvider.notifier);
    final formatted = l10n.settingsPlaybackSpeedValue(
      formatPlaybackSpeed(speed),
    );
    final divisions = ((kMaxPlaybackSpeed - kMinPlaybackSpeed) / 0.05).round();

    void update(double value) {
      unawaited(controller.setPlaybackSpeed(value));
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      l10n.settingsPlaybackSpeedTitle,
                      style: context.text.titleLarge,
                    ),
                  ),
                ),
                if ((speed - 1.0).abs() > 0.001)
                  TextButton(
                    onPressed: () {
                      unawaited(AppHaptics.selectionClick());
                      update(1.0);
                    },
                    child: Text(l10n.settingsResetAction),
                  ),
              ],
            ),
            const SizedBox(height: Space.md),
            Center(
              child: Text(
                formatted,
                style: context.text.displaySmall?.copyWith(
                  color: context.colors.primary,
                  fontFeatures: tabular,
                ),
              ),
            ),
            const SizedBox(height: Space.sm),
            // Merged so that the slider node itself carries the name. No value
            // bubble (it would be merged into the name); the readout above
            // already shows the value.
            MergeSemantics(
              child: Semantics(
                label: l10n.settingsPlaybackSpeedSliderLabel,
                child: Slider(
                  value: speed.clamp(kMinPlaybackSpeed, kMaxPlaybackSpeed),
                  min: kMinPlaybackSpeed,
                  max: kMaxPlaybackSpeed,
                  divisions: divisions,
                  semanticFormatterCallback: (value) => l10n
                      .settingsPlaybackSpeedValue(formatPlaybackSpeed(value)),
                  onChangeStart: (_) => unawaited(AppHaptics.selectionClick()),
                  onChanged: update,
                ),
              ),
            ),
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              alignment: WrapAlignment.center,
              children: [
                for (final preset in kPlaybackSpeedPresets)
                  ChoiceChip(
                    label: Text(
                      l10n.settingsPlaybackSpeedValue(
                        formatPlaybackSpeed(preset),
                      ),
                      style: const TextStyle(fontFeatures: tabular),
                    ),
                    selected: (speed - preset).abs() < 0.001,
                    onSelected: (_) {
                      unawaited(AppHaptics.selectionClick());
                      update(preset);
                    },
                  ),
              ],
            ),
            const SizedBox(height: Space.xl),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.settingsDoneAction),
            ),
          ],
        ),
      ),
    );
  }
}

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
import 'package:pod_cast_app/features/settings/presentation/format_playback_speed.dart';
import 'package:pod_cast_app/ui/components/haptic_controls.dart';

/// Opens the playback speed picker: for the show at [feedUrl], with a choice
/// between its own speed and the default, or for the default alone.
/// [showEffects] adds skip silence and volume boost where they are supported.
///
/// Watch `showSpeedProvider` for [feedUrl] where this is opened from, so the
/// sheet starts with the right choice.
Future<void> showSpeedSheet(
  BuildContext context, {
  String? feedUrl,
  bool showEffects = false,
}) => showModalBottomSheet<void>(
  context: context,
  anchorPoint: foldAnchorPoint,
  useRootNavigator: true,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) => _SpeedSheet(feedUrl: feedUrl, showEffects: showEffects),
);

class _SpeedSheet extends ConsumerStatefulWidget {
  const _SpeedSheet({required this.feedUrl, required this.showEffects});

  final String? feedUrl;
  final bool showEffects;

  @override
  ConsumerState<_SpeedSheet> createState() => _SpeedSheetState();
}

class _SpeedSheetState extends ConsumerState<_SpeedSheet> {
  /// What was picked here, shown at once while it is being stored.
  double? _pickedSpeed;
  bool? _pickedOwn;

  void _pick(double speed, {required bool own}) {
    final picked = normalizePlaybackSpeed(speed);
    setState(() {
      _pickedSpeed = picked;
      _pickedOwn = own;
    });
    final controller = ref.read(speedControllerProvider);
    unawaited(
      own
          ? controller.setForShow(widget.feedUrl!, picked)
          : controller.setDefault(picked),
    );
  }

  void _pickScope({required bool own, required double current}) {
    if (own) return _pick(current, own: true);
    setState(() {
      _pickedSpeed = ref.read(playbackSettingsProvider).playbackSpeed;
      _pickedOwn = false;
    });
    unawaited(
      ref.read(speedControllerProvider).setForShow(widget.feedUrl!, null),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final feedUrl = widget.feedUrl;
    final defaultSpeed = ref.watch(
      playbackSettingsProvider.select((s) => s.playbackSpeed),
    );
    final showSpeed = feedUrl == null
        ? null
        : ref.watch(showSpeedProvider(feedUrl)).value;
    final own = _pickedOwn ?? showSpeed != null;
    final speed = _pickedSpeed ?? showSpeed ?? defaultSpeed;
    String label(double value) =>
        l10n.settingsPlaybackSpeedValue(formatPlaybackSpeed(value));
    final effects =
        widget.showEffects && ref.watch(audioEffectsSupportedProvider);

    return SafeArea(
      top: false,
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
                      feedUrl == null
                          ? l10n.settingsPlaybackSpeedTitle
                          : l10n.speedTitle,
                      style: context.text.titleLarge,
                    ),
                  ),
                ),
                // Keeps its space, so nothing below moves when it appears.
                Visibility(
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  visible: (speed - 1.0).abs() > 0.001,
                  child: TextButton(
                    onPressed: () {
                      unawaited(AppHaptics.tap());
                      _pick(1, own: own);
                    },
                    child: Text(l10n.settingsResetAction),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.md),
            Center(
              child: Text(
                label(speed),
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
                  value: speed,
                  min: kMinPlaybackSpeed,
                  max: kMaxPlaybackSpeed,
                  divisions:
                      ((kMaxPlaybackSpeed - kMinPlaybackSpeed) /
                              kPlaybackSpeedStep)
                          .round(),
                  semanticFormatterCallback: label,
                  onChangeStart: (_) => unawaited(AppHaptics.tick()),
                  onChanged: (value) => _pick(value, own: own),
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
                  HapticChoiceChip(
                    label: Text(
                      label(preset),
                      style: const TextStyle(fontFeatures: tabular),
                    ),
                    selected: (speed - preset).abs() < 0.001,
                    onSelected: (_) => _pick(preset, own: own),
                  ),
              ],
            ),
            if (feedUrl != null) ...[
              const SizedBox(height: Space.xl),
              HapticSegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: true, label: Text(l10n.speedScopeShow)),
                  ButtonSegment(value: false, label: Text(l10n.speedScopeAll)),
                ],
                selected: {own},
                onSelectionChanged: (selected) =>
                    _pickScope(own: selected.single, current: speed),
              ),
              const SizedBox(height: Space.sm),
              // Both take up space, so the sheet keeps its height.
              Stack(
                alignment: Alignment.topCenter,
                children: [
                  for (final show in [true, false])
                    Visibility(
                      maintainSize: true,
                      maintainAnimation: true,
                      maintainState: true,
                      visible: own == show,
                      child: Text(
                        show ? l10n.speedScopeShowHint : l10n.speedScopeAllHint,
                        textAlign: TextAlign.center,
                        style: context.text.bodySmall?.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ],
            if (effects) ...[
              const SizedBox(height: Space.md),
              ListTileTheme.merge(
                contentPadding: EdgeInsets.zero,
                child: const Column(
                  children: [SkipSilenceSwitch(), VolumeBoostSwitch()],
                ),
              ),
            ],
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

/// The speed of the show at [feedUrl], opening the picker.
class ShowSpeedTile extends ConsumerWidget {
  const ShowSpeedTile({super.key, required this.feedUrl, this.contentPadding});

  final String feedUrl;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final own = ref.watch(showSpeedProvider(feedUrl)).value;
    final defaultSpeed = ref.watch(
      playbackSettingsProvider.select((s) => s.playbackSpeed),
    );
    final value = l10n.settingsPlaybackSpeedValue(
      formatPlaybackSpeed(own ?? defaultSpeed),
    );
    return ListTile(
      contentPadding: contentPadding,
      leading: const Icon(Icons.speed_rounded),
      title: Text(l10n.speedTitle),
      subtitle: Text(
        own == null ? l10n.podcastSettingsUseDefault(value) : value,
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => unawaited(showSpeedSheet(context, feedUrl: feedUrl)),
    );
  }
}

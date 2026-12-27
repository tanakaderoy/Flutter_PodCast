import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/theme/typography.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:pod_cast_app/features/player/domain/sleep_timer.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/ui/components/haptic_controls.dart';

const kSleepTimerPresets = [5, 15, 30, 45, 60];
const kSleepTimerExtension = Duration(minutes: 5);

/// The custom slider, in minutes.
const _customStep = 5;
const _customMax = 120;
const _customDefault = 20;

/// Opens the sleep timer picker (DESIGN_SYSTEM 8.10).
Future<void> showSleepTimerSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      anchorPoint: foldAnchorPoint,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => const _SleepTimerSheet(),
    );

class _SleepTimerSheet extends ConsumerStatefulWidget {
  const _SleepTimerSheet();

  @override
  ConsumerState<_SleepTimerSheet> createState() => _SleepTimerSheetState();
}

class _SleepTimerSheetState extends ConsumerState<_SleepTimerSheet> {
  /// Minutes under the thumb of the custom slider while it is dragged.
  double? _dragged;

  void _set(int minutes) => ref
      .read(playbackEngineProvider)
      .setSleepTimer(Duration(minutes: minutes));

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final engine = ref.read(playbackEngineProvider);
    final timer = ref.watch(sleepTimerProvider).value;
    final total = timer?.total;
    final custom =
        _dragged ??
        (total == null
            ? _customDefault.toDouble()
            : (total.inSeconds / 60).clamp(_customStep, _customMax).toDouble());
    String minutes(double value) =>
        formatMinutes(l10n, Duration(minutes: value.round()));

    // Every control is always there, so nothing moves when a timer starts,
    // counts down or ends.
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(l10n.sleepTimerTitle, style: context.text.titleLarge),
            ),
            const SizedBox(height: Space.md),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                switch (timer) {
                  null => l10n.sleepTimerOff,
                  SleepTimer(:final remaining?) => formatClock(remaining),
                  _ => l10n.sleepTimerEndOfEpisode,
                },
                maxLines: 1,
                style: context.text.displaySmall?.copyWith(
                  color: context.colors.primary,
                  fontFeatures: tabular,
                ),
              ),
            ),
            const SizedBox(height: Space.sm),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: Space.sm,
              children: [
                TextButton(
                  onPressed: timer == null
                      ? null
                      : () {
                          unawaited(AppHaptics.tap());
                          engine.cancelSleepTimer();
                        },
                  child: Text(l10n.sleepTimerTurnOff),
                ),
                FilledButton.tonal(
                  onPressed: timer?.remaining == null
                      ? null
                      : () {
                          unawaited(AppHaptics.tap());
                          engine.extendSleepTimer(kSleepTimerExtension);
                        },
                  child: Text(
                    l10n.sleepTimerExtend(kSleepTimerExtension.inMinutes),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.md),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              alignment: WrapAlignment.center,
              children: [
                for (final preset in kSleepTimerPresets)
                  HapticChoiceChip(
                    label: Text(l10n.durationMinutes(preset)),
                    selected: total == Duration(minutes: preset),
                    onSelected: (selected) {
                      // Picking the same length again starts over; the chip
                      // itself only confirms a change.
                      if (!selected) unawaited(AppHaptics.tap());
                      _set(preset);
                    },
                  ),
                HapticChoiceChip(
                  label: Text(l10n.sleepTimerEndOfEpisode),
                  selected: timer?.isEndOfEpisode ?? false,
                  onSelected: (_) => engine.sleepAtEndOfEpisode(),
                ),
              ],
            ),
            const SizedBox(height: Space.lg),
            ExcludeSemantics(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.sleepTimerCustom,
                      style: context.text.titleSmall,
                    ),
                  ),
                  Text(
                    minutes(custom),
                    style: context.text.titleSmall?.copyWith(
                      fontFeatures: tabular,
                    ),
                  ),
                ],
              ),
            ),
            MergeSemantics(
              child: Semantics(
                label: l10n.sleepTimerCustom,
                child: Slider(
                  value: custom,
                  min: _customStep.toDouble(),
                  max: _customMax.toDouble(),
                  divisions: (_customMax - _customStep) ~/ _customStep,
                  semanticFormatterCallback: minutes,
                  onChangeStart: (_) => unawaited(AppHaptics.tick()),
                  onChanged: (value) => setState(() => _dragged = value),
                  // Starts on release, not at every step on the way.
                  onChangeEnd: (value) {
                    unawaited(AppHaptics.tap());
                    setState(() => _dragged = null);
                    _set(value.round());
                  },
                ),
              ),
            ),
            const SizedBox(height: Space.lg),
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

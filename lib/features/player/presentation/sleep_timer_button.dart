import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/theme/typography.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:pod_cast_app/features/player/domain/sleep_timer.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/player/presentation/sleep_timer_sheet.dart';

/// The sleep timer button of Now Playing: shows the time left inside a
/// draining ring, and opens the sleep timer sheet.
class SleepTimerButton extends ConsumerWidget {
  const SleepTimerButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final timer = ref.watch(sleepTimerProvider).value;
    final remaining = timer?.remaining;
    final (text, label) = switch (timer) {
      null => (l10n.sleepTimerButton, l10n.sleepTimerTitle),
      SleepTimer(:final remaining?) => (
        formatClock(remaining),
        l10n.sleepTimerRemainingLabel(formatMinutes(l10n, remaining)),
      ),
      _ => (l10n.sleepTimerButtonEnd, l10n.sleepTimerEndOfEpisodeLabel),
    };
    const style = TextStyle(fontFeatures: tabular);
    return FilledButton.tonalIcon(
      onPressed: () => unawaited(showSleepTimerSheet(context)),
      icon: ExcludeSemantics(
        child: RepaintBoundary(
          child: SizedBox.square(
            dimension: Space.xl,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (remaining != null)
                  Positioned.fill(
                    child: CircularProgressIndicator(
                      value:
                          remaining.inMilliseconds /
                          timer!.total!.inMilliseconds,
                      strokeWidth: 2,
                      color: remaining <= const Duration(minutes: 1)
                          ? context.colors.tertiary
                          : context.colors.primary,
                    ),
                  ),
                Icon(
                  timer == null
                      ? Icons.bedtime_outlined
                      : Icons.bedtime_rounded,
                  size: remaining == null ? 18 : 14,
                ),
              ],
            ),
          ),
        ),
      ),
      label: Stack(
        alignment: Alignment.center,
        children: [
          // Keeps the width, so the buttons beside it never move.
          Visibility(
            visible: false,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: Text(formatClock(const Duration(hours: 1)), style: style),
          ),
          Text(text, semanticsLabel: label, style: style),
        ],
      ),
    );
  }
}

/// A small moon on the mini-player's artwork while a sleep timer runs.
class SleepTimerBadge extends ConsumerWidget {
  const SleepTimerBadge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(sleepTimerProvider.select((t) => t.value != null));
    if (!active) return const SizedBox.shrink();
    return Align(
      alignment: AlignmentDirectional.bottomEnd,
      child: Container(
        margin: const EdgeInsets.all(2),
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: context.colors.tertiary,
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.bedtime_rounded,
          size: Space.md,
          color: context.colors.onTertiary,
        ),
      ),
    );
  }
}

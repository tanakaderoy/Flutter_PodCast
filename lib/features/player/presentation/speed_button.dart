import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/theme/typography.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/player/presentation/speed_providers.dart';
import 'package:pod_cast_app/features/player/presentation/speed_sheet.dart';
import 'package:pod_cast_app/features/settings/presentation/format_playback_speed.dart';

/// The speed button of Now Playing: shows the current speed, with a bolt while
/// silences are skipped, and opens the speed sheet.
class SpeedButton extends ConsumerWidget {
  const SpeedButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final feedUrl = ref.watch(
      nowPlayingProvider.select((n) => n.value?.episode.feedUrl),
    );
    if (feedUrl == null) return const SizedBox.shrink();
    // Loaded here, so the sheet opens with the right choice.
    ref.watch(showSpeedProvider(feedUrl));
    final speed = formatPlaybackSpeed(
      ref.watch(playerSnapshotProvider.select((s) => s.value?.speed)) ?? 1,
    );
    final skipsSilence =
        ref.watch(audioEffectsSupportedProvider) &&
        ref.watch(playbackSettingsProvider.select((s) => s.skipSilence));
    return FilledButton.tonalIcon(
      onPressed: () => unawaited(
        showSpeedSheet(context, feedUrl: feedUrl, showEffects: true),
      ),
      icon: ExcludeSemantics(
        child: Badge(
          isLabelVisible: skipsSilence,
          backgroundColor: context.colors.tertiary,
          padding: EdgeInsets.zero,
          label: Icon(
            Icons.bolt_rounded,
            size: Space.md,
            color: context.colors.onTertiary,
          ),
          child: const Icon(Icons.speed_rounded),
        ),
      ),
      label: Text(
        l10n.settingsPlaybackSpeedValue(speed),
        semanticsLabel: l10n.speedButtonLabel(speed),
        style: const TextStyle(fontFeatures: tabular),
      ),
    );
  }
}

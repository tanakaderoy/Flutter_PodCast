import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';

/// Turns skip silence on or off, for all shows. Only show it where
/// `audioEffectsSupportedProvider` is true.
class SkipSilenceSwitch extends ConsumerWidget {
  const SkipSilenceSwitch({super.key, this.contentPadding});

  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SwitchListTile(
    contentPadding: contentPadding,
    secondary: const Icon(Icons.bolt_rounded),
    title: Text(context.l10n.skipSilenceTitle),
    subtitle: Text(context.l10n.skipSilenceSubtitle),
    value: ref.watch(playbackSettingsProvider.select((s) => s.skipSilence)),
    onChanged: (value) {
      unawaited(AppHaptics.selectionClick());
      unawaited(
        ref.read(playbackSettingsProvider.notifier).setSkipSilence(value),
      );
    },
  );
}

/// Turns volume boost on or off, for all shows. Only show it where
/// `audioEffectsSupportedProvider` is true.
class VolumeBoostSwitch extends ConsumerWidget {
  const VolumeBoostSwitch({super.key, this.contentPadding});

  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SwitchListTile(
    contentPadding: contentPadding,
    secondary: const Icon(Icons.volume_up_rounded),
    title: Text(context.l10n.volumeBoostTitle),
    subtitle: Text(context.l10n.volumeBoostSubtitle),
    value: ref.watch(playbackSettingsProvider.select((s) => s.volumeBoost)),
    onChanged: (value) {
      unawaited(AppHaptics.selectionClick());
      unawaited(
        ref.read(playbackSettingsProvider.notifier).setVolumeBoost(value),
      );
    },
  );
}

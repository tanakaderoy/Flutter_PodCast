import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/haptics/app_haptics.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';

/// Play/pause [episodeId] from a button. Failures show a snackbar.
///
/// With [openPlayer], starting (or resuming) playback also opens Now Playing;
/// pausing never navigates.
Future<void> togglePlayback(
  BuildContext context,
  WidgetRef ref,
  String episodeId, {
  bool openPlayer = false,
}) async {
  unawaited(AppHaptics.tap());
  final messenger = ScaffoldMessenger.of(context);
  final accessible = MediaQuery.accessibleNavigationOf(context);
  final bottomOffset = AppSnackBarScope.readBottomOffset(context);
  final panel = ref.read(playerPanelProvider.notifier);
  final message = context.l10n.playFailed;
  final wasPlaying = ref.read(episodePlayStatusProvider(episodeId)).isActive;
  final ok = await ref
      .read(playerControllerProvider.notifier)
      .tryToggleEpisode(episodeId);
  if (!ok) {
    showAppSnackBar(
      messenger,
      message,
      accessible: accessible,
      bottomOffset: bottomOffset,
    );
  } else if (openPlayer && !wasPlaying) {
    panel.expand();
  }
}

/// Plays [episodeId] from [position] (a tapped timestamp). Stays on the
/// current screen; failures show a snackbar.
Future<void> playAtPosition(
  BuildContext context,
  WidgetRef ref,
  String episodeId,
  Duration position,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final message = context.l10n.playFailed;
  final ok = await ref
      .read(playerControllerProvider.notifier)
      .tryPlayEpisodeAt(episodeId, position);
  if (!ok) messenger.showSnackBar(SnackBar(content: Text(message)));
}

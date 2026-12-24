import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';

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
  final messenger = ScaffoldMessenger.of(context);
  final accessible = MediaQuery.accessibleNavigationOf(context);
  final bottomOffset = AppSnackBarScope.readBottomOffset(context);
  final router = GoRouter.of(context);
  final message = context.l10n.playFailed;
  final wasPlaying =
      ref.read(episodePlayStatusProvider(episodeId)) ==
      EpisodePlayStatus.playing;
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
    unawaited(router.push(Routes.player));
  }
}

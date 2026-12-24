import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/domain/share_text.dart';
import 'package:pod_cast_app/features/podcast/presentation/share_providers.dart';
import 'package:podcast_core/podcast_core.dart';

/// App bar share action. Offers "Share at <time>" when [episode] is the one
/// loaded in the player (or [alwaysAtCurrentTime], for Now Playing).
class ShareButton extends ConsumerWidget {
  const ShareButton({
    super.key,
    required this.episode,
    this.podcast,
    this.alwaysAtCurrentTime = false,
  });

  final Episode episode;
  final Podcast? podcast;
  final bool alwaysAtCurrentTime;

  Future<void> _share(WidgetRef ref, AppLocalizations l10n, Duration? at) {
    final text = buildShareText(
      l10n,
      episode: episode,
      podcast: podcast,
      at: at,
    );
    return ref.read(shareServiceProvider).share(text, subject: episode.title);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final isCurrent =
        ref.watch(nowPlayingProvider).value?.episode.id == episode.id;
    if (!isCurrent) {
      return IconButton(
        tooltip: l10n.shareTooltip,
        icon: const Icon(Icons.share_rounded),
        onPressed: () => unawaited(_share(ref, l10n, null)),
      );
    }
    Duration current() =>
        ref.read(positionProvider).value ??
        ref.read(playbackEngineProvider).currentSnapshot.position;
    // Zero means nothing meaningful to link to: share without a time.
    Duration? shareTime() {
      final at = current();
      return at > Duration.zero ? at : null;
    }

    if (alwaysAtCurrentTime) {
      return IconButton(
        tooltip: l10n.shareTooltip,
        icon: const Icon(Icons.share_rounded),
        onPressed: () => unawaited(_share(ref, l10n, shareTime())),
      );
    }
    return PopupMenuButton<bool>(
      tooltip: l10n.shareTooltip,
      icon: const Icon(Icons.share_rounded),
      onSelected: (atTime) =>
          unawaited(_share(ref, l10n, atTime ? shareTime() : null)),
      itemBuilder: (context) => [
        PopupMenuItem(value: false, child: Text(l10n.shareEpisode)),
        PopupMenuItem(
          value: true,
          child: Text(l10n.shareAtCurrentTime(formatClock(current()))),
        ),
      ],
    );
  }
}

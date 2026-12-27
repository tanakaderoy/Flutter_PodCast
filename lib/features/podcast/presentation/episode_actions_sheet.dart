import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/open_detail.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/downloads/presentation/download_button.dart';
import 'package:pod_cast_app/features/downloads/presentation/user_downloads.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/inbox/presentation/played_actions.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/features/podcast/domain/share_text.dart';
import 'package:pod_cast_app/features/podcast/presentation/share_providers.dart';
import 'package:pod_cast_app/features/queue/data/queue_providers.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_snackbar.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:podcast_core/podcast_core.dart';

final _log = Logger('EpisodeActionsSheet');

/// Long-press / More actions sheet for an [EpisodeRow] (DESIGN_SYSTEM 8.10):
/// Play next, Add/Remove queue, Download/Remove download, Mark played/unplayed,
/// Share episode, Share at current time, Go to podcast, and optional Archive.
Future<void> showEpisodeActionsSheet(
  BuildContext context,
  WidgetRef ref, {
  required Episode episode,
  Podcast? podcast,
  bool showGoToPodcast = true,
  VoidCallback? onArchive,
}) async {
  final l10n = context.l10n;
  final snack = queueSnackbar(context);
  final queue = ref.read(queueProvider.notifier);
  final marks = PlayedActions.of(context, ref);
  final downloadManager = ref.read(downloadManagerProvider);
  final share = ref.read(shareServiceProvider);
  final router = GoRouter.of(context);
  final branch = Routes.branchOf(context);

  final loaded = ref.read(nowPlayingProvider).value?.episode.id == episode.id;
  final queued = ref.read(isQueuedProvider(episode.id));
  final download = ref.read(downloadInfoProvider(episode.id))?.status;
  final currentPos = loaded
      ? (ref.read(positionProvider).value ??
            ref.read(playbackEngineProvider).currentSnapshot.position)
      : Duration.zero;

  var played = false;
  var resolvedPodcast = podcast;
  try {
    played =
        (await ref.read(inboxRepositoryProvider).state(episode.id))?.played ??
        false;
    resolvedPodcast ??= await ref
        .read(podcastRepositoryProvider)
        .podcast(episode.feedUrl);
  } on Object catch (e, s) {
    _log.warning('Could not read episode state for ${episode.id}', e, s);
  }
  if (!context.mounted) return;

  final isDownloading =
      download == DownloadStatus.queued || download == DownloadStatus.running;
  final isDownloaded = download == DownloadStatus.complete;

  final action = await showModalBottomSheet<_EpisodeAction>(
    context: context,
    anchorPoint: foldAnchorPoint,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.lg,
                0,
                Space.lg,
                Space.md,
              ),
              child: Row(
                children: [
                  ArtworkImage(
                    url: episode.artworkUrl ?? resolvedPodcast?.artworkUrl,
                    size: Sizes.artRow,
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          episode.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleMedium,
                        ),
                        if (resolvedPodcast?.title case final pt?
                            when pt.isNotEmpty)
                          Text(
                            pt,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.bodySmall?.copyWith(
                              color: context.colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (!loaded) ...[
              ListTile(
                leading: const Icon(Icons.playlist_play_rounded),
                title: Text(l10n.queuePlayNext),
                onTap: () => Navigator.of(context).pop(_EpisodeAction.playNext),
              ),
              ListTile(
                leading: Icon(
                  queued
                      ? Icons.playlist_remove_rounded
                      : Icons.playlist_add_rounded,
                ),
                title: Text(queued ? l10n.queueRemove : l10n.queueAddLast),
                onTap: () => Navigator.of(context).pop(
                  queued ? _EpisodeAction.removeQueue : _EpisodeAction.addLast,
                ),
              ),
            ],
            ListTile(
              leading: Icon(
                isDownloaded
                    ? Icons.delete_outline_rounded
                    : (isDownloading
                          ? Icons.close_rounded
                          : Icons.download_rounded),
              ),
              title: Text(
                isDownloaded
                    ? l10n.downloadDeleteConfirm
                    : (isDownloading
                          ? l10n.downloadCancel
                          : l10n.downloadAction),
              ),
              onTap: () => Navigator.of(context).pop(_EpisodeAction.download),
            ),
            if (!loaded)
              ListTile(
                leading: Icon(
                  played
                      ? Icons.remove_done_rounded
                      : Icons.check_circle_outline_rounded,
                ),
                title: Text(
                  played ? l10n.episodeMarkUnplayed : l10n.inboxMarkPlayed,
                ),
                onTap: () =>
                    Navigator.of(context).pop(_EpisodeAction.togglePlayed),
              ),
            if (episode.publishedAt != null)
              ListTile(
                leading: const Icon(Icons.done_all_rounded),
                title: Text(l10n.episodeMarkOlderPlayed),
                onTap: () =>
                    Navigator.of(context).pop(_EpisodeAction.markOlder),
              ),
            ListTile(
              leading: const Icon(Icons.share_rounded),
              title: Text(l10n.shareEpisode),
              onTap: () => Navigator.of(context).pop(_EpisodeAction.share),
            ),
            if (loaded && currentPos > Duration.zero)
              ListTile(
                leading: const Icon(Icons.schedule_rounded),
                title: Text(l10n.shareAtCurrentTime(formatClock(currentPos))),
                onTap: () =>
                    Navigator.of(context).pop(_EpisodeAction.shareAtTime),
              ),
            if (showGoToPodcast)
              ListTile(
                leading: const Icon(Icons.podcasts_rounded),
                title: Text(l10n.episodeGoToPodcast),
                onTap: () =>
                    Navigator.of(context).pop(_EpisodeAction.goToPodcast),
              ),
            if (onArchive != null)
              ListTile(
                leading: const Icon(Icons.archive_outlined),
                title: Text(l10n.inboxArchive),
                onTap: () => Navigator.of(context).pop(_EpisodeAction.archive),
              ),
            const SizedBox(height: Space.sm),
          ],
        ),
      ),
    ),
  );

  switch (action) {
    case null:
      return;
    case _EpisodeAction.playNext:
      await queue.playNext(episode.id);
      snack(l10n.queueAddedNext);
    case _EpisodeAction.addLast:
      await queue.addLast(episode.id);
      snack(l10n.queueAdded);
    case _EpisodeAction.removeQueue:
      final slot = await queue.remove(episode.id);
      if (slot != null) {
        snack(l10n.queueRemoved, onUndo: () => queue.restore([slot]));
      }
    case _EpisodeAction.download:
      if (isDownloaded) {
        if (!context.mounted) return;
        await confirmDeleteDownload(context, ref, episode.id);
      } else if (isDownloading) {
        unawaited(AppHaptics.tap());
        await downloadManager.cancel(episode.id);
      } else {
        unawaited(AppHaptics.tap());
        ref.read(userDownloadsProvider).started(episode.id);
        await downloadManager.download(episode);
        snack(
          l10n.inboxDownloadStarted,
          onUndo: () => downloadManager.cancel(episode.id),
        );
      }
    case _EpisodeAction.togglePlayed:
      await marks.setPlayed(episode, played: !played);
    case _EpisodeAction.markOlder:
      await marks.markOlderPlayed(episode);
    case _EpisodeAction.share:
      final text = buildShareText(
        l10n,
        episode: episode,
        podcast: resolvedPodcast,
      );
      await share.share(text, subject: episode.title);
    case _EpisodeAction.shareAtTime:
      final text = buildShareText(
        l10n,
        episode: episode,
        podcast: resolvedPodcast,
        at: currentPos,
      );
      await share.share(text, subject: episode.title);
    case _EpisodeAction.goToPodcast:
      final location = Routes.podcast(
        episode.feedUrl,
        itunesId: resolvedPodcast?.itunesId,
        base: branch,
      );
      if (context.mounted) {
        openDetail(context, location);
      } else {
        // The row is gone, for example swiped away meanwhile.
        unawaited(router.push(location));
      }
    case _EpisodeAction.archive:
      onArchive?.call();
  }
}

enum _EpisodeAction {
  playNext,
  addLast,
  removeQueue,
  download,
  togglePlayed,
  markOlder,
  share,
  shareAtTime,
  goToPodcast,
  archive,
}

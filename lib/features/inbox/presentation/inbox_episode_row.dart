import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/downloads/presentation/download_button.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:pod_cast_app/features/player/presentation/play_actions.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/queue/data/queue_providers.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_snackbar.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:pod_cast_app/ui/components/swipe_action_row.dart';

final _log = Logger('InboxEpisodeRow');

/// One Inbox episode: swipe right to add it to Up next, left to mark it
/// played or download it. The More menu and the screen reader actions offer
/// the same.
class InboxEpisodeRow extends ConsumerWidget {
  const InboxEpisodeRow({super.key, required this.item});

  final InboxItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = item.episode;
    final s = item.entry.state;
    final l10n = context.l10n;
    final colors = context.colors;
    final playStatus = ref.watch(episodePlayStatusProvider(e.id));
    // The loaded episode is not "up next", and the player keeps writing its
    // progress, so neither action applies to it.
    final loaded = ref.watch(
      nowPlayingProvider.select((n) => n.value?.episode.id == e.id),
    );
    final download = ref.watch(downloadInfoProvider(e.id))?.status;
    final played = s?.played ?? false;

    Future<void> addToQueue() async {
      final snack = queueSnackbar(context);
      final queue = ref.read(queueProvider.notifier);
      final queued = ref.read(isQueuedProvider(e.id));
      try {
        if (queued) return snack(l10n.inboxAlreadyQueued);
        await queue.addLast(e.id);
        snack(
          l10n.queueAdded,
          onUndo: () async {
            await queue.remove(e.id);
          },
        );
      } on Object catch (error, stack) {
        _log.warning('Could not queue ${e.id}', error, stack);
        snack(l10n.inboxActionFailed);
      }
    }

    Future<void> markPlayed() async {
      final snack = queueSnackbar(context);
      final inbox = ref.read(inboxRepositoryProvider);
      try {
        final previous = await inbox.markPlayed(e);
        snack(
          l10n.inboxMarkedPlayed,
          onUndo: () => inbox.restoreState(e.id, previous),
        );
      } on Object catch (error, stack) {
        _log.warning('Could not mark ${e.id} played', error, stack);
        snack(l10n.inboxActionFailed);
      }
    }

    Future<void> startDownload() async {
      final snack = queueSnackbar(context);
      final manager = ref.read(downloadManagerProvider);
      try {
        await manager.download(e);
        snack(l10n.inboxDownloadStarted, onUndo: () => manager.cancel(e.id));
      } on Object catch (error, stack) {
        _log.warning('Could not download ${e.id}', error, stack);
        snack(l10n.inboxActionFailed);
      }
    }

    final queueAction = loaded
        ? null
        : SwipeAction(
            icon: Icons.playlist_add_rounded,
            label: l10n.queueAdd,
            color: colors.secondaryContainer,
            foreground: colors.onSecondaryContainer,
            onInvoke: () => unawaited(addToQueue()),
          );
    final playedAction = loaded || played
        ? null
        : SwipeAction(
            icon: Icons.check_circle_outline_rounded,
            label: l10n.inboxMarkPlayed,
            color: colors.tertiaryContainer,
            foreground: colors.onTertiaryContainer,
            onInvoke: () => unawaited(markPlayed()),
          );
    final downloadAction =
        switch (download) {
          null || DownloadStatus.canceled || DownloadStatus.failed => true,
          _ => false,
        }
        ? SwipeAction(
            icon: Icons.download_rounded,
            label: l10n.downloadAction,
            color: colors.primaryContainer,
            foreground: colors.onPrimaryContainer,
            onInvoke: () => unawaited(startDownload()),
          )
        : null;
    final actions = [?queueAction, ?playedAction, ?downloadAction];

    return SwipeActionRow(
      start: [?queueAction],
      end: [?playedAction, ?downloadAction],
      child: EpisodeRow(
        title: e.title,
        source: item.podcastTitle,
        description: e.description,
        publishedAt: e.publishedAt,
        duration: e.duration ?? s?.duration,
        position: s?.position,
        status: played && playStatus == EpisodePlayStatus.idle
            ? EpisodePlayStatus.played
            : playStatus,
        artworkUrl: item.artworkUrl ?? '',
        onTap: () => context.push(Routes.episode(e.id, base: Routes.inbox)),
        onPlay: () => togglePlayback(context, ref, e.id),
        semanticActions: {
          for (final a in actions)
            CustomSemanticsAction(label: a.label): a.onInvoke,
        },
        trailing: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DownloadButton(episode: e),
            if (actions.isNotEmpty)
              IconButton(
                tooltip: l10n.queueOptions,
                icon: const Icon(Icons.more_vert_rounded),
                constraints: const BoxConstraints(
                  minWidth: Sizes.minTouch,
                  minHeight: Sizes.minTouch,
                ),
                onPressed: () => unawaited(_showActions(context, actions)),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showActions(
    BuildContext context,
    List<SwipeAction> actions,
  ) async {
    final chosen = await showModalBottomSheet<SwipeAction>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final a in actions)
                ListTile(
                  leading: Icon(a.icon),
                  title: Text(a.label),
                  onTap: () => Navigator.of(context).pop(a),
                ),
              const SizedBox(height: Space.sm),
            ],
          ),
        ),
      ),
    );
    chosen?.onInvoke();
  }
}

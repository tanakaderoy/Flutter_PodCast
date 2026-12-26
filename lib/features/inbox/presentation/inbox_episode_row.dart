import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/open_detail.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/downloads/presentation/download_button.dart';
import 'package:pod_cast_app/features/downloads/presentation/user_downloads.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:pod_cast_app/features/inbox/presentation/played_actions.dart';
import 'package:pod_cast_app/features/player/presentation/play_actions.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/presentation/episode_actions_sheet.dart';
import 'package:pod_cast_app/features/queue/data/queue_providers.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_snackbar.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:pod_cast_app/ui/components/swipe_action_row.dart';

final _log = Logger('InboxEpisodeRow');

/// One Inbox episode: swipe right to add it to Up next, left to mark it
/// played, download it or archive it. The More menu and the screen reader
/// actions offer the same. Flashes once after the refresh that found it.
class InboxEpisodeRow extends ConsumerStatefulWidget {
  const InboxEpisodeRow({super.key, required this.item});

  final InboxItem item;

  @override
  ConsumerState<InboxEpisodeRow> createState() => _InboxEpisodeRowState();
}

class _InboxEpisodeRowState extends ConsumerState<InboxEpisodeRow>
    with TickerProviderStateMixin {
  /// The highlight fades out as this runs; at rest it is gone.
  late final AnimationController _flash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
    value: 1,
  );

  /// Archiving: the row slides out, then its height collapses.
  late final AnimationController _leave = AnimationController(
    vsync: this,
    duration: Durations.short3 + Durations.short4,
  );
  late final Animation<Offset> _slide =
      Tween<Offset>(begin: Offset.zero, end: const Offset(-1, 0)).animate(
        CurvedAnimation(
          parent: _leave,
          curve: const Interval(0, 3 / 7, curve: Easing.emphasizedAccelerate),
        ),
      );
  late final Animation<double> _height = Tween<double>(
    begin: 1,
    end: 0,
  ).animate(CurvedAnimation(parent: _leave, curve: const Interval(3 / 7, 1)));

  /// Set while archiving, so a second tap cannot record "archived" as the
  /// state to undo to.
  bool _archiving = false;

  @override
  void dispose() {
    _flash.dispose();
    _leave.dispose();
    super.dispose();
  }

  void _startFlash() {
    if (!mounted) return;
    ref.read(inboxHighlightProvider.notifier).done(widget.item.episode.id);
    if (!context.reduceMotion) unawaited(_flash.forward(from: 0));
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final e = item.episode;
    if (ref.watch(inboxHighlightProvider.select((ids) => ids.contains(e.id)))) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startFlash());
    }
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

    Future<void> startDownload() async {
      final snack = queueSnackbar(context);
      final manager = ref.read(downloadManagerProvider);
      try {
        ref.read(userDownloadsProvider).started(e.id);
        await manager.download(e);
        snack(l10n.inboxDownloadStarted, onUndo: () => manager.cancel(e.id));
      } on Object catch (error, stack) {
        _log.warning('Could not download ${e.id}', error, stack);
        snack(l10n.inboxActionFailed);
      }
    }

    Future<void> archive() async {
      if (_archiving) return;
      _archiving = true;
      final snack = queueSnackbar(context);
      final inbox = ref.read(inboxRepositoryProvider);
      if (!context.reduceMotion) {
        try {
          await _leave.forward().orCancel;
        } on TickerCanceled {
          // Scrolled away or gone: archive all the same.
        }
      }
      try {
        final previous = await inbox.archive(e.id);
        snack(
          l10n.inboxArchived,
          onUndo: () => inbox.unarchive(e.id, previous),
        );
      } on Object catch (error, stack) {
        _log.warning('Could not archive ${e.id}', error, stack);
        if (mounted) _leave.reset();
        snack(l10n.inboxActionFailed);
      } finally {
        _archiving = false;
      }
    }

    final archiveAction = SwipeAction(
      icon: Icons.archive_outlined,
      label: l10n.inboxArchive,
      color: colors.errorContainer,
      foreground: colors.onErrorContainer,
      onInvoke: () => unawaited(archive()),
    );
    final queueAction = loaded
        ? null
        : SwipeAction(
            icon: Icons.playlist_add_rounded,
            label: l10n.queueAdd,
            color: colors.secondaryContainer,
            foreground: colors.onSecondaryContainer,
            onInvoke: () => unawaited(addToQueue()),
          );
    final playedAction = loaded
        ? null
        : SwipeAction(
            icon: played
                ? Icons.remove_done_rounded
                : Icons.check_circle_outline_rounded,
            label: played ? l10n.episodeMarkUnplayed : l10n.inboxMarkPlayed,
            color: colors.tertiaryContainer,
            foreground: colors.onTertiaryContainer,
            onInvoke: () => unawaited(
              PlayedActions.of(context, ref).setPlayed(e, played: !played),
            ),
          );
    // In the menu and for screen readers only: too broad for a swipe.
    final olderAction = e.publishedAt == null
        ? null
        : SwipeAction(
            icon: Icons.done_all_rounded,
            label: l10n.episodeMarkOlderPlayed,
            color: colors.tertiaryContainer,
            foreground: colors.onTertiaryContainer,
            onInvoke: () =>
                unawaited(PlayedActions.of(context, ref).markOlderPlayed(e)),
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
    final actions = [
      ?queueAction,
      ?playedAction,
      ?olderAction,
      ?downloadAction,
      archiveAction,
    ];

    final row = SwipeActionRow(
      start: [?queueAction],
      end: [?playedAction, ?downloadAction, archiveAction],
      child: AnimatedBuilder(
        animation: _flash,
        builder: (context, child) => ColoredBox(
          key: const ValueKey('inbox-highlight'),
          color: colors.secondaryContainer.withValues(
            alpha: 1 - Easing.standard.transform(_flash.value),
          ),
          child: child,
        ),
        child: EpisodeRow(
          isNew: item.isNew,
          title: e.title,
          source: item.podcastTitle,
          description: e.description,
          publishedAt: e.publishedAt,
          duration: item.entry.duration,
          position: s?.position,
          status: played && playStatus == EpisodePlayStatus.idle
              ? EpisodePlayStatus.played
              : playStatus,
          artworkUrl: item.artworkUrl ?? '',
          onTap: () =>
              openDetail(context, Routes.episode(e.id, base: Routes.inbox)),
          onPlay: () => togglePlayback(context, ref, e.id),
          onLongPress: () => unawaited(
            showEpisodeActionsSheet(
              context,
              ref,
              episode: e,
              onArchive: () => unawaited(archive()),
            ),
          ),
          semanticActions: {
            for (final a in actions)
              CustomSemanticsAction(label: a.label): a.onInvoke,
          },
          trailing: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DownloadButton(episode: e),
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
      ),
    );
    return SizeTransition(
      sizeFactor: _height,
      alignment: AlignmentDirectional.topStart,
      child: SlideTransition(position: _slide, child: row),
    );
  }

  Future<void> _showActions(
    BuildContext context,
    List<SwipeAction> actions,
  ) async {
    final chosen = await showModalBottomSheet<SwipeAction>(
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

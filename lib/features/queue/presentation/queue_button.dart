import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/inbox/presentation/played_actions.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/features/queue/data/queue_providers.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_screen.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_snackbar.dart';
import 'package:podcast_core/podcast_core.dart';

final _log = Logger('QueueButton');

/// Opens the actions of one episode: Play next, Add to end of queue, Remove,
/// Mark played or unplayed, Mark all older as played. Hidden for the loaded
/// episode, which is not "up next" and whose progress the player writes.
class QueueButton extends ConsumerStatefulWidget {
  const QueueButton({super.key, required this.episodeId, this.onBeforeOpen});

  final String episodeId;
  final Future<void> Function()? onBeforeOpen;

  @override
  ConsumerState<QueueButton> createState() => _QueueButtonState();
}

class _QueueButtonState extends ConsumerState<QueueButton> {
  /// Set from the tap until the chosen action is done, so a second tap while
  /// the sheet is being prepared does not stack another.
  bool _open = false;

  String get episodeId => widget.episodeId;

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(
      nowPlayingProvider.select((n) => n.value?.episode.id == episodeId),
    );
    if (loaded) return const SizedBox.shrink();
    final queued = ref.watch(isQueuedProvider(episodeId));
    return IconButton(
      tooltip: context.l10n.queueAdd,
      isSelected: queued,
      icon: const Icon(Icons.playlist_add_rounded),
      selectedIcon: Icon(
        Icons.playlist_add_check_rounded,
        color: context.colors.primary,
      ),
      constraints: const BoxConstraints(
        minWidth: Sizes.minTouch,
        minHeight: Sizes.minTouch,
      ),
      onPressed: () => unawaited(_openActions(queued)),
    );
  }

  Future<void> _openActions(bool queued) async {
    if (_open) return;
    _open = true;
    try {
      await widget.onBeforeOpen?.call();
      if (!mounted) return;
      await _showActions(queued);
    } finally {
      _open = false;
    }
  }

  Future<void> _showActions(bool queued) async {
    final episodeId = this.episodeId;
    final l10n = context.l10n;
    final queue = ref.read(queueProvider.notifier);
    final snack = queueSnackbar(context);
    final marks = PlayedActions.of(context, ref);
    // What the mark actions need; they are left out if it cannot be read.
    Episode? episode;
    var played = false;
    final podcasts = ref.read(podcastRepositoryProvider);
    final inbox = ref.read(inboxRepositoryProvider);
    try {
      episode = await podcasts.episode(episodeId);
      played = (await inbox.state(episodeId))?.played ?? false;
    } on Object catch (e, s) {
      _log.warning('Could not read $episodeId', e, s);
      episode = null;
    }
    if (!mounted) return;
    final action = await showModalBottomSheet<_Action>(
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
              ListTile(
                leading: const Icon(Icons.playlist_play_rounded),
                title: Text(l10n.queuePlayNext),
                onTap: () => Navigator.of(context).pop(_Action.next),
              ),
              ListTile(
                leading: const Icon(Icons.playlist_add_rounded),
                title: Text(l10n.queueAddLast),
                onTap: () => Navigator.of(context).pop(_Action.last),
              ),
              if (queued)
                ListTile(
                  leading: const Icon(Icons.playlist_remove_rounded),
                  title: Text(l10n.queueRemove),
                  onTap: () => Navigator.of(context).pop(_Action.remove),
                ),
              if (episode != null)
                ListTile(
                  leading: Icon(
                    played
                        ? Icons.remove_done_rounded
                        : Icons.check_circle_outline_rounded,
                  ),
                  title: Text(
                    played ? l10n.episodeMarkUnplayed : l10n.inboxMarkPlayed,
                  ),
                  onTap: () => Navigator.of(context).pop(_Action.mark),
                ),
              if (episode?.publishedAt != null)
                ListTile(
                  leading: const Icon(Icons.done_all_rounded),
                  title: Text(l10n.episodeMarkOlderPlayed),
                  onTap: () => Navigator.of(context).pop(_Action.older),
                ),
              const SizedBox(height: Space.sm),
            ],
          ),
        ),
      ),
    );
    try {
      switch (action) {
        case null:
          return;
        case _Action.next:
          await queue.playNext(episodeId);
          snack(l10n.queueAddedNext);
        case _Action.last:
          await queue.addLast(episodeId);
          snack(l10n.queueAdded);
        case _Action.remove:
          final slot = await queue.remove(episodeId);
          if (slot != null) {
            snack(l10n.queueRemoved, onUndo: () => queue.restore([slot]));
          }
        case _Action.mark:
          await marks.setPlayed(episode!, played: !played);
        case _Action.older:
          await marks.markOlderPlayed(episode!);
      }
    } on Exception catch (e, s) {
      _log.warning('Queue command failed', e, s);
    }
  }
}

enum _Action { next, last, remove, mark, older }

/// The "Up next" button of Now Playing, with the number of queued episodes.
class UpNextButton extends ConsumerWidget {
  const UpNextButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final count = ref.watch(upNextProvider.select((q) => q.length));
    return FilledButton.tonalIcon(
      onPressed: () => openQueue(context),
      icon: ExcludeSemantics(
        child: Badge.count(
          count: count,
          isLabelVisible: count > 0,
          child: const Icon(Icons.queue_music_rounded),
        ),
      ),
      label: Text(
        l10n.queueTitle,
        semanticsLabel: l10n.queueButtonLabel(count),
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/queue/data/queue_providers.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_screen.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_snackbar.dart';

final _log = Logger('QueueButton');

/// Opens the queue actions of one episode: Play next, Add to end of queue,
/// Remove. Hidden for the loaded episode, which is not "up next".
class QueueButton extends ConsumerWidget {
  const QueueButton({super.key, required this.episodeId});

  final String episodeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
      onPressed: () => unawaited(_showActions(context, ref, queued)),
    );
  }

  Future<void> _showActions(
    BuildContext context,
    WidgetRef ref,
    bool queued,
  ) async {
    final l10n = context.l10n;
    final queue = ref.read(queueProvider.notifier);
    final snack = queueSnackbar(context);
    final action = await showModalBottomSheet<_Action>(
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
      }
    } on Exception catch (e, s) {
      _log.warning('Queue command failed', e, s);
    }
  }
}

enum _Action { next, last, remove }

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

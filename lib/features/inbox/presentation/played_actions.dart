import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_snackbar.dart';
import 'package:podcast_core/podcast_core.dart';

final _log = Logger('PlayedActions');

/// Marks [episode] played or unplayed, with a snackbar offering Undo.
Future<void> setEpisodePlayed(
  BuildContext context,
  WidgetRef ref,
  Episode episode, {
  required bool played,
}) async {
  final snack = queueSnackbar(context);
  final l10n = context.l10n;
  final inbox = ref.read(inboxRepositoryProvider);
  try {
    final previous = played
        ? await inbox.markPlayed(episode)
        : await inbox.markUnplayed(episode);
    snack(
      played ? l10n.inboxMarkedPlayed : l10n.episodeMarkedUnplayed,
      onUndo: () => inbox.restoreState(episode.id, previous),
    );
  } on Object catch (error, stack) {
    _log.warning('Could not mark ${episode.id}', error, stack);
    snack(l10n.inboxActionFailed);
  }
}

/// Marks every older episode of the show played, with Undo. The episode in the
/// player is left alone, as the player keeps writing its progress.
Future<void> markOlderEpisodesPlayed(
  BuildContext context,
  WidgetRef ref,
  Episode episode,
) async {
  final snack = queueSnackbar(context);
  final l10n = context.l10n;
  final inbox = ref.read(inboxRepositoryProvider);
  final loaded = ref.read(playbackEngineProvider).currentNowPlaying;
  try {
    final previous = await inbox.markOlderPlayed(
      episode,
      exceptId: loaded?.episode.id,
    );
    if (previous.isEmpty) return snack(l10n.episodeNoOlderUnplayed);
    snack(
      l10n.episodeMarkedOlderPlayed(previous.length),
      onUndo: () => inbox.restoreStates(previous),
    );
  } on Object catch (error, stack) {
    _log.warning('Could not mark episodes before ${episode.id}', error, stack);
    snack(l10n.inboxActionFailed);
  }
}

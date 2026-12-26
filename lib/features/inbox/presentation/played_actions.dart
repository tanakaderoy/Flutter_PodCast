import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:pod_cast_app/features/player/domain/playback_engine.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_snackbar.dart';
import 'package:podcast_core/podcast_core.dart';

final _log = Logger('PlayedActions');

/// Marking episodes played or unplayed, each with a snackbar offering Undo.
///
/// Takes what it needs from the widget when created, so a mark still happens
/// if the row that offered it is gone by the time it is chosen. The episode in
/// the player is never marked, as the player keeps writing its progress.
class PlayedActions {
  PlayedActions.of(BuildContext context, WidgetRef ref)
    : _snack = queueSnackbar(context),
      _l10n = context.l10n,
      _inbox = ref.read(inboxRepositoryProvider),
      _engine = ref.read(playbackEngineProvider);

  final void Function(String message, {Future<void> Function()? onUndo}) _snack;
  final AppLocalizations _l10n;
  final InboxRepository _inbox;
  final PlaybackEngine _engine;

  Future<void> setPlayed(Episode episode, {required bool played}) async {
    // It may have been loaded since the action was offered.
    if (_engine.currentNowPlaying?.episode.id == episode.id) {
      return _snack(_l10n.episodeNotMarkedInPlayer);
    }
    try {
      final mark = played
          ? await _inbox.markPlayed(episode)
          : await _inbox.markUnplayed(episode);
      _snack(
        played ? _l10n.inboxMarkedPlayed : _l10n.episodeMarkedUnplayed,
        onUndo: () => _inbox.undoMarks({episode.id: mark}),
      );
    } on Object catch (error, stack) {
      _log.warning('Could not mark ${episode.id}', error, stack);
      _snack(_l10n.inboxActionFailed);
    }
  }

  /// Marks every older episode of the show played.
  Future<void> markOlderPlayed(Episode episode) async {
    try {
      final marks = await _inbox.markOlderPlayed(
        episode,
        exceptId: _engine.currentNowPlaying?.episode.id,
      );
      if (marks.isEmpty) return _snack(_l10n.episodeNoOlderUnplayed);
      _snack(
        _l10n.episodeMarkedOlderPlayed(marks.length),
        onUndo: () => _inbox.undoMarks(marks),
      );
    } on Object catch (error, stack) {
      _log.warning(
        'Could not mark episodes before ${episode.id}',
        error,
        stack,
      );
      _snack(_l10n.inboxActionFailed);
    }
  }

  /// Marks every unplayed episode of [feedUrl] played, with Undo.
  Future<void> markAllPlayed(String feedUrl) async {
    try {
      final marks = await _inbox.markAllPlayed(
        feedUrl,
        exceptId: _engine.currentNowPlaying?.episode.id,
      );
      if (marks.isEmpty) return _snack(_l10n.podcastNoUnplayedEpisodes);
      _snack(
        _l10n.podcastMarkedAllPlayed(marks.length),
        onUndo: () => _inbox.undoMarks(marks),
      );
    } on Object catch (error, stack) {
      _log.warning('Could not mark all episodes of $feedUrl', error, stack);
      _snack(_l10n.inboxActionFailed);
    }
  }
}

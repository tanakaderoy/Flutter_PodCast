import 'package:logging/logging.dart';
import 'package:pod_cast_app/core/utils/concurrency.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:pod_cast_app/features/library/domain/library_repository.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// Outcome of refreshing every followed show.
final class RefreshSummary {
  const RefreshSummary({
    this.total = 0,
    this.failed = 0,
    this.failure,
    this.newEpisodes = const [],
  });

  /// Shows that were to be refreshed.
  final int total;

  /// How many of them could not be.
  final int failed;

  /// Why the first of those failed, when it was an expected failure.
  final Failure? failure;

  /// Episodes found for the first time, newest first within each show.
  final List<NewEpisode> newEpisodes;
}

/// Refreshes all followed shows, a few at a time. Used by the app and by the
/// background task, so it has no UI or provider dependencies.
final class FeedRefreshService {
  FeedRefreshService({
    required this._library,
    required this._podcasts,
    required this._inbox,
    required this._onRefreshed,
    DateTime Function()? clock,
    this.concurrency = 4,
  }) : _clock = clock ?? DateTime.now;

  /// Feeds date episodes a little late at times, so one published this long
  /// before the newest known still counts as new.
  static const backdateAllowance = Duration(days: 1);

  static final _log = Logger('FeedRefreshService');

  final LibraryRepository _library;
  final PodcastRepository _podcasts;
  final InboxRepository _inbox;

  /// Records when shows were last refreshed.
  final Future<void> Function(DateTime at) _onRefreshed;
  final DateTime Function() _clock;

  /// Most feeds fetched at once.
  final int concurrency;

  /// One failing feed does not stop the others. [shouldStop] ends the run
  /// before the next feed starts.
  Future<RefreshSummary> refreshAll({
    void Function(int done, int total)? onProgress,
    bool Function()? shouldStop,
  }) async {
    final shows = await _library.subscriptions();
    final started = _clock();
    final found = <NewEpisode>[];
    Failure? failure;
    var done = 0;
    var failed = 0;
    onProgress?.call(0, shows.length);

    await forEachLimited(shows, concurrency, shouldStop: shouldStop, (
      show,
    ) async {
      try {
        final mark = await _inbox.mark(show.feedUrl);
        if (await _podcasts.refresh(show.feedUrl) case Err(failure: final f)) {
          failed++;
          failure ??= f;
        } else if (mark.fetched) {
          // A first fetch brings the whole back catalogue, none of it "new".
          final newest = mark.newest;
          final added = await _inbox.addedSince(
            show.feedUrl,
            since: started,
            publishedAfter: newest == null
                ? null
                // A scheduled, future-dated episode must not hide others.
                : (newest.isAfter(started) ? started : newest).subtract(
                    backdateAllowance,
                  ),
          );
          // Feed by feed, so a run cut short keeps what it found.
          await _inbox.markNew([for (final e in added) e.id]);
          found.addAll(added);
        }
      } on Object catch (e, s) {
        _log.warning('Refreshing a feed failed', e, s);
        failed++;
      }
      done++;
      onProgress?.call(done, shows.length);
    });

    if (done > failed) await _onRefreshed(_clock());
    return RefreshSummary(
      total: shows.length,
      failed: failed,
      failure: failure,
      newEpisodes: found,
    );
  }
}

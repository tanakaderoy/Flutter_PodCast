import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/inbox/domain/feed_refresh_service.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:podcast_core/podcast_core.dart';

/// The refresh of all followed shows, as the Inbox shows it.
@immutable
final class FeedRefreshState {
  const FeedRefreshState({
    this.running = false,
    this.done = 0,
    this.total = 0,
    this.failed = 0,
    this.failure,
    this.lastRefreshed,
  });

  final bool running;

  /// Shows finished, of [total], while running.
  final int done;
  final int total;

  /// Shows the last run could not refresh, and why the first one.
  final int failed;
  final Failure? failure;
  final DateTime? lastRefreshed;
}

/// App-lifetime, so a refresh outlives the screen that started it.
final feedRefreshProvider =
    NotifierProvider<FeedRefreshController, FeedRefreshState>(
      FeedRefreshController.new,
    );

class FeedRefreshController extends Notifier<FeedRefreshState> {
  /// Opening the app refreshes when the last run is older than this.
  static const staleAfter = Duration(hours: 1);

  static final _log = Logger('FeedRefreshController');

  Future<RefreshSummary>? _inFlight;

  AppPreferences get _prefs => ref.read(appPreferencesProvider);

  @override
  FeedRefreshState build() => FeedRefreshState(
    lastRefreshed: ref.watch(appPreferencesProvider).lastFeedRefreshAt,
  );

  /// Refreshes every followed show; joins the run already in progress.
  Future<RefreshSummary> refresh() => _inFlight ??= _run().whenComplete(() {
    _inFlight = null;
  });

  Future<RefreshSummary> _run() async {
    var summary = const RefreshSummary();
    final prefs = _prefs;
    final service = FeedRefreshService(
      library: ref.read(libraryRepositoryProvider),
      podcasts: ref.read(podcastRepositoryProvider),
      inbox: ref.read(inboxRepositoryProvider),
      clock: ref.read(clockProvider),
      onRefreshed: prefs.setLastFeedRefreshAt,
    );
    try {
      summary = await service.refreshAll(
        onProgress: (done, total) {
          if (!ref.mounted) return;
          state = FeedRefreshState(
            running: true,
            done: done,
            total: total,
            lastRefreshed: state.lastRefreshed,
          );
        },
      );
    } on Object catch (e, s) {
      _log.warning('Refreshing followed shows failed', e, s);
    }
    if (ref.mounted) {
      state = FeedRefreshState(
        failed: summary.failed,
        failure: summary.failure,
        lastRefreshed: prefs.lastFeedRefreshAt,
      );
      if (summary.newEpisodes.isNotEmpty) {
        ref.read(inboxHighlightProvider.notifier).show([
          for (final e in summary.newEpisodes) e.id,
        ]);
      }
    }
    return summary;
  }

  /// Refreshes if the last run is older than [staleAfter].
  Future<void> refreshIfStale() async {
    final last = _prefs.lastFeedRefreshAt;
    final now = ref.read(clockProvider)();
    if (last != null && now.difference(last) < staleAfter) return;
    await refresh();
  }

  /// The background task's run while the app process is alive. Notifies only
  /// when the app is not on screen.
  Future<void> refreshForBackground() async {
    final summary = await refresh();
    final onScreen =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (onScreen || !_prefs.newEpisodeNotifications) return;
    try {
      await ref.read(episodeNotifierProvider).show(summary.newEpisodes);
    } on Object catch (e, s) {
      _log.warning('Could not notify about new episodes', e, s);
    }
  }

  /// Takes over what a background run stored while the app was away.
  Future<void> reloadFromStorage() async {
    final prefs = _prefs;
    await prefs.reload();
    if (!ref.mounted || state.running) return;
    state = FeedRefreshState(
      failed: state.failed,
      failure: state.failure,
      lastRefreshed: prefs.lastFeedRefreshAt,
    );
  }
}

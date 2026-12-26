import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/features/inbox/data/app_refresh_port.dart';
import 'package:pod_cast_app/features/inbox/data/local_episode_notifier.dart';
import 'package:pod_cast_app/features/inbox/data/sqflite_inbox_repository.dart';
import 'package:pod_cast_app/features/inbox/domain/episode_notifier.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';

final inboxRepositoryProvider = Provider<InboxRepository>(
  (ref) => SqfliteInboxRepository(
    ref.watch(databaseProvider),
    ref.watch(tableChangeBusProvider),
    clock: ref.watch(clockProvider),
  ),
);

final episodeNotifierProvider = Provider<EpisodeNotifier>(
  (ref) => LocalEpisodeNotifier(),
);

/// Registered in `bootstrap`; null in tests.
final appRefreshPortProvider = Provider<AppRefreshPort?>((_) => null);

/// Rows loaded at first and added each time the list nears its end.
const kInboxPageSize = 100;

/// How many episodes the Inbox has asked for.
final inboxLimitProvider = NotifierProvider<InboxLimit, int>(InboxLimit.new);

class InboxLimit extends Notifier<int> {
  @override
  int build() {
    // Each filter starts at the first page.
    ref.watch(inboxFilterProvider);
    return kInboxPageSize;
  }

  void more() => state += kInboxPageSize;
}

/// The stored played state and position of one episode.
final episodeStateProvider = StreamProvider.autoDispose
    .family<EpisodeState?, String>(
      (ref, id) => ref.watch(inboxRepositoryProvider).watchState(id),
    );

final newEpisodeCountProvider = StreamProvider<int>(
  (ref) => ref.watch(inboxRepositoryProvider).watchNewCount(),
);

/// Episodes whose rows have yet to flash after the refresh that found them.
final inboxHighlightProvider = NotifierProvider<InboxHighlight, Set<String>>(
  InboxHighlight.new,
);

class InboxHighlight extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void show(Iterable<String> ids) => state = ids.toSet();

  void done(String id) => state = {...state}..remove(id);
}

/// The Inbox under one filter. A family, so that the list of one filter is
/// never shown under another.
final inboxProvider = StreamProvider.autoDispose
    .family<List<InboxItem>, InboxFilter>(
      (ref, filter) => ref
          .watch(inboxRepositoryProvider)
          .watch(limit: ref.watch(inboxLimitProvider), filter: filter),
    );

final inboxFilterProvider =
    NotifierProvider<InboxFilterController, InboxFilter>(
      InboxFilterController.new,
    );

class InboxFilterController extends Notifier<InboxFilter> {
  @override
  InboxFilter build() => InboxFilter.all;

  void select(InboxFilter filter) => state = filter;
}

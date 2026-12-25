import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/features/inbox/data/app_refresh_port.dart';
import 'package:pod_cast_app/features/inbox/data/local_episode_notifier.dart';
import 'package:pod_cast_app/features/inbox/data/sqflite_inbox_repository.dart';
import 'package:pod_cast_app/features/inbox/domain/episode_notifier.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';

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
  int build() => kInboxPageSize;

  void more() => state += kInboxPageSize;
}

final inboxProvider = StreamProvider<List<InboxItem>>(
  (ref) => ref
      .watch(inboxRepositoryProvider)
      .watch(limit: ref.watch(inboxLimitProvider)),
);

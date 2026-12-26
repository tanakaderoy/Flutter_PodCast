import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/features/account/data/auth_providers.dart';
import 'package:pod_cast_app/features/library/domain/imported_feed_refresher.dart';
import 'package:pod_cast_app/features/player/domain/progress_policy.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/features/sync/data/cloud_sync_repository.dart';
import 'package:pod_cast_app/features/sync/data/firestore_remote_sync_store.dart';
import 'package:pod_cast_app/features/sync/data/noop_sync_repository.dart';
import 'package:pod_cast_app/features/sync/data/sqflite_sync_store.dart';
import 'package:pod_cast_app/features/sync/data/sync_engine.dart';
import 'package:pod_cast_app/features/sync/domain/remote_sync_store.dart';
import 'package:pod_cast_app/features/sync/domain/sync_records.dart';
import 'package:pod_cast_app/features/sync/domain/sync_repository.dart';

final remoteSyncStoreProvider = Provider<RemoteSyncStore>(
  (_) => FirestoreRemoteSyncStore(),
);

/// Cloud sync, or nothing when Firebase is not set up. Signed out it is idle.
final syncRepositoryProvider = Provider<SyncRepository>((ref) {
  if (!ref.watch(firebaseAvailableProvider)) return const NoopSyncRepository();
  final bus = ref.watch(tableChangeBusProvider);
  final clock = ref.watch(clockProvider);
  final sync = CloudSyncRepository(
    engine: SyncEngine(
      SqfliteSyncStore(ref.watch(databaseProvider), bus, clock: clock),
      ref.watch(remoteSyncStoreProvider),
      onMerged: (kind, records) => unawaited(_onMerged(ref, records)),
    ),
    prefs: ref.watch(appPreferencesProvider),
    bus: bus,
    uids: ref
        .watch(authRepositoryProvider)
        .authStateChanges()
        .map((user) => user?.uid),
    signOut: ref.watch(authRepositoryProvider).signOut,
    foreground:
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
    clock: clock,
  );
  final lifecycle = AppLifecycleListener(
    onResume: () => sync.setForeground(true),
    onPause: () => sync.setForeground(false),
  );
  final engine = ref.watch(playbackEngineProvider);
  final playing = engine.snapshots
      .map((s) => s.playing)
      .distinct()
      .listen(sync.setPlaying);
  final episode = engine.nowPlaying
      .map((now) => now?.episode.id)
      .distinct()
      .listen((_) => sync.episodeChanged());
  ref.onDispose(() {
    lifecycle.dispose();
    unawaited(playing.cancel());
    unawaited(episode.cancel());
    unawaited(sync.dispose());
  });
  return sync;
});

final syncStatusProvider = StreamProvider<SyncStatus>(
  (ref) => ref.watch(syncRepositoryProvider).status,
);

/// Fetches the episodes of shows followed on another device, and moves the
/// paused episode to where it was left there.
Future<void> _onMerged(Ref ref, List<SyncRecord> records) async {
  final podcasts = ref.read(podcastRepositoryProvider);
  final engine = ref.read(playbackEngineProvider);
  final current = engine.currentNowPlaying?.episode.id;
  final unfetched = <String>[];
  for (final record in records) {
    switch (record) {
      case SubscriptionRecord(subscribed: true, :final feedUrl):
        if (await podcasts.isStale(feedUrl)) unfetched.add(feedUrl);
      case ProgressRecord(:final episodeId, :final positionMs, :final played)
          when episodeId == current:
        final position =
            ProgressPolicy.resumeAt(
              saved: Duration(milliseconds: positionMs),
              played: played,
            ) ??
            Duration.zero;
        final off = (position - engine.currentSnapshot.position).abs();
        if (off > const Duration(seconds: 5)) {
          await engine.adoptPosition(episodeId, position);
        }
      case SubscriptionRecord() || ProgressRecord():
        break;
    }
  }
  await ImportedFeedRefresher(podcasts).refresh(unfetched);
}

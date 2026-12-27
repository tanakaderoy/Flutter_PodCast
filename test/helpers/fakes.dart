// Fakes shared by widget and provider tests; grows with each feature.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:pod_cast_app/core/utils/streams.dart';
import 'package:pod_cast_app/features/account/domain/auth_repository.dart';
import 'package:pod_cast_app/features/discover/domain/continue_listening_repository.dart';
import 'package:pod_cast_app/features/downloads/domain/download_engine.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/downloads/domain/download_repository.dart';
import 'package:pod_cast_app/features/downloads/domain/podcast_download_settings.dart';
import 'package:pod_cast_app/features/downloads/domain/podcast_settings_repository.dart';
import 'package:pod_cast_app/features/inbox/domain/episode_notifier.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:pod_cast_app/features/library/domain/library_repository.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/domain/playback_engine.dart';
import 'package:pod_cast_app/features/player/domain/playback_speed.dart';
import 'package:pod_cast_app/features/player/domain/progress_store.dart';
import 'package:pod_cast_app/features/player/domain/sleep_timer.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:pod_cast_app/features/queue/domain/queue_repository.dart';
import 'package:pod_cast_app/features/sync/domain/sync_repository.dart';
import 'package:pod_cast_app/features/transcripts/data/network_status.dart';
import 'package:podcast_core/podcast_core.dart';

/// In-memory [ItunesApi].
class FakeItunesApi implements ItunesApi {
  FakeItunesApi({
    this.charts = const Ok([]),
    this.searchResults = const {},
    this.episodeSearchResults = const {},
    this.lookups = const {},
  });

  Result<List<ChartEntry>> charts;

  /// Per-genre charts; a genre that isn't listed gets [charts].
  final genreCharts = <int, Result<List<ChartEntry>>>{};

  /// The genre of each chart request, in order.
  final chartRequests = <int?>[];

  /// When set, chart requests wait for this before answering.
  Completer<void>? chartGate;
  Map<String, Result<List<PodcastSearchResult>>> searchResults;
  Map<String, Result<List<EpisodeSearchResult>>> episodeSearchResults;
  Map<int, PodcastSearchResult> lookups;
  final searches = <String>[];
  final episodeSearches = <String>[];

  /// When set, searches wait for this before answering.
  Completer<void>? gate;

  @override
  Future<Result<List<ChartEntry>>> topCharts({
    int limit = 50,
    int? genreId,
  }) async {
    chartRequests.add(genreId);
    await chartGate?.future;
    return genreCharts[genreId] ?? charts;
  }

  @override
  Future<Result<List<PodcastSearchResult>>> search(
    String term, {
    int limit = 50,
  }) async {
    searches.add(term);
    await gate?.future;
    return searchResults[term] ?? const Ok([]);
  }

  @override
  Future<Result<List<EpisodeSearchResult>>> searchEpisodes(
    String term, {
    int limit = 50,
  }) async {
    episodeSearches.add(term);
    await gate?.future;
    return episodeSearchResults[term] ?? const Ok([]);
  }

  @override
  Future<Result<List<PodcastSearchResult>>> lookup(List<int> ids) async =>
      Ok([for (final id in ids) ?lookups[id]]);
}

PodcastSearchResult searchResult(int id, {String? title}) =>
    PodcastSearchResult(
      itunesId: id,
      title: title ?? 'Show $id',
      author: 'Author $id',
      feedUrl: 'https://feeds.test/$id.xml',
    );

ChartEntry chartEntry(int id) =>
    ChartEntry(itunesId: id, title: 'Chart $id', author: 'Author $id');

/// In-memory [PodcastRepository].
class FakePodcastRepository implements PodcastRepository {
  final podcasts = <String, Podcast>{};
  final episodes = <String, List<EpisodeWithState>>{};
  Result<void> refreshResult = const Ok(null);
  bool stale = true;
  int refreshes = 0;
  final _changes = StreamController<void>.broadcast();

  void put(Podcast p, List<Episode> eps) {
    podcasts[p.feedUrl] = p;
    episodes[p.feedUrl] = [for (final e in eps) EpisodeWithState(e)];
    _changes.add(null);
  }

  @override
  Future<Result<void>> refresh(String feedUrl) async {
    refreshes++;
    return refreshResult;
  }

  @override
  Future<bool> isStale(String feedUrl, {Duration? maxAge}) async => stale;

  @override
  Future<void> ensurePodcast(Podcast podcast) async {
    podcasts.putIfAbsent(podcast.feedUrl, () => podcast);
    _changes.add(null);
  }

  @override
  Future<void> ensureEpisode(Podcast podcast, Episode episode) async {
    podcasts.putIfAbsent(podcast.feedUrl, () => podcast);
    final list = episodes.putIfAbsent(podcast.feedUrl, () => []);
    if (!list.any((e) => e.episode.id == episode.id)) {
      list.add(EpisodeWithState(episode));
    }
    _changes.add(null);
  }

  Stream<T> _watch<T>(T Function() read) async* {
    yield read();
    await for (final _ in _changes.stream) {
      yield read();
    }
  }

  @override
  Stream<Podcast?> watchPodcast(String feedUrl) =>
      _watch(() => podcasts[feedUrl]);

  @override
  Stream<List<EpisodeWithState>> watchEpisodes(String feedUrl) =>
      _watch(() => episodes[feedUrl] ?? const []);

  @override
  Future<Episode?> episode(String id) async {
    for (final list in episodes.values) {
      for (final e in list) {
        if (e.episode.id == id) return e.episode;
      }
    }
    return null;
  }

  @override
  Future<Podcast?> podcast(String feedUrl) async => podcasts[feedUrl];
}

Episode testEpisode(String feedUrl, int n) => Episode(
  id: Episode.idOf(feedUrl, 'g$n'),
  feedUrl: feedUrl,
  guid: 'g$n',
  title: 'Episode $n',
  description: 'About episode $n',
  audioUrl: 'https://cdn.test/$n.mp3',
  duration: const Duration(minutes: 30),
  publishedAt: DateTime.utc(2026, 1, n),
);

/// [PlaybackEngine] backed by StreamControllers; records calls.
class FakePlaybackEngine implements PlaybackEngine {
  final _snapshots = StreamController<PlayerSnapshot>.broadcast();
  final _now = StreamController<NowPlaying?>.broadcast();
  final calls = <String>[];
  final speeds = <double>[];
  NowPlaying? _current;
  PlayerSnapshot _snapshot = PlayerSnapshot.idle;
  Duration? lastStartAt;
  bool? lastAutoplay;

  /// When set, [playEpisode] throws it (simulates an audio load failure).
  Object? playError;

  void emit(PlayerSnapshot s) {
    _snapshot = s;
    _snapshots.add(s);
  }

  @override
  Stream<PlayerSnapshot> get snapshots =>
      currentThen(() => _snapshot, _snapshots.stream);

  @override
  Stream<NowPlaying?> get nowPlaying =>
      currentThen(() => _current, _now.stream);

  @override
  Stream<Duration> get position => const Stream.empty();

  @override
  NowPlaying? get currentNowPlaying => _current;

  @override
  PlayerSnapshot get currentSnapshot => _snapshot;

  @override
  Future<void> playEpisode(
    Episode episode, {
    Podcast? podcast,
    Duration? startAt,
    bool autoplay = true,
  }) async {
    calls.add('playEpisode:${episode.id}');
    if (playError case final error?) throw error;
    lastStartAt = startAt;
    lastAutoplay = autoplay;
    _current = NowPlaying(episode: episode, podcast: podcast);
    _now.add(_current);
    emit(_snapshot.copyWith(playing: autoplay, position: startAt));
  }

  @override
  void restoreEpisode(
    Episode episode, {
    Podcast? podcast,
    Duration position = Duration.zero,
    Duration? duration,
  }) {
    calls.add('restoreEpisode:${episode.id}');
    _current = NowPlaying(episode: episode, podcast: podcast);
    _now.add(_current);
    emit(PlayerSnapshot(position: position, duration: duration));
  }

  @override
  Future<void> adoptPosition(String episodeId, Duration position) async =>
      calls.add('adopt:$episodeId:$position');

  @override
  Future<void> play() async {
    calls.add('play');
    emit(_snapshot.copyWith(playing: true));
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    emit(_snapshot.copyWith(playing: false));
  }

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<void> seek(Duration position) async => calls.add('seek:$position');

  @override
  Future<void> seekBy(Duration delta) async => calls.add('seekBy:$delta');

  @override
  Future<void> saveProgress() async => calls.add('save');

  @override
  void refreshControls() => calls.add('refreshControls');

  @override
  Future<void> setSpeed(double speed) async {
    speeds.add(speed);
    emit(_snapshot.copyWith(speed: speed));
  }

  @override
  bool supportsAudioEffects = true;
  bool? skipSilence;
  bool? volumeBoost;

  @override
  Future<void> setSkipSilence(bool enabled) async => skipSilence = enabled;

  @override
  Future<void> setVolumeBoost(bool enabled) async => volumeBoost = enabled;

  final _sleepTimers = StreamController<SleepTimer?>.broadcast();
  SleepTimer? currentSleepTimer;

  void emitSleepTimer(SleepTimer? timer) {
    currentSleepTimer = timer;
    _sleepTimers.add(timer);
  }

  @override
  Stream<SleepTimer?> get sleepTimer =>
      currentThen(() => currentSleepTimer, _sleepTimers.stream);

  @override
  void setSleepTimer(Duration duration) =>
      emitSleepTimer(SleepTimer(remaining: duration, total: duration));

  @override
  void sleepAtEndOfEpisode() => emitSleepTimer(const SleepTimer.endOfEpisode());

  @override
  void extendSleepTimer(Duration by) =>
      setSleepTimer(currentSleepTimer!.remaining! + by);

  @override
  void cancelSleepTimer() => emitSleepTimer(null);
}

/// In-memory [ShowSpeedStore].
class FakeShowSpeedStore implements ShowSpeedStore {
  final speeds = <String, double>{};
  final _changes = StreamController<void>.broadcast(sync: true);

  @override
  Future<double?> load(String feedUrl) async => speeds[feedUrl];

  @override
  Stream<double?> watch(String feedUrl) => currentThen(
    () => speeds[feedUrl],
    _changes.stream.map((_) => speeds[feedUrl]),
  );

  @override
  Future<void> save(String feedUrl, double? speed) async {
    if (speed == null) {
      speeds.remove(feedUrl);
    } else {
      speeds[feedUrl] = speed;
    }
    _changes.add(null);
  }
}

/// In-memory [ProgressStore].
class FakeProgressStore implements ProgressStore {
  final states = <String, EpisodeState>{};
  (Episode, Podcast?, EpisodeState)? last;

  @override
  Future<EpisodeState?> load(String episodeId) async => states[episodeId];

  @override
  Future<void> save(EpisodeState state) async =>
      states[state.episodeId] = state;

  @override
  Future<(Episode, Podcast?, EpisodeState)?> lastPlayed() async => last;
}

/// In-memory [LibraryRepository].
class FakeLibraryRepository implements LibraryRepository {
  final subscribed = <String, Podcast>{};
  final subscribedAt = <String, int>{};
  final lastPlayedAt = <String, int>{};
  final latestEpisodeAt = <String, int>{};
  final unplayed = <String, int>{};
  final history = <HistoryEntry>[];
  var _seq = 0;
  final _changes = StreamController<void>.broadcast();

  Stream<T> _watch<T>(T Function() read) =>
      currentThen(read, _changes.stream.map((_) => read()));

  @override
  Stream<List<Podcast>> watchSubscriptions() =>
      _watch(() => subscribed.values.toList().reversed.toList());

  @override
  Stream<List<Podcast>> watchLibraryShows(LibrarySort sort) => _watch(() {
    final items = subscribed.values.toList();
    switch (sort) {
      case LibrarySort.recentlyUpdated:
        int updated(Podcast p) => math.max(
          latestEpisodeAt[p.feedUrl] ?? 0,
          subscribedAt[p.feedUrl] ?? 0,
        );
        items.sort((a, b) {
          final cmp = updated(b).compareTo(updated(a));
          if (cmp != 0) return cmp;
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        });
      case LibrarySort.titleAZ:
        items.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      case LibrarySort.recentlyPlayed:
        int played(Podcast p) => math.max(
          lastPlayedAt[p.feedUrl] ?? 0,
          subscribedAt[p.feedUrl] ?? 0,
        );
        items.sort((a, b) {
          final cmp = played(b).compareTo(played(a));
          if (cmp != 0) return cmp;
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        });
    }
    return items;
  });

  @override
  Future<List<Podcast>> subscriptions() async =>
      subscribed.values.toList().reversed.toList();

  @override
  Stream<List<HistoryEntry>> watchHistory({int limit = 200}) =>
      _watch(() => history.take(limit).toList());

  @override
  Future<void> clearHistory({String? exceptEpisodeId}) async {
    history.removeWhere((h) => h.episode.id != exceptEpisodeId);
    _changes.add(null);
  }

  void setHistory(List<HistoryEntry> entries) {
    history
      ..clear()
      ..addAll(entries);
    _changes.add(null);
  }

  @override
  Stream<Map<String, int>> watchUnplayedCounts() => _watch(() => {...unplayed});

  /// Sets a show's unplayed count and notifies watchers.
  void setUnplayed(String feedUrl, int count) {
    unplayed[feedUrl] = count;
    _changes.add(null);
  }

  @override
  Stream<List<Podcast>> watchRecentShows({int limit = 12}) => _watch(() {
    int recency(Podcast p) =>
        math.max(subscribedAt[p.feedUrl] ?? 0, lastPlayedAt[p.feedUrl] ?? 0);
    final items = subscribed.values.toList()
      ..sort((a, b) {
        final cmp = recency(b).compareTo(recency(a));
        if (cmp != 0) return cmp;
        final titleCmp = a.title.toLowerCase().compareTo(b.title.toLowerCase());
        return titleCmp != 0 ? titleCmp : a.feedUrl.compareTo(b.feedUrl);
      });
    return items.take(limit).toList();
  }).distinct(listEquals);

  @override
  Stream<bool> watchIsSubscribed(String feedUrl) =>
      _watch(() => subscribed.containsKey(feedUrl));

  @override
  Future<void> subscribe(Podcast podcast) async {
    subscribed[podcast.feedUrl] = podcast;
    subscribedAt[podcast.feedUrl] = ++_seq;
    _changes.add(null);
  }

  @override
  Future<void> unsubscribe(String feedUrl) async {
    subscribed.remove(feedUrl);
    _changes.add(null);
  }

  /// Records a playback timestamp for [feedUrl] and notifies watchers.
  void recordPlayed(String feedUrl, [int? timestamp]) {
    lastPlayedAt[feedUrl] = timestamp ?? ++_seq;
    _changes.add(null);
  }
}

/// Scriptable [AuthRepository].
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({this._user});

  AppUser? _user;
  final _changes = StreamController<void>.broadcast();
  Result<AppUser> nextSignIn = const Ok(
    AppUser(uid: 'u1', email: 'a@example.com', displayName: 'Ada'),
  );
  var signOuts = 0;

  @override
  Stream<AppUser?> authStateChanges() =>
      currentThen(() => _user, _changes.stream.map((_) => _user));

  @override
  Future<Result<AppUser>> signInWithGoogle() async {
    if (nextSignIn case Ok(:final value)) {
      _user = value;
      _changes.add(null);
    }
    return nextSignIn;
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    _user = null;
    _changes.add(null);
  }
}

/// Scriptable [SyncRepository].
class FakeSyncRepository implements SyncRepository {
  FakeSyncRepository([this._status = const SyncStatus(SyncPhase.idle)]);

  SyncStatus _status;
  final _changes = StreamController<void>.broadcast();
  Result<void> deleteResult = const Ok(null);
  int syncs = 0;
  int deletes = 0;
  int confirmations = 0;

  set current(SyncStatus value) {
    _status = value;
    _changes.add(null);
  }

  @override
  Stream<SyncStatus> get status =>
      currentThen(() => _status, _changes.stream.map((_) => _status));

  @override
  Future<void> syncNow() async => syncs++;

  @override
  void scheduleSync() {}

  @override
  Future<void> confirmAccount() async {
    confirmations++;
    current = const SyncStatus(SyncPhase.idle);
  }

  @override
  Future<Result<void>> deleteCloudData() async {
    deletes++;
    return deleteResult;
  }
}

/// In-memory [DownloadRepository].
class FakeNetworkStatus implements NetworkStatus {
  bool unmetered = true;
  final _changes = StreamController<void>.broadcast(sync: true);

  @override
  Future<bool> isUnmetered() async => unmetered;

  @override
  Stream<void> get changes => _changes.stream;

  void connect({required bool unmetered}) {
    this.unmetered = unmetered;
    _changes.add(null);
  }
}

class FakeDownloadRepository implements DownloadRepository {
  final rows = <String, DownloadInfo>{};
  final feeds = <String, String>{}; // episodeId -> feedUrl
  final _changes = StreamController<void>.broadcast(sync: true);

  Stream<T> _watch<T>(T Function() read) =>
      currentThen(read, _changes.stream.map((_) => read()));

  @override
  Stream<Map<String, DownloadInfo>> watchAll() => _watch(() => Map.of(rows));

  @override
  Stream<List<DownloadEntry>> watchEntries() => _watch(
    () => [
      for (final i in rows.values)
        if (entryEpisodes[i.episodeId] case final e?)
          DownloadEntry(info: i, episode: e),
    ],
  );

  /// Episode ids marked played.
  final played = <String>{};

  @override
  Future<List<String>> playedEpisodeIds() async => [
    for (final i in rows.values)
      if (i.isComplete && played.contains(i.episodeId)) i.episodeId,
  ];

  /// Episodes shown by [watchEntries].
  final entryEpisodes = <String, Episode>{};

  /// Optional podcast metadata for [watchStorageByPodcast].
  final podcasts = <String, Podcast>{};

  /// Played timestamps for [completeDownloadSnapshots].
  final playedAt = <String, DateTime>{};
  final playedNoticedAt = <String, DateTime>{};

  /// Subscribed feeds for [completeDownloadSnapshots]; empty treats all as subscribed.
  final subscribedFeeds = <String>{};

  @override
  Stream<DownloadUsage> watchUsage() => _watch(() {
    final done = rows.values.where((i) => i.isComplete);
    return DownloadUsage(
      count: done.length,
      bytes: done.fold(0, (a, i) => a + i.bytesDone),
      playedCount: done.where((i) => played.contains(i.episodeId)).length,
    );
  });

  @override
  Stream<List<PodcastStorageUsage>> watchStorageByPodcast() => _watch(() {
    final byFeed = <String, ({int count, int bytes})>{};
    for (final i in rows.values) {
      if (!i.isComplete) continue;
      final feed = feeds[i.episodeId] ?? entryEpisodes[i.episodeId]?.feedUrl;
      if (feed == null) continue;
      final prev = byFeed[feed] ?? (count: 0, bytes: 0);
      byFeed[feed] = (count: prev.count + 1, bytes: prev.bytes + i.bytesDone);
    }
    final items = [
      for (final e in byFeed.entries)
        PodcastStorageUsage(
          feedUrl: e.key,
          title: podcasts[e.key]?.title ?? e.key,
          artworkUrl: podcasts[e.key]?.artworkUrl,
          episodeCount: e.value.count,
          bytes: e.value.bytes,
        ),
    ]..sort((a, b) => b.bytes.compareTo(a.bytes));
    return items;
  });

  @override
  Future<List<DownloadedEpisodeSnapshot>> completeDownloadSnapshots() async => [
    for (final i in rows.values)
      if (i.isComplete)
        DownloadedEpisodeSnapshot(
          episodeId: i.episodeId,
          feedUrl:
              feeds[i.episodeId] ?? entryEpisodes[i.episodeId]?.feedUrl ?? '',
          downloadedAt: i.updatedAt,
          publishedAt: entryEpisodes[i.episodeId]?.publishedAt,
          isPlayed: played.contains(i.episodeId),
          playedAt: played.contains(i.episodeId) ? playedAt[i.episodeId] : null,
          playedNoticedAt: playedNoticedAt[i.episodeId],
          isAutomatic: i.automatic,
          isSubscribed:
              subscribedFeeds.isEmpty ||
              subscribedFeeds.contains(
                feeds[i.episodeId] ?? entryEpisodes[i.episodeId]?.feedUrl,
              ),
        ),
  ];

  @override
  Future<DownloadInfo?> get(String episodeId) async => rows[episodeId];

  @override
  Future<DownloadInfo?> byTaskId(String taskId) async =>
      rows.values.where((i) => i.taskId == taskId).firstOrNull;

  /// Makes [all] throw.
  var failAll = false;

  /// Makes [upsert] throw for this episode.
  String? failUpsertOf;

  @override
  Future<List<DownloadInfo>> all() async =>
      failAll ? throw StateError('cannot list') : rows.values.toList();

  @override
  Future<List<String>> episodeIdsForFeed(String feedUrl) async => [
    for (final e in rows.keys)
      if (feeds[e] == feedUrl) e,
  ];

  @override
  Future<int> downloadCountForFeed(String feedUrl) async => rows.values
      .where(
        (i) =>
            i.status != DownloadStatus.failed && feeds[i.episodeId] == feedUrl,
      )
      .length;

  @override
  Future<int> completeCountForFeed(String feedUrl) async => rows.values
      .where((i) => i.isComplete && feeds[i.episodeId] == feedUrl)
      .length;

  @override
  Future<void> upsert(DownloadInfo info) async {
    if (info.episodeId == failUpsertOf) throw StateError('cannot write');
    rows[info.episodeId] = info;
    _changes.add(null);
  }

  @override
  Future<void> delete(String episodeId) async {
    rows.remove(episodeId);
    _changes.add(null);
  }
}

/// In-memory [PodcastSettingsRepository].
class FakePodcastSettingsRepository implements PodcastSettingsRepository {
  final settings = <String, PodcastDownloadSettings>{};
  final _changes = StreamController<void>.broadcast(sync: true);

  Stream<T> _watch<T>(T Function() read) =>
      currentThen(read, _changes.stream.map((_) => read()));

  @override
  Stream<Map<String, PodcastDownloadSettings>> watchAll() =>
      _watch(() => Map.of(settings));

  @override
  Stream<PodcastDownloadSettings?> watchForPodcast(String feedUrl) =>
      _watch(() => settings[SafeUrl.canonicalFeedUrl(feedUrl)]);

  @override
  Future<Map<String, PodcastDownloadSettings>> all() async => Map.of(settings);

  @override
  Future<PodcastDownloadSettings?> getForPodcast(String feedUrl) async =>
      settings[SafeUrl.canonicalFeedUrl(feedUrl)];

  @override
  Future<void> setAutoDownload(String feedUrl, bool? value) async {
    final key = SafeUrl.canonicalFeedUrl(feedUrl);
    final current = settings[key] ?? PodcastDownloadSettings(feedUrl: key);
    final next = PodcastDownloadSettings(
      feedUrl: key,
      autoDownload: value,
      keepLatest: current.keepLatest,
    );
    if (next.isDefault) {
      settings.remove(key);
    } else {
      settings[key] = next;
    }
    _changes.add(null);
  }

  @override
  Future<void> setKeepLatest(String feedUrl, KeepLatestSetting? value) async {
    final key = SafeUrl.canonicalFeedUrl(feedUrl);
    final current = settings[key] ?? PodcastDownloadSettings(feedUrl: key);
    final next = PodcastDownloadSettings(
      feedUrl: key,
      autoDownload: current.autoDownload,
      keepLatest: value,
    );
    if (next.isDefault) {
      settings.remove(key);
    } else {
      settings[key] = next;
    }
    _changes.add(null);
  }
}

/// Scriptable [DownloadEngine]; tests push [EngineEvent]s.
class FakeDownloadEngine implements DownloadEngine {
  final _events = StreamController<EngineEvent>.broadcast(sync: true);
  final requests = <EngineRequest>[];
  final canceled = <String>[];
  final resumed = <String>[];
  var started = 0;
  var enqueueResult = true;
  var resumeResult = true;
  Set<String>? active;
  final replay = <EngineEvent>[];
  final wifiSettings = <bool>[];
  var notificationRequests = 0;

  void emit(EngineEvent e) => _events.add(e);

  @override
  Stream<EngineEvent> get events => _events.stream;

  @override
  Future<void> start() async {
    started++;
    // Like the platform: missed updates arrive asynchronously after start.
    for (final e in replay) {
      scheduleMicrotask(() => emit(e));
    }
  }

  @override
  Future<bool> enqueue(EngineRequest request) async {
    requests.add(request);
    return enqueueResult;
  }

  @override
  Future<void> cancel(String taskId) async => canceled.add(taskId);

  @override
  Future<bool> resume(String taskId) async {
    resumed.add(taskId);
    return resumeResult;
  }

  @override
  Future<void> setWifiOnly(bool wifiOnly) async => wifiSettings.add(wifiOnly);

  @override
  Future<void> requestNotificationPermission() async => notificationRequests++;

  @override
  Future<Set<String>> activeTaskIds() async =>
      active ??
      {for (final r in requests) r.taskId}.difference(canceled.toSet());
}

/// In-memory [DownloadFiles] rooted at `/files`.
class FakeDownloadFiles implements DownloadFiles {
  final sizes = <String, int>{};

  /// Paths whose deletion throws.
  final undeletable = <String>{};

  @override
  Future<String> resolve(String relativePath) async => '/files/$relativePath';

  @override
  Future<bool> exists(String absolutePath) async =>
      sizes.containsKey(absolutePath);

  @override
  Future<int?> length(String absolutePath) async => sizes[absolutePath];

  @override
  Future<List<String>> list(String relativeDirectory) async => [
    for (final path in sizes.keys)
      if (path.startsWith('/files/$relativeDirectory/'))
        path.substring('/files/'.length),
  ];

  @override
  Future<void> delete(String absolutePath) async {
    if (undeletable.contains(absolutePath)) {
      throw StateError('cannot delete $absolutePath');
    }
    sizes.remove(absolutePath);
  }
}

/// In-memory [ContinueListeningRepository]; tests replace [items].
class FakeContinueListeningRepository implements ContinueListeningRepository {
  FakeContinueListeningRepository([this._items = const []]);

  List<InProgressEpisode> _items;
  final _changes = StreamController<void>.broadcast();

  set items(List<InProgressEpisode> value) {
    _items = value;
    _changes.add(null);
  }

  @override
  Stream<List<InProgressEpisode>> watchInProgress({
    int limit = 10,
    String? loadedEpisodeId,
  }) {
    List<InProgressEpisode> read() => _items
        .where(
          (i) =>
              i.position >= const Duration(seconds: 5) ||
              i.episodeId == loadedEpisodeId,
        )
        .take(limit)
        .toList();
    return currentThen(read, _changes.stream.map((_) => read()));
  }
}

/// In-memory [QueueRepository]; queue episodes with [seed].
class FakeQueueRepository implements QueueRepository {
  final queued = <QueuedEpisode>[];
  final _changes = StreamController<void>.broadcast(sync: true);

  /// Episodes [playNext] and [addLast] can find.
  final known = <String, QueuedEpisode>{};

  List<String> get ids => [for (final q in queued) q.episode.id];

  /// When set, [remove] waits for this.
  Completer<void>? removeGate;

  void seed(List<Episode> episodes, {Podcast? podcast}) {
    for (final e in episodes) {
      final q = QueuedEpisode(e, podcast: podcast);
      known[e.id] = q;
      queued.add(q);
    }
    _changes.add(null);
  }

  @override
  Stream<List<QueuedEpisode>> watch() => currentThen(
    () => List.of(queued),
    _changes.stream.map((_) => List.of(queued)),
  );

  @override
  Future<List<QueuedEpisode>> items() async => List.of(queued);

  QueuedEpisode _take(String id) {
    final found =
        known[id] ?? QueuedEpisode(testEpisode('https://feeds.test/a.xml', 1));
    queued.removeWhere((q) => q.episode.id == id);
    return found;
  }

  @override
  Future<void> playNext(String episodeId) async {
    queued.insert(0, _take(episodeId));
    _changes.add(null);
  }

  @override
  Future<void> addLast(String episodeId) async {
    final item = _take(episodeId);
    queued.add(item);
    _changes.add(null);
  }

  @override
  Future<QueueSlot?> remove(String episodeId) async {
    await removeGate?.future;
    final order = ids;
    if (!order.contains(episodeId)) return null;
    queued.removeAt(order.indexOf(episodeId));
    _changes.add(null);
    return (episodeId: episodeId, order: order, addedAt: 0);
  }

  @override
  Future<void> reorder(List<String> episodeIds) async {
    final byId = {for (final q in queued) q.episode.id: q};
    var next = 0;
    final listed = episodeIds.toSet();
    final ordered = [
      for (final q in queued)
        listed.contains(q.episode.id) ? byId[episodeIds[next++]]! : q,
    ];
    queued
      ..clear()
      ..addAll(ordered);
    _changes.add(null);
  }

  @override
  Future<List<QueueSlot>> clear() async {
    final order = ids;
    final slots = [
      for (final id in order) (episodeId: id, order: order, addedAt: 0),
    ];
    queued.clear();
    _changes.add(null);
    return slots;
  }

  @override
  Future<void> restore(List<QueueSlot> slots) async {
    final byId = {...known, for (final q in queued) q.episode.id: q};
    final order = restoredOrder(ids, slots);
    queued
      ..clear()
      ..addAll([for (final id in order) byId[id]!]);
    _changes.add(null);
  }
}

/// In-memory [InboxRepository]; tests set [items].
class FakeInboxRepository implements InboxRepository {
  List<InboxItem> _items = const [];
  final _changes = StreamController<void>.broadcast(sync: true);

  /// What a refresh "finds", by feed URL.
  final added = <String, List<NewEpisode>>{};

  /// Feeds that have never been fetched.
  final unfetched = <String>{};

  /// States stored by marks and [undoMarks].
  final states = <String, EpisodeState>{};

  set items(List<InboxItem> value) {
    _items = value;
    _changes.add(null);
  }

  /// Episodes flagged new, and archived ones.
  final fresh = <String>{};
  final archived = <String>{};

  List<InboxItem> _read(int limit, InboxFilter filter) => [
    for (final i
        in _items
            .where(
              (i) => !archived.contains(i.episode.id) && _matches(i, filter),
            )
            .take(limit))
      InboxItem(
        EpisodeWithState(i.episode, states[i.episode.id]),
        podcastTitle: i.podcastTitle,
        artworkUrl: i.artworkUrl,
        isNew: fresh.contains(i.episode.id) && states[i.episode.id] == null,
      ),
  ];

  int get _newCount => fresh
      .where((id) => !archived.contains(id) && !states.containsKey(id))
      .length;

  @override
  Stream<int> watchNewCount() =>
      currentThen(() => _newCount, _changes.stream.map((_) => _newCount));

  @override
  Future<void> markNew(Iterable<String> episodeIds) async {
    fresh.addAll(episodeIds);
    _changes.add(null);
  }

  @override
  Future<List<String>> markAllSeen() async {
    final ids = fresh.toList();
    fresh.clear();
    _changes.add(null);
    return ids;
  }

  @override
  Future<int> archive(String episodeId) async {
    final previous = archived.contains(episodeId)
        ? 2
        : (fresh.contains(episodeId) ? 1 : 0);
    archived.add(episodeId);
    _changes.add(null);
    return previous;
  }

  @override
  Future<void> unarchive(String episodeId, int previous) async {
    if (previous != 2) archived.remove(episodeId);
    _changes.add(null);
  }

  @override
  Stream<List<InboxItem>> watch({
    required int limit,
    InboxFilter filter = InboxFilter.all,
  }) {
    watchCalls.add((filter, limit));
    List<InboxItem> read() => _read(limit, filter);
    return currentThen(
      read,
      Stream<void>.multi((out) {
        final subs = [
          _changes.stream.listen(out.addSync),
          ?downloads?._changes.stream.listen(out.addSync),
        ];
        out.onCancel = () async {
          for (final sub in subs) {
            await sub.cancel();
          }
        };
      }).map((_) => read()),
    );
  }

  /// The filter and limit of each [watch] call.
  final watchCalls = <(InboxFilter, int)>[];

  /// Where the Downloaded filter looks.
  FakeDownloadRepository? downloads;

  bool _matches(InboxItem i, InboxFilter filter) => switch (filter) {
    InboxFilter.all => true,
    InboxFilter.unplayed => !(states[i.episode.id]?.played ?? false),
    InboxFilter.downloaded =>
      downloads?.rows[i.episode.id]?.isComplete ?? false,
  };

  @override
  Future<FeedMark> mark(String feedUrl) async =>
      (fetched: !unfetched.contains(feedUrl), newest: null);

  @override
  Future<List<NewEpisode>> addedSince(
    String feedUrl, {
    required DateTime since,
    DateTime? publishedAfter,
  }) async => added[feedUrl] ?? const [];

  @override
  Future<MarkUndo> markPlayed(Episode episode) async =>
      _mark(episode, played: true);

  @override
  Future<MarkUndo> markUnplayed(Episode episode) async =>
      _mark(episode, played: false);

  MarkUndo _mark(Episode episode, {required bool played}) {
    final previous = states[episode.id];
    final written = states[episode.id] = EpisodeState(
      episodeId: episode.id,
      feedUrl: episode.feedUrl,
      position: Duration.zero,
      played: played,
      updatedAt: DateTime.utc(2026),
    );
    _changes.add(null);
    return (previous: previous, written: written);
  }

  /// The shows' episodes, for [markOlderPlayed].
  final catalogue = <Episode>[];

  /// The episode id and exception of each [markOlderPlayed] call.
  final olderCalls = <(String, String?)>[];

  @override
  Future<Map<String, MarkUndo>> markOlderPlayed(
    Episode episode, {
    String? exceptId,
  }) async {
    olderCalls.add((episode.id, exceptId));
    final published = episode.publishedAt;
    return {
      for (final e in catalogue)
        if (published != null &&
            e.feedUrl == episode.feedUrl &&
            e.id != exceptId &&
            (e.publishedAt?.isBefore(published) ?? false) &&
            !(states[e.id]?.played ?? false))
          e.id: _mark(e, played: true),
    };
  }

  @override
  Future<Map<String, MarkUndo>> markAllPlayed(
    String feedUrl, {
    String? exceptId,
  }) async {
    final key = SafeUrl.canonicalFeedUrl(feedUrl);
    return {
      for (final e in catalogue)
        if (e.feedUrl == key &&
            e.id != exceptId &&
            !(states[e.id]?.played ?? false))
          e.id: _mark(e, played: true),
    };
  }

  @override
  Future<void> undoMarks(Map<String, MarkUndo> marks) async {
    for (final MapEntry(key: id, value: mark) in marks.entries) {
      if (states[id] != mark.written) continue;
      if (mark.previous case final previous?) {
        states[id] = previous;
      } else {
        states.remove(id);
      }
    }
    _changes.add(null);
  }

  @override
  Future<EpisodeState?> state(String episodeId) async => states[episodeId];

  @override
  Stream<EpisodeState?> watchState(String episodeId) => currentThen(
    () => states[episodeId],
    _changes.stream.map((_) => states[episodeId]),
  );
}

/// Records notifications and answers the permission request with [granted].
class FakeEpisodeNotifier implements EpisodeNotifier {
  bool granted = true;
  int permissionRequests = 0;
  bool permitted = true;

  @override
  Future<bool> hasPermission() async => permitted;
  final shown = <List<NewEpisode>>[];
  final _opened = StreamController<void>.broadcast();

  void open() => _opened.add(null);

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return granted;
  }

  @override
  Future<void> show(List<NewEpisode> episodes) async => shown.add(episodes);

  @override
  Stream<void> get opened => _opened.stream;
}

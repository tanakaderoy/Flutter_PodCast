# Architecture: Podcast App (modernized)

Owner: Tech Lead. Status: **accepted** for the foundation PR. Companion: [`MIGRATION_PLAN.md`](MIGRATION_PLAN.md).
Product context: [`docs/product/ROADMAP.md`](../product/ROADMAP.md) (issues #2-#17). Visual design: `docs/design/`.
CI: `.github/workflows/ci.yml`, `docs/ci/CI.md`.

All versions below were verified against pub.dev / the Flutter release feed on **2026-12-24**.

## 1. Context and constraints

The legacy app (`lib/`, ~3.4k lines) is a 2020 Flutter app: Dart 2.6, no null safety, `audioplayers` 0.14,
`audio_service` 0.6, `webfeed`, Firebase 0.x with mandatory Google sign-in, Firestore "favorites",
Gradle 5.6 / AGP 3.5, global singletons and `dart_notification_center` as an event bus. Nothing is
salvageable as code; we keep the **applicationId**, the **launcher icons**, the **Firebase project**
(`podcast-94ce0`) and the **feature set** (search, top podcasts, podcast detail, player, library).

**Tooling decisions (drive several choices below):** CI (`ci.yml`: format -> analyze -> test -> release APK + PR comment) is the gate for every PR. Therefore:

1. **No code generation** (no build_runner, freezed, json_serializable, riverpod_generator, drift).
   Simpler builds, no generated files to keep in sync, and faster CI.
2. **Pure-Dart core package** (`packages/podcast_core`) holds the logic-heavy, platform-free code
   (models, RSS parser, iTunes client, date/duration parsing). It is testable with plain `dart test`
   (no Flutter needed) in seconds, and keeps a clean dependency boundary.
   Note: `sqflite_common_ffi`/`sqlite3` 3.x build hooks do **not** run on an Android host, so DB tests run in CI only.
3. **Small commits that each pass CI.** The migration plan is ordered so every step compiles.

## 2. Toolchain and platform versions

| Item | Version | Notes |
|---|---|---|
| Flutter | **3.50.4** stable (2026-12-21) | Matches `FLUTTER_VERSION` in `ci.yml`/`release.yml`. |
| Dart | 3.14.4 (bundled) | Local Dart 3.14.5 formats identically. |
| `environment.sdk` | `^3.14.0` | Null safety, records, patterns, sealed classes, dot shorthands available. |
| `environment.flutter` | `>=3.50.0` | |
| Material library | **`package:material_ui`** `^1.14.0` | `package:flutter/material.dart` is **deprecated since 3.47**; go_router 18, riverpod 3.5, cached_network_image 4 all depend on `material_ui`. Always `import 'package:material_ui/material_ui.dart';` (Cupertino: `package:cupertino_ui`). |
| Lints | `flutter_lints` ^6.0.0 + strict language modes | See section 13. |
| Gradle | **9.5.0** | Flutter 3.50 template default. Wrapper jar/gradlew are git-ignored; the Flutter tool injects them. |
| Android Gradle Plugin | **9.3.1** | Template default; with `android.newDsl=false`, `android.builtInKotlin=false` (template flags). |
| Kotlin Gradle Plugin | **2.4.20** | Applied by the Flutter Gradle plugin when `builtInKotlin=false`. |
| Java | 17 (Temurin in CI) | `compileOptions`/`jvmTarget` 17. |
| compileSdk / targetSdk / minSdk | `flutter.compileSdkVersion` (36) / `flutter.targetSdkVersion` (36) / `flutter.minSdkVersion` (24) | Use the Flutter-provided values; do not hard-code. |
| NDK | `flutter.ndkVersion` (28.2.13676358) | |
| Gradle DSL | **Kotlin DSL** (`*.gradle.kts`) with declarative `plugins {}` | Exact file contents in MIGRATION_PLAN step 2. |
| Android namespace / applicationId | `com.mazivanhanga.tanaka.pod_cast_app` | Unchanged so the app upgrades in place. |
| iOS bundle id | `com.mazivanhanga.tanaka.podCastApp` | Unchanged; iOS is "keep compiling", Android is the priority. |

## 3. Key decisions (ADR summary)

| # | Decision | Choice | Why / rejected alternatives |
|---|---|---|---|
| D1 | State management + DI | **Riverpod 3.5 (`flutter_riverpod` ^3.5.0), hand-written providers, no codegen** | Riverpod 3's `Notifier`/`AsyncNotifier`/`StreamNotifier` and `.family` cover everything without `riverpod_generator`. Providers double as the DI container (override in tests and in `bootstrap`). Bloc rejected (more boilerplate); `get_it` unnecessary. `hooks_riverpod` not used. |
| D2 | Routing | **go_router ^18.2.1** with `StatefulShellRoute.indexedStack` | Bottom-nav tabs keep their own stacks; the shell scaffold hosts the persistent mini-player above the `NavigationBar`. Full-screen player is a root-navigator route. No `go_router_builder` (codegen). |
| D3 | Audio | **just_audio ^0.10.6 + audio_service ^0.18.19 + audio_session ^0.2.4** | Mature, maintained (2026-06). `audio_service` gives the foreground service, media notification, lock screen, Bluetooth/headset buttons. `just_audio_background` rejected (still beta, less control over queue/custom actions). |
| D4 | Networking | **`http` ^1.7.0** with an injected `http.Client` | Small API surface, `MockClient` for tests from `package:http/testing.dart`. Dio not needed (no interceptors/auth). |
| D5 | RSS parsing | **Hand-written parser on `xml` ^7.2.0**, in `podcast_core` | `webfeed` is abandoned (2021, SDK `<3.0`). `dart_rss`, `webfeed_plus`, `webfeed_revised` all pin `xml ^6` and lag on Podcasting 2.0 (`podcast:chapters`, `podcast:transcript`) which the roadmap needs (#16, #17). A ~300-line parser we own, covered by fixture tests, is less risk. |
| D6 | Models | **Hand-written immutable classes** (`final` fields, `const` ctors, `copyWith`, `==`/`hashCode` via `Object.hash`), `fromJson`/`toMap` by hand | No codegen (see section 1). Sealed classes + switch for unions. |
| D7 | Errors | `Result<T>` sealed type in `podcast_core` for repository boundaries; `AsyncValue` in UI | Repos never throw across the boundary for expected failures (network, parse). Notifiers map `Failure` into `AsyncError` or UI state. |
| D8 | Local persistence | **sqflite ^2.4.8** with hand-written SQL, versioned migrations, and a tiny table-change bus for reactive `watch*` streams | Drift is better ergonomically but requires `build_runner` (D6 rationale). Isar/Hive are effectively unmaintained or in flux. Relational data (podcasts/episodes/state/queue/downloads) suits SQL. |
| D9 | Key-value settings | **shared_preferences ^2.5.6** (`SharedPreferencesWithCache`) | Speed, skip intervals, theme mode, sync cursors. Small, typed wrapper `AppPreferences`. |
| D10 | Firebase | **Optional** Google sign-in (Firebase Auth) + **Firestore sync** of subscriptions and playback progress. **Drop Crashlytics, Performance, Analytics.** | Owner decision. The app is offline-first and fully functional signed-out; sync is an add-on behind a `SyncRepository` interface with a no-op implementation. See section 9. |
| D11 | Firebase config | **Hand-written `lib/firebase_options.dart`** (values from the existing `google-services.json`/`GoogleService-Info.plist`), **no google-services Gradle plugin** | `flutterfire configure` cannot run here. Avoids an extra Gradle plugin on AGP 9. `google_sign_in` gets `serverClientId` explicitly. |
| D12 | Images | `cached_network_image` ^4.1.2 | Artwork everywhere; disk cache. |
| D13 | Carousel / marquee / shimmer etc. | Removed | Use `CarouselView` from material_ui; Designer specifies loading states (`lib/ui/components`). Fonts/dynamic color per DESIGN_SYSTEM: `google_fonts` ^9.0.0, `dynamic_color` ^2.1.0. |
| D14 | Background refresh (#9) | `workmanager` ^0.10.11 (added in that ticket) | Periodic (>=15 min, default 6 h) feed refresh, Wi-Fi/battery constraints. |
| D15 | Downloads (#8) | `background_downloader` ^9.8.1 (added in that ticket) | Survives app kill, progress, Wi-Fi-only, notifications. |
| D16 | Platform folders | Android: **exact file contents** committed (taken from the Flutter 3.50.4 templates). iOS: **regenerated in CI** by a one-off `workflow_dispatch` job (`flutter create` in a temp dir), downloaded with `gh run download` | Android is hand-writable and verified against templates; `project.pbxproj` is not. |

## 4. Code layout

Feature-first. Dependencies point **inward**: `presentation -> domain <- data`; features may depend on
`core/` and on other features' **domain** (interfaces/models) and providers, never on other features' widgets
or data classes. `podcast_core` depends on nothing Flutter.

```
packages/podcast_core/                 # PURE DART. `cd packages/podcast_core && dart test` runs with plain `dart test`.
  pubspec.yaml                         # sdk ^3.14.0; deps: http, xml, html, meta; dev: test, lints
  analysis_options.yaml
  lib/podcast_core.dart                # barrel: exports src/**
  lib/src/result.dart                  # sealed Result<T> = Ok<T> | Err<T>; sealed Failure
  lib/src/models/podcast.dart          # Podcast (feed-level metadata)
  lib/src/models/episode.dart          # Episode (+ EpisodeId helpers), Enclosure
  lib/src/models/podcast_search_result.dart  # iTunes search/lookup row
  lib/src/models/chart_entry.dart      # Apple top-charts row
  lib/src/models/chapter.dart          # placeholder for #16 (Chapter: start, title, url, imageUrl)
  lib/src/models/transcript_ref.dart   # url + type, for #17
  lib/src/feed/feed_parser.dart        # String xml -> ParsedFeed(podcast, episodes)
  lib/src/feed/rfc822_date.dart        # tolerant pubDate parser
  lib/src/feed/itunes_duration.dart    # "1:02:03" | "62:03" | "3723" | "3723.5" -> Duration?
  lib/src/feed/html_text.dart          # html -> plain text (package:html), entity decode
  lib/src/itunes/itunes_client.dart    # search, lookup, topCharts (Apple marketing RSS)
  lib/src/opml/opml.dart               # (#14) parse/write OPML
  test/fixtures/*.xml, *.json
  test/**_test.dart

lib/
  main.dart                            # 3 lines: calls bootstrap()
  bootstrap.dart                       # binding, prefs, DB open, AudioService.init, Firebase (optional), ProviderScope overrides, runApp
  firebase_options.dart                # hand-written DefaultFirebaseOptions (android, ios)
  app/
    app.dart                           # PodcastApp: MaterialApp.router(theme: AppTheme.light(), darkTheme: AppTheme.dark(), themeMode from settings)
    router.dart                        # routerProvider (GoRouter built once), route paths (Routes.*)
    app_shell.dart                     # AppShell(navigationShell): Scaffold + MiniPlayer slot + NavigationBar
  core/
    theme/                             # OWNED BY DESIGNER (docs/design/DESIGN_SYSTEM.md section 12)
      app_theme.dart                   # AppTheme.light()/dark()/fromScheme() -> ThemeData
      tokens.dart                      # Space, Radii, Sizes, Motion consts
      pod_colors.dart                  # ThemeExtension for app-specific semantic colors
      typography.dart                  # Figtree via google_fonts (bundled, no runtime fetching)
    database/
      app_database.dart                # open, onCreate, onUpgrade, PRAGMA foreign_keys=ON
      migrations.dart                  # List<Migration> v1..vN (SQL strings)
      table_change_bus.dart            # notify(Set<String> tables) / watch(tables, query)
      database_providers.dart          # databaseProvider (overridden in bootstrap/tests)
    network/http_providers.dart        # httpClientProvider (User-Agent header), itunesClientProvider
    preferences/app_preferences.dart   # typed wrapper around SharedPreferencesWithCache + provider
    logging/log.dart                   # package:logging setup; debugPrint sink
    widgets/async_value_view.dart      # AsyncValue -> loading/error/data using lib/ui/components states
    utils/                             # format_duration.dart, clock_provider.dart (now() for tests)
  ui/components/                       # DESIGN-SYSTEM COMPONENTS (DESIGN_SYSTEM.md section 8): ArtworkImage, PodcastCard,
                                       # FeaturedCarousel, SectionHeader, EpisodeRow, EmptyState, ErrorState, LoadingSkeleton...
                                       # Stateless, take plain data + callbacks, no providers.
  features/
    onboarding/    presentation/                 # Welcome (first launch only, skippable; optional sign-in)
    discover/      data/ domain/ presentation/   # #2: search, top charts by category
    podcast/       data/ domain/ presentation/   # #3: podcast detail, episode list, show notes, feed refresh
    library/       data/ domain/ presentation/   # #4: subscriptions (Library tab)
    player/        data/ domain/ presentation/   # #5/#6/#10/#11: audio handler, progress, mini + full player
    queue/         data/ domain/ presentation/   # #7: Up Next
    downloads/     data/ domain/ presentation/   # #8/#13
    inbox/         data/ domain/ presentation/   # #9: new episodes + background refresh
    settings/      data/ domain/ presentation/   # #12
    account/       data/ domain/ presentation/   # sign-in/out, sync status (Settings > Account)
    sync/          data/ domain/                 # SyncRepository + Firestore impl (section 9)
test/                                  # mirrors lib/ ; test/helpers/ for fakes and pumpApp()
```

Inside a feature:

- `domain/` - repository **interfaces** (`abstract interface class`), feature entities/value objects not in `podcast_core`.
- `data/` - implementations (`Sqflite*Repository`, `Http*`, `Firestore*`), DAO SQL, mappers (row <-> model).
- Visual primitives shared across features live in `lib/ui/components/` (pure widgets, no Riverpod); feature
  widgets compose them and pass data in.
- `presentation/` - screens (`*_screen.dart`), widgets, and controllers (`*_controller.dart` = Notifiers). The
  file `presentation/<feature>_providers.dart` (or `data/` for repo providers) declares that feature's providers.

Naming: files `snake_case.dart`; one public widget/screen per file; providers named `<thing>Provider`;
Notifiers `<Thing>Controller`. Imports are `package:pod_cast_app/...` (no relative imports across features).

## 5. Domain model and local database

### 5.1 Identity

- **Podcast key = `feedUrl`** (normalized: trimmed, `http(s)` kept as-is, no trailing whitespace). iTunes id is optional
  metadata (`itunesId`) because OPML/URL-added feeds have none.
- **Episode key = `EpisodeId.of(feedUrl, guid ?? enclosureUrl)`** = `'$feedUrl|$guidOrUrl'`. Stable across refreshes,
  unique across feeds. Firestore doc ids use `base64Url(utf8(id))` without padding (section 9).

### 5.2 Models (in `podcast_core`)

```dart
final class Podcast {            // feed-level
  final String feedUrl; final int? itunesId; final String title; final String author;
  final String description;      // plain text
  final String? artworkUrl; final String? websiteUrl; final List<String> categories; final bool explicit;
}
final class Episode {
  final String id; final String feedUrl; final String? guid; final String title;
  final String description;      // plain text summary
  final String? contentHtml;     // content:encoded / description html, for show notes (#3, #15)
  final String audioUrl; final String? mimeType; final int? lengthBytes; final Duration? duration;
  final DateTime? publishedAt; final String? artworkUrl; final int? season; final int? episodeNumber;
  final String? link; final String? chaptersUrl; final List<TranscriptRef> transcripts;
}
final class PodcastSearchResult { final int itunesId; final String title; final String author;
  final String? feedUrl; final String? artworkUrl; final String? genre; final int? trackCount; }
```

App-side state that is *not* feed data lives in separate tables/models so feed refreshes never clobber it:
`EpisodeState { episodeId, position, duration, played, lastPlayedAt, updatedAt }`, `QueueEntry`, `DownloadInfo`,
`Subscription` (the `subscribed` flag on `podcasts`).

### 5.3 Schema v1 (`core/database/migrations.dart`)

All timestamps are **epoch milliseconds UTC** (`INTEGER`). Booleans are `INTEGER 0/1`. Lists are JSON `TEXT`.
`PRAGMA foreign_keys = ON` in `onConfigure`. DB file: `podcasts.db` in `getDatabasesPath()`.

```sql
CREATE TABLE podcasts (
  feed_url TEXT PRIMARY KEY,
  itunes_id INTEGER,
  title TEXT NOT NULL,
  author TEXT NOT NULL DEFAULT '',
  description TEXT NOT NULL DEFAULT '',
  artwork_url TEXT,
  website_url TEXT,
  categories TEXT NOT NULL DEFAULT '[]',
  explicit INTEGER NOT NULL DEFAULT 0,
  subscribed INTEGER NOT NULL DEFAULT 0,
  subscribed_at INTEGER,
  subscription_updated_at INTEGER,      -- LWW clock for sync of `subscribed` (section 9)
  last_refreshed_at INTEGER,
  http_etag TEXT,
  http_last_modified TEXT,
  sort_order INTEGER                    -- manual library ordering (later)
);
CREATE TABLE episodes (
  id TEXT PRIMARY KEY,
  feed_url TEXT NOT NULL REFERENCES podcasts(feed_url) ON DELETE CASCADE,
  guid TEXT,
  title TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  content_html TEXT,
  audio_url TEXT NOT NULL,
  mime_type TEXT,
  length_bytes INTEGER,
  duration_ms INTEGER,
  published_at INTEGER,
  artwork_url TEXT,
  season INTEGER,
  episode_number INTEGER,
  link TEXT,
  chapters_url TEXT,
  transcripts TEXT NOT NULL DEFAULT '[]',
  first_seen_at INTEGER NOT NULL,       -- for Inbox (#9): new = first_seen_at > subscribed_at
  inbox_state INTEGER NOT NULL DEFAULT 0 -- 0 none, 1 new, 2 dismissed (#9)
);
CREATE INDEX episodes_feed_pub ON episodes(feed_url, published_at DESC);
CREATE INDEX episodes_pub ON episodes(published_at DESC);
CREATE TABLE episode_state (
  episode_id TEXT PRIMARY KEY,          -- no FK: progress may arrive via sync before the feed is fetched
  feed_url TEXT NOT NULL,
  position_ms INTEGER NOT NULL DEFAULT 0,
  duration_ms INTEGER,
  played INTEGER NOT NULL DEFAULT 0,
  last_played_at INTEGER,
  updated_at INTEGER NOT NULL           -- LWW clock for sync
);
CREATE TABLE queue_entries (
  episode_id TEXT PRIMARY KEY REFERENCES episodes(id) ON DELETE CASCADE,
  sort_key REAL NOT NULL,               -- fractional ordering: insert between = (a+b)/2
  added_at INTEGER NOT NULL
);
CREATE TABLE downloads (
  episode_id TEXT PRIMARY KEY REFERENCES episodes(id) ON DELETE CASCADE,
  task_id TEXT,
  status INTEGER NOT NULL,              -- enum index: queued, running, paused, complete, failed, canceled
  file_path TEXT,
  bytes_total INTEGER,
  bytes_done INTEGER NOT NULL DEFAULT 0,
  error TEXT,
  updated_at INTEGER NOT NULL
);
```

All PM tables exist from v1 so the M1/M2 tickets don't each need a migration. Further changes go in
`migrations.dart` as `Migration(toVersion: n, statements: [...])`; `onUpgrade` runs every migration with
`oldVersion < toVersion <= newVersion` in a transaction. **Never edit a shipped migration.** Each migration
gets a test that upgrades a DB created at the previous version.

### 5.4 Reactive queries

`TableChangeBus` (in `core/database`) is a broadcast `StreamController<Set<String>>`. Every DAO write calls
`bus.notify({'episodes', 'queue_entries'})`. `bus.watch<T>(tables, () => query())` returns a stream that emits the
query result immediately and re-runs it whenever an intersecting table changes (debounced to a microtask). Repositories
expose `Stream<...> watchX()` built on this; UI uses `StreamProvider`s. Writes that touch many rows use a
`db.transaction` and notify once at the end.

### 5.5 Feed refresh rules (`PodcastRepository.refresh(feedUrl)`)

1. Conditional GET with `If-None-Match`/`If-Modified-Since` from `http_etag`/`http_last_modified`; 304 = no-op.
2. Parse in a background isolate for large feeds: `Isolate.run(() => FeedParser().parse(body))`.
3. Upsert podcast row (keep `subscribed*`, `sort_order`), upsert episodes with `INSERT ... ON CONFLICT(id) DO UPDATE`
   that **does not** overwrite `first_seen_at`/`inbox_state`. Never delete old episodes that have state, queue or download rows.
4. Stale-while-revalidate: detail screen renders DB rows immediately, refreshes if `last_refreshed_at` older than 30 min.

## 6. State management conventions (Riverpod 3, no codegen)

```dart
// Infrastructure: plain Provider, overridden in bootstrap/tests.
final databaseProvider = Provider<Database>((ref) => throw UnimplementedError('override in bootstrap'));
final podcastRepositoryProvider = Provider<PodcastRepository>(
  (ref) => SqflitePodcastRepository(ref.watch(databaseProvider), ref.watch(feedFetcherProvider), ref.watch(tableChangeBusProvider)),
);

// Reads: FutureProvider / StreamProvider (+ .family for parameters).
final subscriptionsProvider = StreamProvider<List<Podcast>>((ref) => ref.watch(libraryRepositoryProvider).watchSubscriptions());
final episodesProvider = StreamProvider.family<List<EpisodeWithState>, String>(
  (ref, feedUrl) => ref.watch(podcastRepositoryProvider).watchEpisodes(feedUrl),
);

// Commands + local UI state: Notifier / AsyncNotifier.
final searchControllerProvider = AsyncNotifierProvider<SearchController, List<PodcastSearchResult>>(SearchController.new);
class SearchController extends AsyncNotifier<List<PodcastSearchResult>> {
  @override
  Future<List<PodcastSearchResult>> build() async => const [];
  Future<void> search(String term) async { state = const AsyncLoading(); state = await AsyncValue.guard(() async {
    final r = await ref.read(itunesClientProvider).search(term);
    return switch (r) { Ok(:final value) => value, Err(:final failure) => throw failure };
  }); }
}
```

Rules:

- **Repositories return `Future<Result<T>>`** for network-backed operations and plain `Stream<T>`/`Future<T>` for local DB
  reads (DB errors are bugs; let them throw). `Failure` is sealed: `NetworkFailure`, `HttpStatusFailure(code)`,
  `ParseFailure`, `NotFoundFailure`, `UnexpectedFailure`.
- Widgets render `AsyncValue` via `core/widgets/async_value_view.dart` (`AsyncValueView(value, data: ..., loading?, error?)`)
  so loading/error visuals are centralized for the Designer.
- `ref.watch` in `build`, `ref.read` in callbacks. `ref.listen` for snackbars/navigation side effects.
- Providers are global `final`s; families are keyed by primitive values (`feedUrl`, `episodeId`), never by model objects.
- Auto-dispose is the Riverpod 3 default for `.family`/explicit `isAutoDispose: true`; keep app-lifetime providers (player,
  DB, prefs, router) non-auto-dispose.
- Time comes from `clockProvider` (`DateTime Function()`), so tests control `now`.
- Riverpod 3 retries failing providers automatically; disable globally in `ProviderScope(retry: (_, _) => null)` and
  offer explicit "Retry" buttons (`ref.invalidate`) - predictable for offline UX.

## 7. Navigation (go_router 18)

`routerProvider` builds **one** `GoRouter` (never inside `build`). Root navigator key + one key per branch.

```
/welcome                                 WelcomeScreen         (first launch only; redirect when !prefs.onboardingDone)
StatefulShellRoute.indexedStack (builder: AppShell)            # NavigationBar/NavigationRail + MiniPlayer
  branch 0  /home                        HomeScreen            (#2 featured carousel + top charts by category)
  branch 1  /search?q=                   SearchScreen          (#2 SearchAnchor.bar + results)
  branch 2  /inbox                       InboxScreen           (#9; foundation: placeholder; Badge.count later)
  branch 3  /library                     LibraryScreen         (#4 shows / #8 downloads / history tabs)
Root-level (parentNavigatorKey: root, cover the shell):
  /settings                              SettingsScreen        (#12; opened from the avatar IconButton in every top app bar)
  /settings/account                      AccountScreen         (sign in/out, sync status)
  /podcast?feedUrl=...&itunesId=...      PodcastScreen         (#3) - query params, feedUrl URI-encoded
  /episode?id=...                        EpisodeScreen         (#3 show notes)
  /player                                NowPlayingScreen      (full-screen, CustomTransitionPage slide-up)
  /queue                                 QueueScreen           (#7)
  /downloads                             DownloadsScreen       (#8)
```

- Podcast/episode routes are **root-level** so they can be pushed from any tab, and receive ids (not objects) via
  query params; screens load from providers. `extra` may carry a `PodcastSearchResult` only as a render-hint for an
  instant header (must work without it).
- Destinations follow DESIGN_SYSTEM.md section 7 (Home, Search, Inbox, Library; Settings via avatar). The branch list
  lives in `app/router.dart` and `AppShell` reads destinations from a single `const shellDestinations` list (label, icon,
  selectedIcon, path). `AppShell` switches `NavigationBar` (<600dp) / `NavigationRail` (>=600dp) and hosts the MiniPlayer;
  the large-screen side player pane is a later enhancement in the same widget. Reselecting the active tab calls
  `navigationShell.goBranch(i, initialLocation: true)`.
- Android predictive back: rely on go_router/`PopScope`; no `WillPopScope`.

## 8. Audio and playback

### 8.1 Components (`features/player/`)

```
domain/playback_engine.dart        abstract interface class PlaybackEngine      <- UI/controllers depend on THIS
domain/now_playing.dart            NowPlaying { Episode episode; Podcast? podcast; }  PlayerSnapshot { playing, processing, position, buffered, duration, speed }
data/podcast_audio_handler.dart    class PodcastAudioHandler extends BaseAudioHandler with SeekHandler implements PlaybackEngine
data/progress_store.dart           abstract interface class ProgressStore { load(id); save(EpisodeState) }  (impl over episode_state table)
presentation/player_controller.dart     PlayerController (Notifier) - play(episodeId), toggle, seekBy, speed, sleep timer (#11)
presentation/mini_player.dart           MiniPlayer (shown by AppShell when nowPlaying != null)
presentation/now_playing_screen.dart    full player
```

```dart
abstract interface class PlaybackEngine {
  Stream<PlayerSnapshot> get snapshots;            // combined, throttled ~200ms
  Stream<Duration> get position;                   // for the scrubber
  ValueListenable/Stream<NowPlaying?> get nowPlaying;
  Future<void> playEpisode(Episode e, {Podcast? podcast, Duration? startAt, bool autoplay = true});
  Future<void> play(); Future<void> pause(); Future<void> stop();
  Future<void> seek(Duration to); Future<void> seekBy(Duration delta);
  Future<void> setSpeed(double speed);             // #10
  Future<void> setSkipSilence(bool enabled);       // #10 (Android only; no-op on iOS)
  Future<void> setVolumeBoost(bool enabled);       // #10 (AndroidLoudnessEnhancer; added in #10)
}
```

`PodcastAudioHandler` owns one `just_audio` `AudioPlayer` and translates `player.playbackEventStream` into
audio_service `PlaybackState` (controls: rewind, play/pause, fastForward; `systemActions: {seek, seekForward,
seekBackward}`; `androidCompactActionIndices: [0, 1, 2]`) and sets `mediaItem` from the `Episode`
(`MediaItem(id: episode.id, title, album: podcast title, artist: author, artUri, duration, extras: {'feedUrl': ...})`).
`fastForward`/`rewind` use skip intervals from preferences (default +30 s / -10 s; #12 makes them configurable).
The source is `AudioSource.uri(Uri.parse(audioUrl))` or `AudioSource.file(path)` when a completed download exists
(#8: `PlaybackEngine.playEpisode` asks a `LocalFileResolver` injected into the handler; foundation passes a resolver
that returns null).

### 8.2 Initialization (in `bootstrap.dart`, before `runApp`)

```dart
final session = await AudioSession.instance;
await session.configure(const AudioSessionConfiguration.speech());   // ducking, interruptions, becoming-noisy pause
final handler = await AudioService.init(
  builder: () => PodcastAudioHandler(progressStore: progressStore, prefs: prefs, localFiles: resolver),
  config: const AudioServiceConfig(
    androidNotificationChannelId: 'com.mazivanhanga.tanaka.pod_cast_app.playback',
    androidNotificationChannelName: 'Playback',
    androidNotificationIcon: 'drawable/ic_stat_podcast',   // Designer supplies; until then 'mipmap/ic_launcher'
    androidNotificationOngoing: true,
    androidStopForegroundOnPause: true,                   // required by androidNotificationOngoing
    fastForwardInterval: Duration(seconds: 30),
    rewindInterval: Duration(seconds: 10),
  ),
);
// ProviderScope(overrides: [playbackEngineProvider.overrideWithValue(handler), ...])
```

`AudioService.init` must be called exactly once; it's in bootstrap, never in a provider body. Tests override
`playbackEngineProvider` with `FakePlaybackEngine`.

### 8.3 Progress persistence (#6) - "never lose the listener's place"

- Handler saves `EpisodeState` (position, duration, `updated_at = now`) **every 5 s while playing**, and immediately on
  pause, seek, stop, `onTaskRemoved`, and app lifecycle `paused` (an `AppLifecycleListener` in `PodcastApp`).
- On `processingState == completed` or position >= duration - 30 s (whichever first): mark `played = 1`, position 0.
- `playEpisode` without `startAt` resumes from the stored position if not played and > 5 s.
- `onTaskRemoved`: pause + save (keeps the notification for resumption per `androidStopForegroundOnPause`).
- On cold start, `PlayerController.build` restores the last `NowPlaying` (episode with greatest `last_played_at`) into the
  handler **paused** (`autoplay: false`) so the mini-player shows and the lock screen can resume.

### 8.4 Queue / auto-advance (#7), sleep timer (#11), speed (#10)

- Queue lives in `queue_entries` (source of truth). On `completed`, the handler calls an injected
  `Future<Episode?> Function() nextInQueue` (foundation: returns null) and plays it. audio_service's `queue` stream is
  kept in sync for the notification but the DB drives order. Rationale: works while the UI is detached (the Dart isolate
  stays alive with the foreground service).
- Sleep timer: `SleepTimerController` (Notifier, app-lifetime) holds a `Timer`/"end of episode" mode and calls
  `engine.pause()` with a short volume fade; lives in `features/player`.
- Speed: per-app default in preferences, optional per-podcast override (#10 adds `podcast_settings` via migration v2).

### 8.5 Android service config

See MIGRATION_PLAN step 2 for the exact `AndroidManifest.xml`. `MainActivity` extends
`com.ryanheise.audioservice.AudioServiceActivity`. Permissions: `INTERNET`, `WAKE_LOCK`, `FOREGROUND_SERVICE`,
`FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `POST_NOTIFICATIONS` (requested at runtime only when the downloads feature needs it;
media-session notifications are exempt). `android:usesCleartextTraffic="true"` stays: many podcast enclosures are
still plain `http://`.

## 9. Firebase: optional sign-in and sync

**Principle:** the local DB is always the source of truth. Signed-out is a first-class, fully functional mode.
Signing in only adds backup/sync of **subscriptions** and **playback progress/played state** across devices.
No Crashlytics, Performance, or Analytics (removed with their Gradle plugins).

### 9.1 Packages and setup (modern FlutterFire)

`firebase_core` ^5.3.0, `firebase_auth` ^7.2.0, `cloud_firestore` ^7.3.0, `google_sign_in` ^7.2.0.

- `lib/firebase_options.dart` is **hand-written** in the exact shape `flutterfire configure` generates
  (`class DefaultFirebaseOptions { static FirebaseOptions get currentPlatform ...; static const android = FirebaseOptions(apiKey:, appId:, messagingSenderId:, projectId:, storageBucket:); static const ios = FirebaseOptions(..., iosBundleId:, iosClientId:) }`)
  with values copied from the currently committed `android/app/google-services.json` (project `podcast-94ce0`, sender
  `127046827865`, app id `1:127046827865:android:...`) and `ios/Runner/GoogleService-Info.plist`. These are client
  identifiers, not secrets (access is enforced by security rules). After copying, both native config files are deleted and
  the `com.google.gms.google-services` / Crashlytics Gradle plugins are **not** used. If someone later runs
  `flutterfire configure` on a desktop, its output replaces this file 1:1.
- `lib/core/config/firebase_config.dart`: `const kGoogleServerClientId = '<web client id: oauth_client with client_type 3 in google-services.json>'`
  and `kGoogleIosClientId` (`CLIENT_ID` from the plist).
- `bootstrap.dart`: `try { await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform); firebaseAvailable = true; } catch (e, s) { log; firebaseAvailable = false; }`.
  When unavailable, `syncRepositoryProvider` resolves to `NoopSyncRepository` and the Account tile shows "Sync unavailable".
- Firestore: `FirebaseFirestore.instance.settings = const Settings(persistenceEnabled: false);` (our DB is the cache).

### 9.2 Auth flow (`features/account`)

```dart
abstract interface class AuthRepository {
  Stream<AppUser?> authStateChanges();        // AppUser { uid, email, displayName, photoUrl }
  Future<Result<AppUser>> signInWithGoogle();
  Future<void> signOut();
}
// FirebaseAuthRepository:
await GoogleSignIn.instance.initialize(serverClientId: kGoogleServerClientId, clientId: Platform.isIOS ? kGoogleIosClientId : null); // once
final account = await GoogleSignIn.instance.authenticate();            // throws GoogleSignInException (canceled -> Err(CanceledFailure))
final idToken = account.authentication.idToken;
await FirebaseAuth.instance.signInWithCredential(GoogleAuthProvider.credential(idToken: idToken));
// signOut: FirebaseAuth.instance.signOut() + GoogleSignIn.instance.signOut(). Local data is KEPT on sign-out.
```

UI (DESIGN_SYSTEM 11.1, 11.11): optional sign-in on the skippable first-launch Welcome screen and in
Settings > Account. Signed out: explanation + "Sign in with Google". Signed in: avatar, email, "Last synced ...",
"Sync now", "Sign out". No login gate anywhere. The avatar in top app bars reads `authStateProvider`.

### 9.3 Firestore data model

```
users/{uid}/subscriptions/{docId}   docId = base64Url(utf8(feedUrl)) without '='
    { feedUrl: string, title: string, artworkUrl: string|null, itunesId: int|null,
      subscribed: bool, updatedAt: int (epoch ms, client clock) }
users/{uid}/progress/{docId}        docId = base64Url(utf8(episodeId)) without '='
    { episodeId: string, feedUrl: string, positionMs: int, durationMs: int|null,
      played: bool, updatedAt: int }
```

Unsubscribe = `subscribed: false` (a tombstone), never a delete, so LWW works across devices.

### 9.4 Sync algorithm: last-write-wins by `updatedAt`

```dart
abstract interface class SyncRepository {
  Stream<SyncStatus> get status;              // idle | syncing | error(Failure) | disabled ; lastSyncedAt
  Future<void> syncNow();                     // push then pull
  void scheduleSync();                        // debounced (10 s) after local changes
}
```

`FirestoreSyncRepository` (in `features/sync/data`), active only while a user is signed in:

1. **Push:** select local `podcasts` rows with `subscription_updated_at > lastPushedAt[uid]` and `episode_state` rows with
   `updated_at > lastPushedAt[uid]`; write in `WriteBatch`es of <= 400 docs with `SetOptions(merge: true)`. Then set
   `lastPushedAt` to the max pushed `updatedAt`.
2. **Pull:** `collection.where('updatedAt', isGreaterThan: lastPulledAt[uid])` for both collections; for each remote doc
   apply **only if `remote.updatedAt > local.updated_at`** (or local row missing). Pulled subscriptions for unknown feeds
   insert a minimal `podcasts` row (feedUrl/title/artwork) and trigger `PodcastRepository.refresh`. Applying remote data
   must **not** bump local `updated_at` past the remote value (write the remote value as-is) so it is not echoed back.
3. Cursors (`lastPushedAt`, `lastPulledAt`) are stored per uid in `AppPreferences`.
4. **Triggers:** sign-in (full pull: cursors start at 0), app resume, `scheduleSync()` after subscribe/unsubscribe and
   after pause/complete progress saves (not the 5 s ticks), and at the end of a feed refresh run (#9).
5. Progress precision: a remote position within 5 s of local is ignored (avoids churn).
6. Sync runs only on the main isolate (not in the WorkManager isolate).

Clock skew is accepted (LWW with client clocks; worst case a slightly older position wins). Documented trade-off.

**Legacy data (optional, one-time):** the 2020 app stored favorites at `FavPodCasts/{email}/PodCasts/*` (iTunes JSON with
`feedUrl`). On the first sign-in on a device, `LegacyFavoritesImporter` reads that collection once, subscribes locally,
and sets a pref flag `legacyImportDone[uid]`. Failure is silent (logged).

### 9.5 Security rules (deploy via Firebase console > Firestore > Rules)

```
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    match /users/{uid}/{document=**} {
      allow read, write: if request.auth != null && request.auth.uid == uid;
    }
    // Legacy 2020 favorites: read-only, owner by email, for the one-time import.
    match /FavPodCasts/{email}/PodCasts/{doc} {
      allow read: if request.auth != null && request.auth.token.email == email
                  && request.auth.token.email_verified == true;
      allow write: if false;
    }
    match /{document=**} { allow read, write: if false; }
  }
}
```

### 9.6 Owner checklist (Firebase console, one-time)

1. Firebase console > project `podcast-94ce0` > Authentication > Sign-in method: enable **Google**.
2. Project settings > Your apps > Android app `com.mazivanhanga.tanaka.pod_cast_app` > **Add fingerprint**: register the
   **SHA-1 and SHA-256 of the release keystore** (the one stored base64 in the `KEYSTORE_BASE64` secret):
   `keytool -list -v -keystore release.jks -alias "$KEY_ALIAS"` (the CI signing setup is described in `docs/ci/CI.md`).
   The committed `google-services.json` only knows an old debug SHA-1 (`e638c5f9...`), so Google sign-in **will fail**
   until the release fingerprints are added. If the app is ever distributed through Play with Play App Signing, also add
   the Play app-signing key SHA-1/SHA-256.
3. APKs built **without** the signing secrets (fork PRs) use a throwaway runner debug key: sign-in will fail there by
   design; everything else works.
4. Firestore: ensure the database exists (Native mode) and publish the rules above.
5. iOS (when needed): confirm the iOS OAuth client id, add the `REVERSED_CLIENT_ID` URL scheme to `Info.plist`.
6. If the project `podcast-94ce0` is no longer accessible, create a new project, register the same package name, and
   replace the values in `firebase_options.dart` / `firebase_config.dart`. The app keeps working signed-out regardless.

## 10. Network clients

- `httpClientProvider`: a single `http.Client` (`RetryClient` from `package:http/retry.dart` with 2 retries on
  5xx/socket errors) wrapped to add `User-Agent: PodcastApp/<version> (Android; +https://github.com/tanakaderoy/Flutter_PodCast)`.
  Timeouts: 15 s for API calls, 30 s for feeds. Disposed via `ref.onDispose`.
- `ItunesClient` (`podcast_core`, takes an `http.Client`):
  - `search(term, {limit = 50, country = 'US'})` -> `GET https://itunes.apple.com/search?media=podcast&entity=podcast&term=..&limit=..&country=..`
  - `lookup(List<int> ids)` -> `GET https://itunes.apple.com/lookup?id=1,2,3&entity=podcast` (gets `feedUrl`)
  - `topCharts({country = 'us', limit = 50, genreId})` -> `GET https://rss.marketingtools.apple.com/api/v2/{country}/podcasts/top/{limit}/podcasts.json`
    (returns ids/name/artwork/genres, **no feedUrl**; resolve via `lookup` when opened). Category filtering (#2) uses
    the `genres` in the chart rows or the legacy `https://itunes.apple.com/{country}/rss/toppodcasts/limit=50/genre={id}/json`.
    Verified live 2026-12-24.
- `FeedFetcher` (app side, `features/podcast/data`): conditional GET, returns `Result<FeedResponse(body|notModified, etag, lastModified)>`.

### RSS parser contract (`FeedParser.parse(String xml) -> Result<ParsedFeed>`)

Must handle (each case gets a fixture test): RSS 2.0 with `itunes:` namespace; CDATA in title/description;
`content:encoded`; `itunes:image@href` (channel and item) falling back to `<image><url>`; `itunes:duration` in
`HH:MM:SS`, `MM:SS`, seconds, fractional seconds, garbage -> null; `enclosure@url/@type/@length` (items without an
enclosure are skipped); missing `guid` (fallback to enclosure URL); RFC 822 `pubDate` with named zones (`GMT`, `EST`,
`PDT`...), numeric offsets, missing weekday, single-digit days, 2-digit years; `podcast:chapters@url`,
`podcast:transcript@url/@type` (namespace `https://podcastindex.org/namespace/1.0`); `itunes:explicit` yes/true/clean;
leading BOM/whitespace; HTML entities in titles. Namespace matching is by **namespace URI**, not prefix.
Atom feeds: out of scope (return `ParseFailure`).

## 11. Theming and Designer hooks

- `lib/core/theme/` (`app_theme.dart`, `tokens.dart`, `pod_colors.dart`, `typography.dart`) and `lib/ui/components/`
  implement `docs/design/DESIGN_SYSTEM.md` sections 5, 8 and 12. The foundation creates these files with the Designer's
  code, **changing every `import 'package:flutter/material.dart'` to `import 'package:material_ui/material_ui.dart'`**
  (the design doc's snippets predate the decoupling; `flutter/physics.dart`, `flutter/widgets.dart`,
  `flutter/services.dart` stay as-is). If a class in the doc is unknown to the pinned SDK, follow the doc's fallback note.
- Widgets read colors/typography from `Theme.of(context)`, `PodColors.of(context)` and the `tokens.dart` constants;
  never `Colors.*` literals or numeric font sizes (code-review checklist item).
- Fonts: `google_fonts` ^9.0.0 with bundled Figtree under `assets/google_fonts/` and
  `GoogleFonts.config.allowRuntimeFetching = false` in `bootstrap`. Dynamic color: `dynamic_color` ^2.1.0,
  `DynamicColorBuilder` in `PodcastApp`, gated by the "Use wallpaper colors" setting (off by default).
- Theme mode (system/light/dark), wallpaper-colors and high-contrast flags come from `appearanceProvider`
  (prefs-backed; UI in #12).
- Artwork-derived player color (DESIGN 3.3): `ColorScheme.fromImageProvider` computed in a `FutureProvider.family`
  keyed by artwork URL, used only by Now Playing.
- Launcher icon / notification small icon (`res/drawable/ic_stat_podcast.xml`) and splash: Designer assets, wired in their
  own commits.

## 12. Background work

- **Feed refresh (#9):** `workmanager` periodic task `refreshFeeds` (frequency from settings, default 6 h; constraints:
  network connected, battery not low). The callback (`@pragma('vm:entry-point')`) opens the DB via the same
  `AppDatabase.open()`, refreshes subscribed feeds with bounded concurrency (4), marks new episodes `inbox_state = 1`,
  enqueues auto-downloads (#13), and closes. No Riverpod container in the background isolate: it composes repositories
  directly via a `BackgroundServices.create()` factory shared with the providers. Main isolate learns about changes on
  resume (re-query / `TableChangeBus.notifyAll()`), since change notifications don't cross isolates.
- **Downloads (#8):** `background_downloader` `FileDownloader()`; tasks keyed by `episodeId` in `task.metaData`;
  progress/status persisted to `downloads` table via `FileDownloader().updates` listener in the main isolate and
  `trackTasks()` for restart recovery. Files under `getApplicationSupportDirectory()/episodes/`. Wi-Fi only by default
  (`requiresWiFi`).

## 13. Code quality and testing

### Analysis (`analysis_options.yaml`)

```yaml
include: package:flutter_lints/flutter.yaml
analyzer:
  language:
    strict-casts: true
    strict-inference: true
    strict-raw-types: true
  exclude: [build/**, packages/**]     # packages have their own options; analyzed by their own CI step
linter:
  rules:
    - always_declare_return_types
    - avoid_dynamic_calls
    - avoid_print
    - cancel_subscriptions
    - close_sinks
    - directives_ordering
    - prefer_final_locals
    - prefer_single_quotes
    - require_trailing_commas
    - sort_constructors_first
    - unawaited_futures
    - unnecessary_lambdas
    - use_super_parameters
```

`very_good_analysis` was rejected: its doc-comment and ordering rules would generate many CI round-trips without a
local analyzer. `flutter analyze` treats infos as failures in CI, so keep the set modest.
`podcast_core/analysis_options.yaml`: `include: package:lints/recommended.yaml` + the same strict modes; there,
`dart analyze` works locally - run it before pushing.

### Tests

| Layer | Where | Tooling | Runs locally? |
|---|---|---|---|
| Parsers, iTunes client, OPML, date/duration, models | `packages/podcast_core/test` | `package:test`, fixtures in `test/fixtures`, `MockClient` | **Yes** (`dart test`) |
| DB migrations, DAOs, repositories | `test/core/database`, `test/features/*/data` | `sqflite_common_ffi` (`databaseFactoryFfi`, `inMemoryDatabasePath`) | CI only |
| Controllers / providers | `test/features/*/presentation` | `ProviderContainer.test(overrides: [...])`, fakes | CI only |
| Widgets | `test/features/*/presentation`, `test/app` | `pumpApp(tester, overrides:)` helper with `FakePlaybackEngine`, in-memory repos, `FakeAuthRepository`, `NoopSyncRepository` | CI only |
| Sync logic | `test/features/sync` | `FakeRemoteStore` behind a `RemoteSyncStore` interface (Firestore impl is a thin adapter, not unit tested) | CI only |
| Goldens | optional, later | `matchesGoldenFile` on Linux CI only | - |

Rules: fakes over mocks (`mocktail` only for verifying interactions); no real network in tests (`http` is always
injected); every bug fix adds a regression test; every ticket's PR includes tests for its domain/data logic.
Widget tests must not call `AudioService.init` or `Firebase.initializeApp` (they are bootstrap-only and overridden).

CI addition (owned by CI engineer, requested in MIGRATION_PLAN step 1): after `flutter test`, run
`(cd packages/podcast_core && dart pub get && dart analyze --fatal-infos && dart test)`. The root `analysis_options.yaml`
excludes `packages/**`, so `flutter analyze` at the root does not need the package's own resolution.
Dependabot: add `directory: /packages/podcast_core` for `pub`.

## 14. Feature hooks for the roadmap

| Ticket | Where it plugs in (already scaffolded by the foundation) |
|---|---|
| #2 Discover | `features/discover`: `ItunesClient.search/topCharts/lookup`; Home + Search branches. |
| #3 Podcast detail + episode search | `features/podcast`: `PodcastRepository.refresh/watchEpisodes`; `/podcast`, `/episode` routes; client-side filter in a `Notifier`. Show notes HTML: add `flutter_widget_from_html_core` ^0.18.0 in that PR. |
| #4 Subscriptions | `features/library`: `LibraryRepository.subscribe/unsubscribe/watchSubscriptions` on `podcasts.subscribed`; calls `syncRepository.scheduleSync()`. |
| #5 Core player | `features/player` (foundation already plays a URL with notification controls); #5 delivers full UI. |
| #6 Resume/played | `ProgressStore` + `episode_state` (foundation saves progress); #6 adds UI (progress bars, mark played). |
| #7 Up Next | `features/queue`: `QueueRepository` on `queue_entries`; inject `nextInQueue` into handler. |
| #8 Downloads | `features/downloads`: add `background_downloader`; implement `LocalFileResolver`. |
| #9 Inbox + background refresh | `features/inbox`: `episodes.inbox_state/first_seen_at`; add `workmanager`; Inbox branch exists as placeholder. |
| #10 Speed / skip silence / boost | `PlaybackEngine.setSpeed/setSkipSilence/setVolumeBoost`; migration v2 `podcast_settings`. |
| #11 Sleep timer | `SleepTimerController` in `features/player`. |
| #12 Settings | `features/settings` + `AppPreferences`; `/settings` route exists (Account + About). |
| #13 Auto-download/cleanup | Runs in the #9 background task + `downloads` table. |
| #14 OPML | `podcast_core/src/opml` (pure Dart, local tests) + `file_picker` ^13.6.3 / `share_plus` ^13.3.1 in that PR. |
| #15 Timestamps/share | Show-notes link handler -> `engine.seek`; `share_plus`. |
| #16 Chapters / #17 Transcripts | `Episode.chaptersUrl/transcripts` already parsed and stored; fetch+parse JSON chapters / SRT/VTT in `podcast_core`. |

New dependencies are added **in the ticket that needs them**, with the version checked on pub.dev at that time.

## 15. Risks and mitigations

| Risk | Mitigation |
|---|---|
| No local Flutter: every analyzer/compile error is a CI round-trip | Pure-Dart `podcast_core` with local `dart test`/`dart analyze`; no codegen; small commits; `dart format` before every push; modest lint set. |
| AGP 9.3 / Gradle 9.5 vs. plugin Android code (audio_service, just_audio, sqflite, Firebase) | All chosen plugins were released in 2026; the Flutter template flags (`newDsl=false`, `builtInKotlin=false`) are the compatibility mode. If a plugin fails, pin AGP to the newest 8.x line Flutter supports and note it in `docs/ci/CI.md`. |
| `material_ui` migration is new; old snippets use `package:flutter/material.dart` | Mandatory import rule; deprecated import triggers `deprecated_member_use` infos which fail CI - quickly visible. |
| Firebase project from 2020 may be inaccessible / Google sign-in SHA mismatch | Sign-in optional and fail-soft; owner checklist 9.6; app fully usable signed-out. |
| Firebase adds APK size (~5-8 MB) and Gradle time | Accepted (owner decision); no Analytics/Crashlytics/Performance. |
| sqflite + hand-written SQL bugs | Migration tests + DAO tests via `sqflite_common_ffi` in CI; small, documented schema. |
| `sqlite3` build hooks on CI runner (for `sqflite_common_ffi`) | If hooks fail on ubuntu, set `hooks: user_defines: sqlite3: source: system` in `pubspec.yaml` (runner has libsqlite3). |
| Background isolates (WorkManager) + DB concurrency | sqflite serializes per isolate only; background task uses short transactions; main isolate re-queries on resume. |
| Android 14+ foreground-service restrictions when resuming from background | `androidStopForegroundOnPause: true` + notification resume; documented in audio_service README; test on device per PR checklist. |
| `google_fonts` trying to load fonts in widget tests | Fonts are bundled assets (available to `flutter test`); keep `allowRuntimeFetching = false` also in `test/flutter_test_config.dart`. If tests still flake, `AppTheme` accepts a `textTheme` override used by `pumpApp`. |
| Design doc snippets import `package:flutter/material.dart` | Engineer swaps to `material_ui` when transcribing (MIGRATION_PLAN step 6). |
| Legacy users lose Firestore favorites | One-time `LegacyFavoritesImporter` on first sign-in (9.4). |

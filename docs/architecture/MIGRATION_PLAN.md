# Migration Plan: legacy app -> modern foundation

Executor: Engineer. Read [`ARCHITECTURE.md`](ARCHITECTURE.md) first; it explains *why*. This file is the *what*, in order.
Versions verified on pub.dev 2026-12-24 for Flutter **3.50.4** / Dart 3.14.4 (CI pin).

## 0. Ground rules

- Work on branch `tanakaderoy/modernizeFlutter`, open one PR to `main` ("Foundation modernization"). Each step below is
  **one commit** that leaves CI green (format, analyze, test, release APK). Push after each step and watch CI:
  `gh run watch --exit-status` (or `gh pr checks --watch`). Do not start the next step on a red build.
- Local checks: `dart format lib test packages` before every commit; `flutter analyze` and `flutter test` locally or in CI. For `packages/podcast_core`:
  `cd packages/podcast_core && dart pub get && dart analyze --fatal-infos && dart test` - pure Dart, so put as much logic there as possible.
- Never `import 'package:flutter/material.dart'` - use `package:material_ui/material_ui.dart`.
- No code generation. No `build_runner` in `pubspec.yaml` (the CI setup action runs it automatically if it appears).
- Commit `pubspec.lock`? It is produced by `flutter pub get`. CI resolves without it.
  After the final step, commit the lockfile (step 14).
- When in doubt about an API, check the package's pub.dev page for the exact version pinned below; do not code from
  memory of older majors (go_router 18, riverpod 3, google_sign_in 7, firebase_auth 7 all had breaking changes).
- PR description ends with the CI APK link; install the CI APK on an Android device and smoke-test playback (PR template checklist).

## Summary of steps

| Step | Commit title | Main risk being isolated |
|---|---|---|
| 1 | `chore: reset to a green Flutter 3.50 baseline` | Gradle/AGP 9 + Kotlin DSL + signing |
| 2 | `chore(ci): test podcast_core package` (CI owner, or you with their OK) | CI step for the pure-Dart package |
| 3 | `feat(core): podcast_core models, Result and text/date utils` | pure Dart, local tests |
| 4 | `feat(core): RSS feed parser with fixtures` | pure Dart, local tests |
| 5 | `feat(core): iTunes search/lookup/charts client` | pure Dart, local tests |
| 6 | `feat(app): Riverpod + go_router shell, theme and design-system scaffolding` | material_ui, go_router 18, riverpod 3 |
| 7 | `feat(db): sqflite database, schema v1, change bus` | sqflite Android + ffi tests |
| 8 | `feat(discover): home (top podcasts) and search parity` | network providers |
| 9 | `feat(podcast): feed fetch/refresh and podcast detail parity` | repository + isolate parsing |
| 10 | `feat(player): just_audio + audio_service background playback` | Android service/manifest |
| 11 | `feat(library): subscriptions data layer + follow button + Library list` | replaces Firestore favorites |
| 12 | `feat(account): optional Google sign-in with Firebase Auth` | Firebase on AGP 9 |
| 13 | `feat(sync): Firestore sync of subscriptions and progress (LWW)` | sync correctness |
| 14 | `chore(ios): regenerate iOS runner; docs; lockfile` | iOS scaffolding |

---

## Step 1 - Reset to a green Flutter 3.50 baseline

Goal: the smallest app that passes `flutter analyze`, `flutter test` and `flutter build apk --release` on 3.50.4 with the
new Gradle setup and CI signing. Nothing legacy survives in `lib/`.

**Delete:**
- `lib/` entirely (all 24 legacy files: `main.dart`, `xmltest.dart`, `Util/`, `models/`, `screens/`, `service/`, `widgets/`).
  The UI is rebuilt per `docs/design/`; nothing is ported verbatim. (Behavior to keep in parity: top podcasts, search,
  podcast detail with episode list, playback with 10/30 s skip and scrubber, mini player, library.)
- `test/widget_test.dart`
- `planetPod.json` (1.8 MB JSON dump of an RSS feed; replaced by small XML fixtures in step 4)
- `android/build.gradle`, `android/settings.gradle`, `android/app/build.gradle` (replaced by `.kts` below)
- `.github/workflows/label.yml` only if it still exists alongside `labeler.yml` (CI owner's call; skip if unsure)

**Keep for now:** `android/app/google-services.json` and `ios/` (inert without the Gradle plugin / not built by CI;
removed or regenerated in steps 12 and 14), `android/app/src/main/res/mipmap-*/ic_launcher.png`, `assets/`
(not declared in pubspec any more), root screenshots used by `README.md`.

### `pubspec.yaml` (step 1 version)

```yaml
name: pod_cast_app
description: Offline-first podcast player.
publish_to: 'none'
version: 2.0.0+1

environment:
  sdk: ^3.14.0
  flutter: '>=3.50.0'

dependencies:
  flutter:
    sdk: flutter
  material_ui: ^1.14.0

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^6.0.0

flutter:
  uses-material-design: true
```

### `analysis_options.yaml`

Exactly as in ARCHITECTURE section 13 (flutter_lints + strict-casts/inference/raw-types, `exclude: [build/**, packages/**]`,
the listed extra rules).

### `lib/main.dart`

```dart
import 'package:material_ui/material_ui.dart';

void main() => runApp(const PodcastApp());

class PodcastApp extends StatelessWidget {
  const PodcastApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Podcasts',
      home: Scaffold(body: Center(child: Text('Podcasts'))),
    );
  }
}
```

### `test/app_smoke_test.dart`

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/main.dart';

void main() {
  testWidgets('app boots', (tester) async {
    await tester.pumpWidget(const PodcastApp());
    expect(find.text('Podcasts'), findsOneWidget);
  });
}
```

### Android (exact contents, from the Flutter 3.50.4 `app` template + our changes)

`android/settings.gradle.kts`
```kotlin
pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.3.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
}

include(":app")
```

`android/build.gradle.kts`
```kotlin
allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
```

`android/app/build.gradle.kts` (signing block matches `docs/ci/CI.md`; versionCode/Name come from CI's
`--build-number`/`--build-name` via `flutter.versionCode/versionName` - never hard-code them)
```kotlin
plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.mazivanhanga.tanaka.pod_cast_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.mazivanhanga.tanaka.pod_cast_app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            val ksPath = System.getenv("ANDROID_KEYSTORE_PATH")
            if (!ksPath.isNullOrBlank() && file(ksPath).exists()) {
                storeFile = file(ksPath)
                storeType = "PKCS12"
                storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("ANDROID_KEY_ALIAS")
                keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            // Release keystore when CI provides it, otherwise debug keys so local/fork builds still work.
            val release = signingConfigs.getByName("release")
            signingConfig =
                if (release.storeFile != null) release else signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
```

`android/gradle.properties`
```properties
org.gradle.jvmargs=-Xmx4G -XX:MaxMetaspaceSize=2G -XX:ReservedCodeCacheSize=512m -XX:+HeapDumpOnOutOfMemoryError
android.useAndroidX=true
# This newDsl flag was added by the Flutter template
android.newDsl=false
# This builtInKotlin flag was added by the Flutter template
android.builtInKotlin=false
```
(`android.enableR8`/`enableJetifier` are removed: obsolete/unsupported on AGP 9.)

`android/gradle/wrapper/gradle-wrapper.properties`
```properties
distributionBase=GRADLE_USER_HOME
distributionPath=wrapper/dists
zipStoreBase=GRADLE_USER_HOME
zipStorePath=wrapper/dists
distributionUrl=https\://services.gradle.org/distributions/gradle-9.5.0-all.zip
```

`android/.gitignore`
```
gradle-wrapper.jar
/.gradle
/captures/
/gradlew
/gradlew.bat
/local.properties
GeneratedPluginRegistrant.java
.cxx/

# Remember to never publicly share your keystore.
key.properties
**/*.keystore
**/*.jks
```

`android/app/src/main/kotlin/com/mazivanhanga/tanaka/pod_cast_app/MainActivity.kt` (step 1; changes in step 10)
```kotlin
package com.mazivanhanga.tanaka.pod_cast_app

import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity()
```

`android/app/src/main/AndroidManifest.xml` (step 1; final version in step 10)
```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.INTERNET" />

    <application
        android:label="Podcasts"
        android:name="${applicationName}"
        android:icon="@mipmap/ic_launcher"
        android:usesCleartextTraffic="true">
        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:launchMode="singleTop"
            android:taskAffinity=""
            android:theme="@style/LaunchTheme"
            android:configChanges="orientation|keyboardHidden|keyboard|screenSize|smallestScreenSize|locale|layoutDirection|fontScale|screenLayout|density|uiMode"
            android:hardwareAccelerated="true"
            android:windowSoftInputMode="adjustResize">
            <meta-data
                android:name="io.flutter.embedding.android.NormalTheme"
                android:resource="@style/NormalTheme" />
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
        <meta-data
            android:name="flutterEmbedding"
            android:value="2" />
    </application>
    <queries>
        <intent>
            <action android:name="android.intent.action.PROCESS_TEXT" />
            <data android:mimeType="text/plain" />
        </intent>
        <!-- url_launcher (show-notes links) -->
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="https" />
        </intent>
    </queries>
</manifest>
```
(Removed vs legacy: `package=` attribute (namespace is in Gradle), `io.flutter.app.FlutterApplication`,
`tools:replace`, forced portrait.)

`android/app/src/debug/AndroidManifest.xml` and `android/app/src/profile/AndroidManifest.xml`
```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.INTERNET" />
</manifest>
```

`android/app/src/main/res/values/styles.xml`
```xml
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <style name="LaunchTheme" parent="@android:style/Theme.Light.NoTitleBar">
        <item name="android:windowBackground">@drawable/launch_background</item>
    </style>
    <style name="NormalTheme" parent="@android:style/Theme.Light.NoTitleBar">
        <item name="android:windowBackground">?android:colorBackground</item>
    </style>
</resources>
```

`android/app/src/main/res/values-night/styles.xml`: same with `Theme.Black.NoTitleBar` parents.

`android/app/src/main/res/drawable-v21/launch_background.xml`
```xml
<?xml version="1.0" encoding="utf-8"?>
<layer-list xmlns:android="http://schemas.android.com/apk/res/android">
    <item android:drawable="?android:colorBackground" />
</layer-list>
```
(Keep the existing `drawable/launch_background.xml`; the Designer may replace both with a splash.)

**Done when:** CI green and the APK installs and shows "Podcasts". If the Gradle step fails with a plugin/AGP
incompatibility, do not hack around it: report it, and fall back per ARCHITECTURE section 15.

## Step 2 - CI step for `packages/podcast_core`

Owned by the CI engineer (`.github/`). Ask them to add, in `ci.yml` after "Test":

```yaml
      - name: podcast_core (pure Dart) analyze + test
        if: hashFiles('packages/podcast_core/pubspec.yaml') != ''
        working-directory: packages/podcast_core
        run: |
          dart pub get
          dart analyze --fatal-infos
          dart test
```

and to `dependabot.yml` a `pub` entry with `directory: /packages/podcast_core`. The `if:` makes it safe to merge before
step 3. If the CI engineer is unavailable, make this exact change yourself in a separate commit and mention it in the PR.

## Step 3 - `podcast_core`: package, Result, models, utils

Create `packages/podcast_core/` (layout in ARCHITECTURE section 4):

`packages/podcast_core/pubspec.yaml`
```yaml
name: podcast_core
description: Pure-Dart podcast domain models, RSS parser and iTunes client.
publish_to: 'none'
version: 0.1.0

environment:
  sdk: ^3.14.0

dependencies:
  html: ^0.15.8
  http: ^1.7.0
  meta: ^1.17.0
  xml: ^7.2.0

dev_dependencies:
  lints: ^6.1.0
  test: ^1.34.0
```

`packages/podcast_core/analysis_options.yaml`: `include: package:lints/recommended.yaml` + the same `analyzer.language`
strict modes and the extra linter rules from ARCHITECTURE section 13 (drop Flutter-only ones).

Add to the app's `pubspec.yaml`:
```yaml
  podcast_core:
    path: packages/podcast_core
```

Implement (each with tests in `packages/podcast_core/test/`):
- `src/result.dart`: `sealed class Result<T>`, `final class Ok<T>(this.value)`, `final class Err<T>(this.failure)`;
  `sealed class Failure implements Exception` with `NetworkFailure(Object cause)`, `HttpStatusFailure(int statusCode, Uri uri)`,
  `ParseFailure(String message)`, `NotFoundFailure`, `CanceledFailure`, `UnexpectedFailure(Object error, StackTrace st)`.
  Helpers: `T? get valueOrNull`, `Result<R> map<R>(R Function(T))`, `Future<Result<T>> guardAsync(Future<T> Function())`.
- `src/models/*.dart`: `Podcast`, `Episode` (+ `static String idOf(String feedUrl, String guidOrUrl) => '$feedUrl|$guidOrUrl'`),
  `PodcastSearchResult`, `ChartEntry`, `TranscriptRef`, `Chapter` - immutable, `const` ctor, `copyWith`, `==`, `hashCode`
  (`Object.hash`/`Object.hashAll`), `toString`. JSON: `fromItunesJson` on `PodcastSearchResult`; `ChartEntry.fromJson`.
  Use `checked` casts (`json['x'] as String?`) - strict-casts is on.
- `src/feed/itunes_duration.dart`: `Duration? parseItunesDuration(String? raw)`.
- `src/feed/rfc822_date.dart`: `DateTime? parseRfc822(String? raw)` - tolerant; supports zones `UT, UTC, GMT, Z, EST, EDT,
  CST, CDT, MST, MDT, PST, PDT`, `+hhmm`/`-hhmm`, optional weekday, 1-2 digit day, 2/4 digit year, optional seconds; falls back
  to `DateTime.tryParse` (ISO 8601). Returns UTC.
- `src/feed/html_text.dart`: `String htmlToPlainText(String? html)` using `package:html` (`parseFragment(...).text`),
  collapsing whitespace, keeping paragraph breaks as `\n\n`.
- `lib/podcast_core.dart` barrel exporting all of the above.

**Done when:** `dart test` passes locally and CI is green.

## Step 4 - RSS feed parser

`src/feed/feed_parser.dart`:
```dart
final class ParsedFeed { final Podcast podcast; final List<Episode> episodes; }
final class FeedParser {
  const FeedParser();
  Result<ParsedFeed> parse(String xml, {required String feedUrl});
}
```
Namespaces (match by URI via `getElement(local, namespace: uri)` / `findElements(local, namespace: uri)`):
`itunes = http://www.itunes.com/dtds/podcast-1.0.dtd`, `content = http://purl.org/rss/1.0/modules/content/`,
`podcast = https://podcastindex.org/namespace/1.0`. Element text via `innerText` (CDATA-safe). Full behavior list:
ARCHITECTURE section 10 "RSS parser contract". Wrap `XmlParserException`/`XmlTagException` into `ParseFailure`.

Fixtures in `packages/podcast_core/test/fixtures/` (hand-trimmed, < 20 KB each; fetch real feeds with `curl` and
cut them down to 3-5 items):
- `npr_planet_money.xml` (`https://feeds.npr.org/510289/podcast.xml`) - typical itunes feed
- `podcastindex_2_0.xml` - a feed with `podcast:chapters` and `podcast:transcript` (pick any live feed that contains these tags; confirm with `grep -c "podcast:chapters"`)
- `edge_cases.xml` - hand-written: CDATA, missing guid, missing enclosure (skipped), durations `1:02:03`/`62:03`/`3723`/`bogus`,
  odd pubDates, entities in titles, BOM + leading whitespace, `itunes:explicit` variants, channel without `itunes:image`
- `not_rss.html` - must return `Err(ParseFailure)`

**Done when:** parser tests (>= 15 cases) pass locally and in CI.

## Step 5 - iTunes client

`src/itunes/itunes_client.dart`:
```dart
final class ItunesClient {
  ItunesClient(this._client, {this.country = 'US', this.timeout = const Duration(seconds: 15)});
  Future<Result<List<PodcastSearchResult>>> search(String term, {int limit = 50});
  Future<Result<List<PodcastSearchResult>>> lookup(List<int> ids);
  Future<Result<List<ChartEntry>>> topCharts({int limit = 50, int? genreId});
}
```
Endpoints in ARCHITECTURE section 10. Results without `feedUrl` are dropped from `search`/`lookup`. Non-200 ->
`HttpStatusFailure`; `SocketException`/`TimeoutException`/`http.ClientException` -> `NetworkFailure`; JSON shape errors ->
`ParseFailure`. Tests use `MockClient` from `package:http/testing.dart` with fixtures `itunes_search.json`,
`itunes_lookup.json`, `apple_top_charts.json` (capture with `curl`, trim to 3 results). Also test URL construction
(encoding of `term`, `limit`, `country`).

## Step 6 - App shell: Riverpod, go_router, theme, design-system scaffolding

Add dependencies: `flutter_riverpod: ^3.5.0`, `go_router: ^18.2.1`, `shared_preferences: ^2.5.6`, `logging: ^1.3.0`,
`google_fonts: ^9.0.0`, `dynamic_color: ^2.1.0`. Add Figtree font files to `assets/google_fonts/` (download the
variable TTF from the google/fonts GitHub repo, `ofl/figtree/`, plus its `OFL.txt`) and declare `assets: [assets/google_fonts/]`.

Create:
- `lib/main.dart` -> `void main() => bootstrap();`
- `lib/bootstrap.dart`:
  ```dart
  Future<void> bootstrap() async {
    WidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;
    setUpLogging();
    final prefs = await SharedPreferencesWithCache.create(cacheOptions: const SharedPreferencesWithCacheOptions());
    // steps 7, 10, 12 add: database, AudioService.init, Firebase.initializeApp (each guarded)
    runApp(ProviderScope(
      retry: (_, _) => null,
      overrides: [appPreferencesProvider.overrideWithValue(AppPreferences(SharedPrefsKeyValueStore(prefs)))],
      child: const PodcastApp(),
    ));
  }
  ```
- `lib/app/app.dart`: `PodcastApp extends ConsumerWidget` -> `DynamicColorBuilder` -> `MaterialApp.router(routerConfig: ref.watch(routerProvider), theme: AppTheme.light(...), darkTheme: AppTheme.dark(...), themeMode: ...)`.
- `lib/app/router.dart`: `routerProvider` (`Provider<GoRouter>`, disposes router in `ref.onDispose`), `abstract final class Routes`
  with path constants and helpers (`Routes.podcast(feedUrl)` builds `/podcast?feedUrl=<encoded>`), route tree from
  ARCHITECTURE section 7. Redirect: `/welcome` when `!prefs.onboardingDone`.
- `lib/app/app_shell.dart`: `AppShell(navigationShell)`: `Scaffold(body: Column([Expanded(navigationShell), MiniPlayerSlot()]), bottomNavigationBar: NavigationBar(...))`;
  `NavigationRail` variant at >= 600 dp. `MiniPlayerSlot` renders `SizedBox.shrink()` until step 10.
- Placeholder screens: `features/discover/presentation/home_screen.dart`, `search_screen.dart`,
  `features/inbox/presentation/inbox_screen.dart`, `features/library/presentation/library_screen.dart`,
  `features/settings/presentation/settings_screen.dart`, `features/onboarding/presentation/welcome_screen.dart`
  (Continue button sets `onboardingDone`). Each top app bar has the avatar `IconButton` -> `context.push(Routes.settings)`
  (a shared `lib/ui/components/account_action.dart`).
- `lib/core/theme/{app_theme,tokens,pod_colors,typography}.dart` from DESIGN_SYSTEM.md section 12, with the
  `material_ui` import substitution.
- `lib/ui/components/`: `empty_state.dart`, `error_state.dart` (with Retry callback), `loading_skeleton.dart` (simple), per
  DESIGN_SYSTEM 8.12. More components arrive with the screens that need them.
- `lib/core/widgets/async_value_view.dart`.
- `lib/core/preferences/app_preferences.dart`: typed getters/setters (`onboardingDone`, `themeMode`, `useWallpaperColors`,
  `skipForwardSeconds`=30, `skipBackSeconds`=10, `playbackSpeed`=1.0, sync cursors keyed by uid) +
  `appPreferencesProvider` (throws unless overridden).
- `lib/core/utils/clock.dart`: `final clockProvider = Provider<DateTime Function()>((_) => DateTime.now);`
- `lib/core/logging/log.dart`: `package:logging` root level INFO in release, ALL in debug; prints via `debugPrint`.
- `lib/core/preferences/key_value_store.dart`: `abstract interface class KeyValueStore` (getString/setString/getInt/
  setInt/getDouble/setDouble/getBool/setBool/remove) with `SharedPrefsKeyValueStore(SharedPreferencesWithCache)` and
  `InMemoryKeyValueStore` (a `Map`, also used by tests). `AppPreferences` takes a `KeyValueStore`, so tests never touch the
  shared_preferences platform channel.
- `test/helpers/pump_app.dart`: `Future<void> pumpApp(WidgetTester t, {List<Override> overrides = const [], String? initialLocation})`
  that builds `ProviderScope` (with `AppPreferences(InMemoryKeyValueStore(onboardingDone: true))` by default) + `PodcastApp`.
  `test/helpers/fakes.dart` collects fakes as they are introduced.

Tests: shell shows 4 destinations; tapping switches branch and preserves branch state; avatar opens Settings;
first launch redirects to Welcome and Continue lands on Home.

## Step 7 - Database

Add `sqflite: ^2.4.8`, `path: ^1.9.1`, `path_provider: ^2.1.7`; dev: `sqflite_common_ffi: ^2.4.8`.

Create `lib/core/database/`: `app_database.dart` (`static Future<Database> open({DatabaseFactory? factory, String? path})`,
version 1, `onConfigure` enables foreign keys, `onCreate`/`onUpgrade` run `migrations.dart`), `migrations.dart`
(schema v1 SQL from ARCHITECTURE 5.3 verbatim), `table_change_bus.dart` (5.4), `database_providers.dart`
(`databaseProvider`, `tableChangeBusProvider`). Open in `bootstrap` and override `databaseProvider`.

Tests (`test/core/database/`): `sqfliteFfiInit(); databaseFactory = databaseFactoryFfi;` open at `inMemoryDatabasePath`;
assert all tables/indexes exist; FK cascade from podcasts to episodes; `TableChangeBus.watch` re-emits on notify and not
on unrelated tables. If `sqlite3` build hooks fail on the runner, add to `pubspec.yaml`:
```yaml
hooks:
  user_defines:
    sqlite3:
      source: system
```

## Step 8 - Home (top podcasts) and Search parity

- `core/network/http_providers.dart`: `httpClientProvider` (`RetryClient` + User-Agent wrapper), `itunesClientProvider`.
- `features/discover/presentation/`: `topChartsProvider` (`FutureProvider<List<ChartEntry>>`), `HomeScreen` (featured
  carousel = first 8 via `CarouselView`, then a grid/list of the rest) and `SearchScreen` with
  `SearchController` (AsyncNotifier, 350 ms debounce, cancels stale results by comparing the term).
- Tapping a chart entry: `lookup([id])` -> `context.push(Routes.podcast(feedUrl), extra: result)`; tapping a search result
  pushes directly (it has `feedUrl`). Until step 9, the `/podcast` route shows a placeholder with the title.
- Add `cached_network_image: ^4.1.2` and `lib/ui/components/artwork_image.dart` (DESIGN 8.1).

Tests: providers with a fake `ItunesClient` (implement an `ItunesApi` interface in podcast_core that `ItunesClient`
implements, so the app can fake it), widget tests for loading/error/data states and navigation.

## Step 9 - Podcast detail parity

- Add `intl: ^0.20.3` (episode dates via `DateFormat.yMMMd()`) and `url_launcher: ^6.3.3` (episode/website links).
- `features/podcast/data/feed_fetcher.dart` (conditional GET, 30 s timeout), `features/podcast/domain/podcast_repository.dart`
  (`Future<Result<void>> refresh(String feedUrl)`, `Stream<Podcast?> watchPodcast(feedUrl)`,
  `Stream<List<EpisodeWithState>> watchEpisodes(feedUrl)`, `Future<Episode?> episode(String id)`),
  `features/podcast/data/sqflite_podcast_repository.dart` (refresh rules ARCHITECTURE 5.5; parse via `Isolate.run`).
  `EpisodeWithState` = episode + optional `EpisodeState` (LEFT JOIN).
- `PodcastScreen` (header from DB or `extra` hint, description, episode list with `EpisodeRow`), refresh on open if
  stale; pull-to-refresh. `EpisodeScreen` (`/episode?id=`) with plain-text show notes (rich HTML is #3).
- Tests: repository against ffi DB + fake fetcher returning fixture XML (copy one fixture into `test/fixtures/`); 304 path;
  refresh preserves `first_seen_at`, `subscribed`, and episodes that have state; widget test for the screen.

## Step 10 - Background playback (just_audio + audio_service)

Add `just_audio: ^0.10.6`, `audio_service: ^0.18.19`, `audio_session: ^0.2.4`.

**`MainActivity.kt`** (final):
```kotlin
package com.mazivanhanga.tanaka.pod_cast_app

import com.ryanheise.audioservice.AudioServiceActivity

class MainActivity : AudioServiceActivity()
```

**`android/app/src/main/AndroidManifest.xml`** (final):
```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:tools="http://schemas.android.com/tools">
    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.WAKE_LOCK" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK" />
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />

    <application
        android:label="Podcasts"
        android:name="${applicationName}"
        android:icon="@mipmap/ic_launcher"
        android:usesCleartextTraffic="true">
        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:launchMode="singleTop"
            android:taskAffinity=""
            android:theme="@style/LaunchTheme"
            android:configChanges="orientation|keyboardHidden|keyboard|screenSize|smallestScreenSize|locale|layoutDirection|fontScale|screenLayout|density|uiMode"
            android:hardwareAccelerated="true"
            android:windowSoftInputMode="adjustResize">
            <meta-data
                android:name="io.flutter.embedding.android.NormalTheme"
                android:resource="@style/NormalTheme" />
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>

        <service
            android:name="com.ryanheise.audioservice.AudioService"
            android:foregroundServiceType="mediaPlayback"
            android:exported="true"
            tools:ignore="Instantiatable">
            <intent-filter>
                <action android:name="android.media.browse.MediaBrowserService" />
            </intent-filter>
        </service>

        <receiver
            android:name="com.ryanheise.audioservice.MediaButtonReceiver"
            android:exported="true"
            tools:ignore="Instantiatable">
            <intent-filter>
                <action android:name="android.intent.action.MEDIA_BUTTON" />
            </intent-filter>
        </receiver>

        <meta-data
            android:name="flutterEmbedding"
            android:value="2" />
    </application>
    <queries>
        <intent>
            <action android:name="android.intent.action.PROCESS_TEXT" />
            <data android:mimeType="text/plain" />
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="https" />
        </intent>
    </queries>
</manifest>
```

Also add `android/app/src/main/res/raw/keep.xml` (keeps notification icons from resource shrinking):
```xml
<?xml version="1.0" encoding="utf-8"?>
<resources xmlns:tools="http://schemas.android.com/tools" tools:keep="@drawable/*,@mipmap/ic_launcher" />
```

Dart (ARCHITECTURE section 8):
- `features/player/domain/playback_engine.dart`, `now_playing.dart`, `progress_store.dart`.
- `features/player/data/podcast_audio_handler.dart` (`BaseAudioHandler with SeekHandler implements PlaybackEngine`),
  `sqflite_progress_store.dart` (upsert into `episode_state`, notify bus).
- `features/player/presentation/player_providers.dart`: `playbackEngineProvider` (throws unless overridden),
  `playerSnapshotProvider` (StreamProvider), `nowPlayingProvider`, `positionProvider`; `PlayerController` (Notifier) with
  `playEpisode(String episodeId)`, `toggle()`, `seekBy`, `seekTo`.
- `bootstrap.dart`: `AudioSession` config + `AudioService.init(...)` exactly as ARCHITECTURE 8.2 (notification icon:
  `mipmap/ic_launcher` until the Designer ships `drawable/ic_stat_podcast`); override `playbackEngineProvider`.
- `MiniPlayer` (DESIGN 8.8) in `AppShell`'s slot; `NowPlayingScreen` at `/player` (artwork, title, scrubber, -10/+30,
  play/pause). Episode rows get a play button -> `PlayerController.playEpisode`.
- Progress persistence + resume + restore-last-on-launch (ARCHITECTURE 8.3).
- `AppLifecycleListener` in `PodcastApp` -> `PlayerController.saveProgressNow()` on `paused`/`detached` (independent of pausing playback).

Tests: `PodcastAudioHandler` is not unit-tested against real audio; instead test (a) `PlayerController` with
`FakePlaybackEngine` (in `test/helpers/fakes.dart`, uses `StreamController`s), (b) `SqfliteProgressStore`, (c) a pure
`ProgressPolicy` class (extract it: when to save, when to mark played, where to resume) with table-driven tests,
(d) MiniPlayer appears when `nowPlaying` is non-null and toggles play/pause.
**Device check (required for this step):** play an episode, lock screen, controls on lock screen and notification,
headset/Bluetooth pause, kill the app from recents, reopen -> mini-player restored at the saved position.

## Step 11 - Subscriptions data layer (replaces Firestore favorites)

- `features/library/domain/library_repository.dart`: `watchSubscriptions()`, `isSubscribed(feedUrl)` stream,
  `subscribe(Podcast or PodcastSearchResult)`, `unsubscribe(feedUrl)`. Writes set `subscribed`, `subscribed_at`,
  `subscription_updated_at = clock()`. `subscribe` inserts a minimal podcast row if missing and triggers a refresh.
- Follow/Following button on `PodcastScreen` (DESIGN 11.4), Library tab lists subscriptions (`PodcastCard` grid) with an
  empty state linking to Home. Ticket #4 polishes this (sorting, unsubscribe confirmation, etc.).
- Every write calls `ref.read(syncRepositoryProvider).scheduleSync()`; in this step `syncRepositoryProvider` returns
  `NoopSyncRepository` (create `features/sync/domain/sync_repository.dart` + `noop_sync_repository.dart` now).
- Tests: repository (ffi DB), Library widget states.

## Step 12 - Optional Google sign-in (Firebase Auth)

Add `firebase_core: ^5.3.0`, `firebase_auth: ^7.2.0`, `google_sign_in: ^7.2.0` (Firestore comes in step 13).

1. Create `lib/firebase_options.dart` by hand (ARCHITECTURE 9.1). Copy from `android/app/google-services.json`:
   `apiKey` = `client[0].api_key[0].current_key`, `appId` = `client[0].client_info.mobilesdk_app_id`,
   `messagingSenderId` = `project_info.project_number`, `projectId` = `project_info.project_id`,
   `storageBucket` = `project_info.storage_bucket`. iOS from `ios/Runner/GoogleService-Info.plist`: `API_KEY`,
   `GOOGLE_APP_ID`, `GCM_SENDER_ID`, `PROJECT_ID`, `STORAGE_BUCKET`, `CLIENT_ID` (-> `iosClientId`), `BUNDLE_ID` (-> `iosBundleId`).
   `currentPlatform` throws `UnsupportedError` for other platforms (caught in bootstrap -> sync disabled).
2. `lib/core/config/firebase_config.dart`: `kGoogleServerClientId` = the `client_id` of the `oauth_client` entry with
   `client_type: 3` in `google-services.json`; `kGoogleIosClientId` = plist `CLIENT_ID`; `kGoogleIosReversedClientId`
   (for step 14's URL scheme).
3. **Delete** `android/app/google-services.json`, `ios/Runner/GoogleService-Info.plist`, `assets/google_logo.png`
   (the Designer's sign-in button follows Google's branding via an icon asset of their choosing).
4. `bootstrap.dart`: guarded `Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform)` -> bool
   `firebaseAvailableProvider` override.
5. `features/account/`: `domain/auth_repository.dart` (`AppUser`, `AuthRepository`), `data/firebase_auth_repository.dart`
   (flow in ARCHITECTURE 9.2; `GoogleSignIn.instance.initialize(...)` once, lazily), `data/unavailable_auth_repository.dart`
   (when Firebase is unavailable: `authStateChanges` emits null, sign-in returns `Err(UnexpectedFailure)` with a friendly message),
   `presentation/account_screen.dart` (`/settings/account`), `authStateProvider` (StreamProvider<AppUser?>), avatar in
   `AccountAction` reflects it. Welcome screen gets the optional "Sign in with Google" button.
6. Tests with `FakeAuthRepository`: Account screen signed-in/signed-out states, sign-in error snackbar, canceled sign-in is silent.

**Owner action before device-testing sign-in:** ARCHITECTURE 9.6 (enable Google provider; add the **release keystore
SHA-1 and SHA-256** to the Android app in the Firebase console; publish Firestore rules). Until then sign-in fails with
`DEVELOPER_ERROR`/code 10 - expected; everything else must keep working. Note it in the PR.

## Step 13 - Firestore sync (LWW)

Add `cloud_firestore: ^7.3.0`.

- `features/sync/domain/`: `sync_repository.dart` (`SyncRepository`, `SyncStatus`), `remote_sync_store.dart`
  (`abstract interface class RemoteSyncStore { Future<List<RemoteSubscription>> subscriptionsSince(String uid, int ms); Future<List<RemoteProgress>> progressSince(String uid, int ms); Future<void> putSubscriptions(String uid, List<RemoteSubscription>); Future<void> putProgress(String uid, List<RemoteProgress>); }`).
- `features/sync/data/`: `sync_engine.dart` (pure logic: push/pull/LWW from ARCHITECTURE 9.4, depends on
  `RemoteSyncStore`, local DAOs, `AppPreferences`, clock), `firestore_remote_sync_store.dart` (thin adapter; doc ids
  `base64Url.encode(utf8.encode(id)).replaceAll('=', '')`; batches of 400), `firestore_sync_repository.dart`
  (listens to `authStateProvider`; runs `SyncEngine` on sign-in, app resume, debounced `scheduleSync()`),
  `legacy_favorites_importer.dart` (ARCHITECTURE 9.4, read `FavPodCasts/{email}/PodCasts`, field `feedUrl`).
- `syncRepositoryProvider`: Firestore impl when Firebase is available, else `NoopSyncRepository`.
- Firestore `Settings(persistenceEnabled: false)` set once in bootstrap after `initializeApp`.
- Account screen: "Last synced", "Sync now", status/error.
- Tests (`test/features/sync/sync_engine_test.dart`) with `InMemoryRemoteSyncStore` + ffi DB: push only changed rows;
  pull applies newer remote, ignores older; unsubscribe tombstone propagates; progress within 5 s ignored; pulled
  subscription for unknown feed inserts podcast row and requests refresh; applying remote data does not re-push it;
  cursors per uid.

## Step 14 - iOS runner, docs, lockfile

1. **iOS regeneration (CI-generated, not hand-written).** Ask the CI engineer for (or add) a temporary workflow
   `.github/workflows/scaffold.yml` triggered on `push` to that file's path and `workflow_dispatch`:
   ```yaml
   name: Scaffold platforms
   on:
     workflow_dispatch:
     push:
       paths: ['.github/workflows/scaffold.yml']
   jobs:
     scaffold:
       runs-on: ubuntu-latest
       steps:
         - uses: subosito/flutter-action@v2
           with: { channel: stable, flutter-version: "3.50.4" }
         - run: flutter create --platforms=android,ios --org com.mazivanhanga.tanaka --project-name pod_cast_app "$RUNNER_TEMP/scaffold"
         - uses: actions/upload-artifact@v7
           with: { name: scaffold, path: "${{ runner.temp }}/scaffold", include-hidden-files: true }
   ```
   Then locally: `gh run download <run-id> -n scaffold -D /tmp/scaffold`, replace `ios/` with `/tmp/scaffold/ios`,
   and diff `/tmp/scaffold/android` against our Android files (only our documented differences should remain:
   signing, manifest, MainActivity, gradle.properties Xmx). Copy `/tmp/scaffold/.metadata` over `.metadata`.
   Delete `scaffold.yml` in the same commit.
2. Edit `ios/Runner/Info.plist`: `CFBundleDisplayName` = `Podcasts`; `UIBackgroundModes` = [`audio`];
   `CFBundleURLTypes` with `CFBundleURLSchemes` = [`<kGoogleIosReversedClientId>`]; `NSAppTransportSecurity` ->
   `NSAllowsArbitraryLoads` = true (http enclosures). Bundle id in the generated project is already
   `com.mazivanhanga.tanaka.podCastApp`. iOS is not built in CI; that's accepted for now.
3. Lockfile: CI uploads nothing for it today, so run once with a temporary step `cat pubspec.lock` (or ask CI engineer to
   upload it as an artifact), save it as `pubspec.lock`, commit. Thereafter Dependabot maintains it.
4. Update `README.md` (what the app is, how CI/APK download works, link to docs/). Old screenshots can be moved to
   `docs/legacy/` or deleted (owner's call).

---

## Final `pubspec.yaml` (end of step 14)

```yaml
name: pod_cast_app
description: Offline-first podcast player.
publish_to: 'none'
version: 2.0.0+1          # versionName for releases; CI overrides the build number (versionCode)

environment:
  sdk: ^3.14.0
  flutter: '>=3.50.0'

dependencies:
  flutter:
    sdk: flutter
  material_ui: ^1.14.0

  podcast_core:
    path: packages/podcast_core

  # State, routing
  flutter_riverpod: ^3.5.0
  go_router: ^18.2.1

  # Audio
  just_audio: ^0.10.6
  audio_service: ^0.18.19
  audio_session: ^0.2.4

  # Data
  http: ^1.7.0
  sqflite: ^2.4.8
  path: ^1.9.1
  path_provider: ^2.1.7
  shared_preferences: ^2.5.6

  # UI
  cached_network_image: ^4.1.2
  google_fonts: ^9.0.0
  dynamic_color: ^2.1.0
  url_launcher: ^6.3.3
  intl: ^0.20.3

  # Optional account + sync
  firebase_core: ^5.3.0
  firebase_auth: ^7.2.0
  cloud_firestore: ^7.3.0
  google_sign_in: ^7.2.0

  logging: ^1.3.0

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^6.0.0
  mocktail: ^1.0.5
  sqflite_common_ffi: ^2.4.8

flutter:
  uses-material-design: true
  assets:
    - assets/google_fonts/
```

`url_launcher` and `intl` arrive with the first screen that needs them (episode links in step 9, dates in step 9).
Added later by roadmap tickets (verify versions again at that time): `background_downloader` ^9.8.1 (#8),
`workmanager` ^0.10.11 (#9), `flutter_widget_from_html_core` ^0.18.0 (#3 show notes), `file_picker` ^13.6.3 and
`share_plus` ^13.3.1 (#14, #15).

**Removed legacy packages:** `cupertino_icons`, `carousel_slider`, `webfeed`, `audioplayers`, `animated_text_kit`,
`firebase_crashlytics`, `firebase_performance`, `modal_progress_hud`, `xml` (moved into podcast_core), `shimmer`,
`dart_notification_center`. Gradle: `com.google.gms.google-services`, `firebase-crashlytics-gradle`,
`firebase-analytics`, Fabric repo, jcenter.

## Legacy file disposition

| Legacy | Fate |
|---|---|
| `lib/main.dart` (BufferPage/SplashPage/login gate, counter demo) | Deleted (step 1). Replaced by `bootstrap.dart`, `app/`. No login gate. |
| `lib/screens/BottomAppBar.dart` (PageView tabs, mini player, notification-center events) | Deleted. -> `app/app_shell.dart` (StatefulShellRoute) + `features/player/presentation/mini_player.dart`. |
| `lib/screens/HomeScreen.dart`, `CarouselWithTitle.dart`, `PodListScreen.dart`, `widgets/PodListWidget.dart`, `widgets/SearchBar.dart` | Deleted. -> `features/discover` (steps 8, #2). |
| `lib/screens/PodDetailScreen.dart` | Deleted. -> `features/podcast` (step 9, #3). |
| `lib/screens/PodCastPlayerScreen.dart`, `service/AudioServiceHelper.dart` | Deleted. -> `features/player` (step 10, #5). |
| `lib/screens/LibraryScreen.dart`, Firestore favorites in `service/FirebaseHelper.dart` | Deleted. -> `features/library` (step 11, #4) + `features/sync` (step 13). |
| `lib/screens/LoginPage.dart`, `AccountScreen.dart`, `models/User.dart`, auth in `FirebaseHelper.dart` | Deleted. -> `features/account` (step 12), optional. |
| `lib/service/ApiService.dart`, `models/ItunesSearchResultModel.dart` | Deleted. -> `podcast_core` `ItunesClient`, `PodcastSearchResult` (step 5). |
| `lib/models/PodDataModel.dart` (680-line JSON-of-RSS model), `planetPod.json`, `lib/xmltest.dart` | Deleted. -> `podcast_core` `FeedParser` (step 4). |
| `lib/Util/Constants.dart`, `Extensions.dart` (regex HTML strip), `LayoutType.dart`, `widgets/MarqueeWidget.dart` | Deleted. -> `Routes`, `htmlToPlainText`; marquee dropped (Designer: ellipsis). |
| `test/widget_test.dart` | Deleted -> `test/app_smoke_test.dart` and per-feature tests. |
| Groovy Gradle files, Gradle 5.6 wrapper | Replaced with Kotlin DSL / Gradle 9.5 (step 1). |
| `google-services.json`, `GoogleService-Info.plist` | Values moved into `firebase_options.dart`, files deleted (step 12). |
| `ios/` | Regenerated by CI scaffold job (step 14). |

## Hooks left for the Designer and PM

- **Designer:** `lib/core/theme/*` and `lib/ui/components/*` are the only places visual decisions live. Screens are
  thin compositions of components. Launcher icon, notification icon `drawable/ic_stat_podcast`, splash
  (`launch_background.xml`), Figtree assets, and Now Playing artwork colors are all isolated files. Destinations are one
  `shellDestinations` list.
- **PM tickets (#2-#17):** each maps to a prepared folder, interface and DB table (ARCHITECTURE section 14). The DB already
  has `queue_entries`, `downloads`, `episodes.inbox_state/first_seen_at`, `chapters_url`, `transcripts`;
  `PlaybackEngine` already declares `setSpeed`/`setSkipSilence`/`setVolumeBoost`; the handler already accepts
  `nextInQueue` and `LocalFileResolver` callbacks; `AppPreferences` holds settings; `/inbox`, `/settings`, `/queue`,
  `/downloads` routes exist (placeholders where the ticket has not landed). Sync covers subscriptions and progress; queue
  and downloads stay device-local (by design).

## Definition of done (foundation PR)

- [ ] CI green on the PR: format, analyze (0 issues), tests (app + podcast_core), release APK signed with the release keystore.
- [ ] No `package:flutter/material.dart` imports; no legacy packages; no codegen.
- [ ] On device: Home shows top podcasts; search works; podcast detail lists episodes offline after first load;
      playback continues with screen locked; notification + lock-screen controls work; position restored after kill;
      follow a podcast and see it in Library; app fully usable without signing in.
- [ ] With owner's Firebase setup done: sign-in works with the release-signed APK; subscriptions and progress sync
      between two devices; sign-out keeps local data.
- [ ] `docs/architecture/` updated if any decision changed during implementation (record why).

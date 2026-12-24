# Local development

CI on GitHub Actions is the gate for every PR, but everything below also works locally.

## Prerequisites

- Flutter **3.50.4** (stable), the version pinned as `FLUTTER_VERSION` in `.github/workflows/ci.yml` and `release.yml`
- Java 17 (CI uses Temurin 17)
- Android SDK (command-line tools or Android Studio) with a device or emulator for `flutter run`

## Setup

```sh
flutter pub get
```

## Running the app

```sh
flutter run
```

This is the production variant (`applicationId` from the Gradle config, launcher label "Podcasts").

The **preview** variant installs side by side with the real app as "Podcast Preview" (application ID suffix `.preview`). It is selected by the Gradle property `preview` (read in `android/app/build.gradle.kts`) plus the Dart-side flavor define:

```sh
flutter run --android-project-arg=preview=true --dart-define=FLAVOR=preview
```

CI builds PR APKs this way.

## Checks (same as CI)

```sh
git ls-files -z -- '*.dart' \
  | grep -zvE '\.(g|freezed|mocks|gr|config)\.dart$|^lib/generated/|\.pb(json|enum|server)?\.dart$' \
  | xargs -0 --no-run-if-empty dart format --output=none --set-exit-if-changed
flutter analyze
flutter test
(cd packages/podcast_core && dart pub get && dart analyze --fatal-infos && dart test)
```

On standard desktop hosts (Linux, macOS, Windows), `flutter test` runs the full app suite locally (including DB tests via `sqflite_common_ffi`, controller/provider tests, and widget tests), and `dart test` in `packages/podcast_core` runs the pure-Dart suite. On an Android host, `sqflite_common_ffi`/`sqlite3` 3.x build hooks do not run, so DB tests run in CI only. The format command and subshell syntax above assume a POSIX shell (on Windows, run them in Git Bash or WSL; in PowerShell, use `Push-Location packages/podcast_core` / `Pop-Location`).

Drop `--output=none --set-exit-if-changed` to apply formatting instead of just checking it.

## Building an APK

```sh
flutter build apk --release --android-project-arg=preview=true --dart-define=FLAVOR=preview
```

Without signing environment variables the build is signed with the debug key, so it works for local and fork builds. To sign with the release key, set `ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD` and the key alias/password variables read in `android/app/build.gradle.kts` (see the signing section of [CI.md](CI.md)). A debug-signed APK cannot update an app installed from a release-signed APK, or the other way around.

Install on a connected device:

```sh
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

## Using CI builds

```sh
gh pr checks --watch                     # wait for CI
gh run view --log-failed                 # logs of a failed run
gh run download <run-id>                 # download the APK artifact
gh run download -n podcast-pr12-abc1234.apk
adb install -r podcast-pr12-abc1234.apk
```

Use `adb logcat` for crash logs from installed builds.

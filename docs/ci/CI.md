# CI/CD

All APKs are built on GitHub Actions. Pull requests get an installable APK from CI without any local build.

| File | What it does |
|---|---|
| `.github/workflows/ci.yml` | Every PR (any base branch), every push to `main` or `dev`, manual runs: format check, analyze, test, **release-mode APK**, sticky PR comment with a download link |
| `.github/workflows/release.yml` | Every push to `main` and manual runs: signed universal APK published as a GitHub Release |
| `.github/actions/flutter-setup/action.yml` | Shared setup: Java 17 (Temurin) with Gradle cache, pinned Flutter with SDK and pub cache, `pub get`, optional `build_runner`, keystore decode, versionCode |
| `.github/workflows/labeler.yml` + `.github/labeler.yml` | Labels PRs by changed paths (actions/labeler v7). Replaces the old `label.yml`, which used labeler@v2 with no config |
| `.github/dependabot.yml` | Weekly grouped PRs for pub and GitHub Actions, monthly for Gradle. Each one gets an APK like any other PR |
| `.github/pull_request_template.md` | PR checklist, including "installed APK on device" |
| `scripts/setup_signing.sh` | One-time keystore creation and secret upload, run once from the repo root on a machine with Java and the GitHub CLI |

## Cost

The repo is **public**, so GitHub-hosted standard runners are **free with no minute limit**. Artifact and cache storage is free too, within the per-repo limits (caches: 10 GB, oldest evicted first). If the repo is ever made **private**, GitHub Free includes 2,000 Linux minutes and 500 MB of artifact storage per month. One CI run takes roughly 6 to 12 minutes, which is about 150 to 250 runs a month. In that case, cut `retention-days` and consider dropping the `push: main` trigger from `ci.yml`, since `release.yml` already builds `main`.

## Versions in use (checked 2026-12-24)

- Flutter **3.50.4** stable (Dart 3.14.4), pinned as `FLUTTER_VERSION` in **both** workflows. Bump both together. Dependabot does not bump it.
  - You can also pin it with `environment: flutter: 3.50.4` in `pubspec.yaml` and replace `flutter-version:` with `flutter-version-file: pubspec.yaml` in the setup action.
- actions/checkout v7.0.1, actions/setup-java v6.3.0, gradle/actions/setup-gradle v6.5.0, subosito/flutter-action v2.24.0, actions/upload-artifact v7.0.2, actions/labeler v7.0.0, each **pinned to a full commit SHA** with the version in a `# vX.Y.Z` comment (Dependabot updates the pins). Checkout uses `persist-credentials: false`. Releases and comments use the preinstalled `gh` CLI, so there are no third-party release or comment actions.
- osv-scanner v2.8.1 (binary downloaded and checked against its SHA-256) scans `pubspec.lock` on every CI run.
- Java 17 Temurin.

## ci.yml in detail

A `changes` job runs first and `.github/scripts/changed_areas.sh` picks what else runs:

| Changed files (whole PR, or the pushed commits) | Analyze & test | Build APK | Firestore rules |
|---|---|---|---|
| Docs, Markdown, root screenshots, repo metadata, workflows and CI scripts | skipped | skipped | skipped |
| Only tests or `analysis_options.yaml` | runs | skipped | skipped |
| Only `firestore.rules`, `firebase.json`, `firebase/` | skipped | skipped | runs |
| Manual runs | runs | runs | runs |
| Anything else | runs | runs | skipped |

Mixed changes run the union. A skipped job counts as passed for required checks. When no APK is built, the PR gets no new comment.

A change to a workflow or CI script is therefore not exercised by its own PR. That includes a `FLUTTER_VERSION` or action version bump. Before merging one that affects the jobs, run everything on the branch: `gh workflow run CI --ref <branch>`.

The main jobs run **in parallel** after checkout and setup: `checks` ("Analyze & test", steps 3 to 5) and `build` ("Build APK", steps 6 and 7). Wall time is the slower of the two instead of their sum. The comment job waits for both.

**Caching:** the Flutter SDK and pub cache (flutter-action), plus Gradle dependencies, wrapper and the **Gradle build cache** (`setup-gradle`, with `org.gradle.caching=true` in `android/gradle.properties`). Pushes to `main` seed the cache that every PR reads; PR runs also write PR-scoped entries, so later pushes to the same PR are faster.

1. **Concurrency**: the group is `ci-<PR number or ref>` with `cancel-in-progress`, so a new push cancels the old run.
2. **Permissions**: `contents: read` at the top level. Only the `comment` job gets `pull-requests: write`.
3. **Format check**: `dart format --output=none --set-exit-if-changed` runs on tracked `.dart` files. It skips generated files (`*.g.dart`, `*.freezed.dart`, `*.mocks.dart`, `*.gr.dart`, `*.config.dart`, `lib/generated/`, protobuf files). You can run the same check locally (see LOCAL_BUILD.md).
4. If `build_runner` appears in `pubspec.yaml`, `dart run build_runner build --delete-conflicting-outputs` runs before analyze. Generated code does not need to be committed.
5. `flutter analyze`, then `flutter test --coverage`, then `dart analyze --fatal-infos` + `dart test` in `packages/podcast_core`. `lcov.info` is uploaded as the `coverage-<run id>` artifact and kept for 7 days. The resolved `pubspec.lock` is uploaded as the `pubspec-lock` artifact, and osv-scanner checks it for known vulnerabilities.
6. `flutter build apk --release --build-number=$BUILD_NUMBER --target-platform android-arm64 --android-project-arg=preview=true --dart-define=FLAVOR=preview`. PR builds are **arm64 only** (every current Android device), which compiles one ABI instead of three; release builds stay universal. This is the **preview app** (see Signing): release mode, so performance on a device is realistic, but a separate application id.
7. **Upload**: the APK is renamed `podcast-pr<N>-<sha7>.apk` (pushes use the branch name instead of `pr<N>`). It is uploaded with `archive: false`, so the artifact **is the raw `.apk`, not a zip**. It is kept for 14 days.
8. **Sticky comment**: a single bot comment, found by the marker `<!-- ci-apk-comment -->`, is created once and then edited on every push. It is headed by the latest commit's message and short hash, and shows the download link, size, signing status and a link to the run. If the build fails, the comment says so and links the logs.

### Why this download link

| Option | Experience on Android | Verdict |
|---|---|---|
| Default artifact (zip) | Login required, then a zip to extract before installing | Clumsy |
| **`artifact-url` with `archive: false`** (chosen) | Tap, then the `.apk` downloads directly. Needs a browser that is signed in to GitHub, which the owner's is | **Primary link.** No extra secrets or apps |
| nightly.link | No login needed for public repos. May serve a zip. Third-party service using a shared rate limit | Added as a **fallback link** in the comment |
| Pre-release per PR | Public, permanent URL | Clutters releases and tags, and needs `contents: write` on PRs. Not used |

Tip: if the GitHub Android app opens the link, choose "Open in browser". Chrome downloads the APK, then you tap it in the notification. The first time, allow "Install unknown apps" for Chrome.

### Fork PRs

Fork PRs get no secrets and a read-only token. Their APK is signed with a debug key, and there is no comment (the APK is still in the run's artifacts). `labeler.yml` uses `pull_request_target`, which is safe because it never checks out PR code.

## release.yml in detail

- Cutting a release: open a PR from `dev` into `main`, bump `version` in `pubspec.yaml` on `dev` if needed, test the PR's preview APK, then merge it with a **merge commit**. A squash would leave `dev` and `main` diverged and drop the `Closes #` lines, which close issues once they reach `main`.
- Triggers: push to `main` and `workflow_dispatch`. Releases queue and are never cancelled (`concurrency: release`).
- `contents: write` is granted only to this job, so it can create the tag and release.
- Tag: `v<pubspec version name>-b<run number>`, for example `v2.0.0-b17`. A re-run adds `.<attempt>`. Tags never collide, and the human-readable version stays in `pubspec.yaml`.
- One **universal APK** (arm64-v8a, armeabi-v7a and x86_64 in one file). It is the simplest to sideload. The extra size, about 10 to 15 MB, does not matter outside the Play Store. A `.sha256` file is uploaded alongside it.
- Release notes are generated with `gh release create --generate-notes`, with a short install and signing note added at the top. The release is marked `--latest`, so this link always points to the newest APK:
  `https://github.com/tanakaderoy/Flutter_PodCast/releases/latest`

## versionCode (build number)

Both workflows set `BUILD_NUMBER` = **minutes since 2020-01-01 UTC**, which is about 3.7 million in 2026 (Android's maximum is 2.1 billion). PR builds and releases share this one scale, so **the most recently built APK always has the highest versionCode** and installs over any older one. You could still trigger a downgrade error by installing an *older* PR's APK after a newer one. In that case, rebuild the PR (re-run its job) or uninstall first.

`versionName` comes from `pubspec.yaml` (`version: X.Y.Z+N`). The `+N` is ignored in CI and overridden by `--build-number`.

## Signing

There are two apps and two keys:

| | Application id | Label | Built by | Signed with (secrets) |
|---|---|---|---|---|
| Real app | `com.mazivanhanga.tanaka.pod_cast_app` | TanakaCast | `release.yml` on `main` | Release keystore: `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD` |
| Preview app | `com.mazivanhanga.tanaka.pod_cast_app.preview` | TanakaCast Preview | `ci.yml` (PRs and pushes) | Preview keystore: `PREVIEW_KEYSTORE_BASE64`, `PREVIEW_KEYSTORE_PASSWORD`, `PREVIEW_KEY_ALIAS`, `PREVIEW_KEY_PASSWORD` |

PR code never sees the release key: `ci.yml` only references the `PREVIEW_*` secrets, and `release.yml` runs in the `release` environment, which is where the release secrets are meant to live (deployable from `main` only). The preview app installs **next to** the real app and updates over earlier preview builds; it never replaces the real app. The preview app has its own Firebase Android app registration (with the preview key's fingerprints); `lib/firebase_options.dart` picks it when the build has `--dart-define=FLAVOR=preview`.

The preview variant is switched on with the Gradle property `preview=true` (`--android-project-arg=preview=true`), which sets `applicationIdSuffix = ".preview"` and the launcher label. Without it, a plain `flutter build apk` builds the real app.

How the keys reach the build:

1. The setup action decodes the keystore input to `$RUNNER_TEMP/release.jks`, exports `ANDROID_KEYSTORE_PATH`, and reports `signed-with` (`pr-build-key` in CI, `release-keystore` in releases).
2. The build step exports `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD` from the matching secrets.
3. `android/app/build.gradle.kts` reads these env vars (snippet below).

Release builds also use `--obfuscate --split-debug-info`; the symbols are kept as a CI artifact (`debug-info-<run id>`, 90 days) and are not attached to the release.

If the secrets are missing (fork PRs, or a new clone of the repo), the build falls back to debug signing. The run shows a warning and the PR comment says so. CI runners create a **fresh debug keystore on every run**, so debug-signed CI APKs never install over each other. That is why the secrets are needed.

### Gradle snippet (Kotlin DSL, `android/app/build.gradle.kts`)

```kotlin
android {
    // ...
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
            // Use the release keystore when CI provides it, otherwise debug keys
            // (so `flutter build apk --release` still works without secrets).
            val release = signingConfigs.getByName("release")
            signingConfig = if (release.storeFile != null) release
                            else signingConfigs.getByName("debug")
        }
    }

    defaultConfig {
        // Keep these: CI passes --build-name / --build-number.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }
}
```

Groovy equivalent (`build.gradle`), if the engineer stays on Groovy:

```groovy
signingConfigs {
    release {
        def ksPath = System.getenv("ANDROID_KEYSTORE_PATH")
        if (ksPath && file(ksPath).exists()) {
            storeFile file(ksPath)
            storeType "PKCS12"
            storePassword System.getenv("ANDROID_KEYSTORE_PASSWORD")
            keyAlias System.getenv("ANDROID_KEY_ALIAS")
            keyPassword System.getenv("ANDROID_KEY_PASSWORD")
        }
    }
}
buildTypes {
    release {
        signingConfig signingConfigs.release.storeFile ? signingConfigs.release : signingConfigs.debug
    }
}
```

Other requirements for the engineer:

- Keep `versionCode = flutter.versionCode` and `versionName = flutter.versionName`, and do not hardcode them.
- The Gradle wrapper (`android/gradlew`, `android/gradle/wrapper/gradle-wrapper.jar`) is currently **git-ignored** by the old `.gitignore`. Flutter regenerates the wrapper if it is missing, so CI works either way, but committing it makes builds reproducible. Remove those ignore lines if you commit it.
- Commit `pubspec.lock`. `.gitignore` used to ignore `*.lock`, and this PR adds `!pubspec.lock`. The pub cache key is the lockfile hash.
- If R8/minify is enabled, keep the rules needed by audio and plugin libraries. A crash that only happens in release builds shows up on a device, not in CI.
- `android/app/google-services.json` is committed. That is fine for a public Firebase config, but delete it if Firebase is no longer used.

### Setting up or rotating the key (`scripts/setup_signing.sh`)

Run once from the repo root on a machine with Java and the GitHub CLI:

```sh
# requires keytool (Java 17) and the GitHub CLI (gh)
gh auth login               # if not logged in
bash scripts/setup_signing.sh
```

What it does:

- Creates an RSA-4096 **PKCS12** keystore with 10,000 days of validity at `~/.android-keys/podcast-release.jks`, which is outside the repo, with alias `podcast-release`.
- Prompts for the password (hidden and confirmed). With PKCS12 the store and key passwords are the same.
- Pipes base64 of the keystore and each secret to `gh secret set ... --repo tanakaderoy/Flutter_PodCast` **via stdin**, so nothing appears on the command line.
- **Refuses to overwrite** an existing keystore. If one exists, it checks the password and only re-uploads the secrets. This is safe to re-run.
- Overrides: `KEYSTORE_PATH=... KEY_ALIAS=... REPO=... bash scripts/setup_signing.sh`.

Manual equivalent:

```sh
mkdir -p ~/.android-keys && chmod 700 ~/.android-keys
keytool -genkeypair -v -storetype PKCS12 -keystore ~/.android-keys/podcast-release.jks \
  -alias podcast-release -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=Podcast App"
base64 -w0 ~/.android-keys/podcast-release.jks | gh secret set KEYSTORE_BASE64 --repo tanakaderoy/Flutter_PodCast
gh secret set KEYSTORE_PASSWORD --repo tanakaderoy/Flutter_PodCast   # prompts, hidden
gh secret set KEY_PASSWORD      --repo tanakaderoy/Flutter_PodCast   # same as above for PKCS12
printf podcast-release | gh secret set KEY_ALIAS --repo tanakaderoy/Flutter_PodCast
```

**Back up `~/.android-keys/podcast-release.jks` and its password to a password manager or other secure backup.** If you lose them, no future APK can update the installed app, so everyone would have to uninstall and lose app data. `*.jks`, `*.keystore`, `*.p12` and `key.properties` are git-ignored.

Security note: secrets are exposed to `pull_request` runs from branches in this repo, but not from forks. That is fine for a single-owner repo. Don't give write access to people you wouldn't trust with the signing key.

## Reviewing a PR build

1. Open the PR on an Android device. Wait for the **CI** check (about 10 minutes).
2. Tap **Download podcast-prN-xxxxxxx.apk** in the bot comment, then open the downloaded file and tap Install.
3. Test, and tick the PR template checklist.
4. Approve and merge. `release.yml` publishes `v<version>-b<N>` with the APK. `releases/latest` always has the current build.

## Suggested repo settings

- Branch protection or a ruleset on `main`: require the **"Analyze & test"** and **"Build APK"** checks to pass.
- Settings > Actions > General > Workflow permissions: "Read repository contents" (the default). Each workflow asks for the extra permissions it needs.

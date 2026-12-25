# TanakaCast

A free, ad-free podcast player for Android and iOS, built with Flutter.

[![CI](https://github.com/tanakaderoy/Flutter_PodCast/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/tanakaderoy/Flutter_PodCast/actions/workflows/ci.yml)

## Screenshots

<table>
  <tr>
    <td align="center" width="33%"><img src="docs/screenshots/home.jpg" width="240" alt="TanakaCast home screen with followed shows, a Featured carousel and the mini player"><br><sub>Home</sub></td>
    <td align="center" width="33%"><img src="docs/screenshots/inbox.jpg" width="240" alt="Inbox listing recent episodes from followed shows, the first one playing and downloaded"><br><sub>Inbox of new episodes</sub></td>
    <td align="center" width="33%"><img src="docs/screenshots/podcast.jpg" width="240" alt="Podcast page for Planet Money with a Following button, description and episode list"><br><sub>Podcast page and episodes</sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><img src="docs/screenshots/player.jpg" width="240" alt="Full player with episode artwork, seek bar, skip buttons and an Up next button"><br><sub>Now playing</sub></td>
    <td align="center" width="33%"><img src="docs/screenshots/up-next.jpg" width="240" alt="Up next queue showing the playing episode and two queued episodes with drag handles"><br><sub>Up next queue</sub></td>
    <td align="center" width="33%"><img src="docs/screenshots/library-dark.jpg" width="240" alt="Library grid of followed podcasts in dark theme with the mini player"><br><sub>Library in dark theme</sub></td>
  </tr>
</table>

## Features

- **Discover**: Apple Podcasts top charts and search through the iTunes Search API
- **Podcast detail**: show notes and episode lists parsed straight from RSS feeds (iTunes and Podcasting 2.0 tags), cached for offline browsing
- **Background playback**: media notification, lock screen and headset controls, -10 s / +30 s skips, resume where you left off
- **Library**: follow shows without an account
- **Optional Google sign-in**: groundwork for cloud backup of subscriptions and progress
- **Material 3 Expressive** design: light, dark and high-contrast themes, optional wallpaper colors, reduced-motion support

See [docs/product/ROADMAP.md](docs/product/ROADMAP.md) for what's next.

## Getting started

Requirements:

- Flutter **3.50** or newer (Dart 3.14), on the stable channel
- Android Studio or the Android SDK with JDK 17+ for Android builds
- Xcode for iOS builds (macOS only)

```sh
git clone https://github.com/tanakaderoy/Flutter_PodCast.git
cd Flutter_PodCast
flutter pub get
flutter run
```

Checks (the same ones CI runs):

```sh
dart format --output=none --set-exit-if-changed .
flutter analyze --fatal-infos
flutter test
(cd packages/podcast_core && dart pub get && dart test)
```

## Project layout

| Path | What lives there |
| --- | --- |
| `lib/app/` | App widget, router, navigation shell |
| `lib/core/` | Theme, database, networking, preferences, shared widgets |
| `lib/features/` | Discover, podcast detail, player, library, account, settings |
| `lib/ui/components/` | Reusable design-system components |
| `packages/podcast_core/` | Pure Dart: models, RSS parsing, iTunes client (no Flutter) |
| `docs/` | Architecture, design system, CI and roadmap |

Read [docs/architecture/ARCHITECTURE.md](docs/architecture/ARCHITECTURE.md) and
[docs/design/DESIGN_SYSTEM.md](docs/design/DESIGN_SYSTEM.md) before larger changes.

## Build variants

| Variant | Application id | App name | How to build |
| --- | --- | --- | --- |
| Production | `com.mazivanhanga.tanaka.pod_cast_app` | TanakaCast | `flutter build apk --release` |
| Preview | `…pod_cast_app.preview` | TanakaCast Preview | `flutter build apk --release --android-project-arg=preview=true --dart-define=FLAVOR=preview` |

The preview app installs next to the production app, so pull-request builds can be tried without replacing
the store version. Without signing environment variables, release builds fall back to the debug key so they
still run locally.

## CI and releases

- Every pull request runs formatting, analysis, tests, a dependency vulnerability scan and builds a signed
  preview APK; a sticky PR comment links to it.
- Work is collected on `dev`. Merging `dev` into `main` runs the release workflow: an obfuscated, signed
  production build attached to a GitHub Release.

Details: [docs/ci/CI.md](docs/ci/CI.md).

## Contributing

Issues and pull requests are welcome. Keep changes focused, run the checks above, and follow the
architecture and design docs. User-facing text goes in `lib/l10n/app_en.arb` and is read via
`context.l10n` (no bare string literals in widgets; see "Strings & localization" in
[docs/architecture/ARCHITECTURE.md](docs/architecture/ARCHITECTURE.md)).

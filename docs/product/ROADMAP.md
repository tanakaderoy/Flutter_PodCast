# Product Roadmap: Modernized Podcast App

Tracking issue: [#18 Roadmap: modernized podcast app](https://github.com/tanakaderoy/Flutter_PodCast/issues/18)

## Vision

A fast, private, **offline-first** podcast player that needs no account and no custom backend. You open it,
find a show, hit play, and it keeps your place, your queue and your downloads on your device.
It should feel as reliable as the platform defaults (Apple Podcasts, Google Podcasts' successors)
and offer the power-listener features of Pocket Casts/Overcast/AntennaPod (speed, sleep timer,
auto-download, OPML), plus open-standard Podcasting 2.0 features (chapters, transcripts).
Signing in with Google is **optional**: it backs up and syncs your library across devices via Firebase.

## Target user

- **Primary: the everyday commuter/listener.** Follows 5-30 shows, listens on the go with spotty
  connectivity, wants new episodes ready and their place remembered. Doesn't want to sign up for anything.
- **Secondary: the power listener.** Listens at 1.5x+, manages a queue, migrates from another app via
  OPML, cares about storage and battery.

## Where we are today (legacy app, `lib/`)

| Area | Current state | Problem |
|---|---|---|
| Discovery | Single iTunes Search call for "podcast" shown as carousel + list; overlay search bar | No real charts, no categories |
| Podcast detail | RSS parsed with `webfeed` on every open | No caching, no search, no offline |
| Library | "Favorites" stored in Firestore under the user's email | Requires Google login + network; vendor lock-in |
| Playback | `audioplayers` + `audio_service` 0.6, full-screen player route, 10 s skip | No mini player, fragile background, no resume, no queue, no speed |
| Account | Firebase Auth / Google Sign-In, **required** to use the library | Kept, but made optional (sync/backup only, #19) |
| Downloads, settings, sleep timer, OPML | None | - |

## Product principles

1. **Offline-first.** The local DB is the source of truth; every screen renders without network.
2. **No custom backend; account optional.** Only public, keyless endpoints (iTunes Search/Lookup, Apple charts,
   podcast RSS feeds) plus managed Firebase (Auth + Cloud Firestore) for optional Google sign-in sync. The app is
   fully usable signed out.
3. **Never lose the listener's place.** Position, played state, queue and downloads persist across kills/reboots.
4. **Respect the device.** Bounded background work, Wi-Fi-only downloads by default, clear storage controls.
5. **Open standards.** RSS, OPML, Podcasting 2.0 namespace; easy to leave.

## Milestones

All tickets are **blocked by the app foundation modernization PR** (Riverpod, go_router, just_audio +
audio_service, local DB; see `docs/architecture/`). UI follows `docs/design/`. Each ticket = one PR.

### M1 - Core listening (must-haves)

Goal: a user can find, subscribe to, stream, download and resume podcasts, with background playback
and a new-episodes feed. Shippable as a 1.0 on its own.

| Order | Issue | Title | Priority | Area |
|---|---|---|---|---|
| 1 | [#2](https://github.com/tanakaderoy/Flutter_PodCast/issues/2) | Discover: iTunes search and top charts by category | P0 | discovery |
| 2 | [#3](https://github.com/tanakaderoy/Flutter_PodCast/issues/3) | Podcast detail: episode list, show notes and in-podcast episode search | P0 | discovery, library |
| 3 | [#4](https://github.com/tanakaderoy/Flutter_PodCast/issues/4) | Subscriptions: follow podcasts locally (replaces Firebase favorites) | P0 | library |
| 4 | [#5](https://github.com/tanakaderoy/Flutter_PodCast/issues/5) | Core player: background playback, mini player and lock screen/notification controls | P0 | playback |
| 5 | [#6](https://github.com/tanakaderoy/Flutter_PodCast/issues/6) | Resume position and played state | P0 | playback, library |
| 6 | [#8](https://github.com/tanakaderoy/Flutter_PodCast/issues/8) | Episode downloads for offline listening | P0 | downloads |
| 7 | [#7](https://github.com/tanakaderoy/Flutter_PodCast/issues/7) | Up Next queue | P1 | playback |
| 8 | [#9](https://github.com/tanakaderoy/Flutter_PodCast/issues/9) | New episodes feed (Inbox) with background feed refresh | P0 | library |

### M2 - Power listener

Goal: the controls and automation that make people stay: foldable/large-screen layouts, speed, sleep timer, settings, auto-download,
optional Google sign-in with cloud sync, migration in/out, and richer show notes.

| Order | Issue | Title | Priority | Area |
|---|---|---|---|---|
| 9 | [#21](https://github.com/tanakaderoy/Flutter_PodCast/issues/21) | Foldable support: tabletop & book postures, hinge-aware layouts, seamless fold/unfold | P1 | playback, adaptive |
| 10 | [#10](https://github.com/tanakaderoy/Flutter_PodCast/issues/10) | Playback speed, skip silence and volume boost | P1 | playback |
| 11 | [#11](https://github.com/tanakaderoy/Flutter_PodCast/issues/11) | Sleep timer | P1 | playback |
| 12 | [#12](https://github.com/tanakaderoy/Flutter_PodCast/issues/12) | Settings screen: theme, playback and storage preferences | P1 | settings |
| 13 | [#19](https://github.com/tanakaderoy/Flutter_PodCast/issues/19) | Optional Google sign-in with cloud backup & sync of subscriptions and progress | P1 | library, settings |
| 14 | [#13](https://github.com/tanakaderoy/Flutter_PodCast/issues/13) | Auto-download new episodes and automatic storage cleanup | P1 | downloads, settings |
| 15 | [#14](https://github.com/tanakaderoy/Flutter_PodCast/issues/14) | OPML import and export | P1 | library |
| 16 | [#15](https://github.com/tanakaderoy/Flutter_PodCast/issues/15) | Clickable timestamps in show notes and share episode at timestamp | P2 | playback |

### M3 - Delight

Goal: Podcasting 2.0 features that differentiate the app.

| Order | Issue | Title | Priority | Area |
|---|---|---|---|---|
| 17 | [#16](https://github.com/tanakaderoy/Flutter_PodCast/issues/16) | Podcasting 2.0 chapters | P2 | playback |
| 18 | [#17](https://github.com/tanakaderoy/Flutter_PodCast/issues/17) | Podcasting 2.0 transcripts | P2 | playback |

### Dependency graph

```
foundation PR
 └─ #2 Discover
     └─ #3 Podcast detail ─────────────┬─ #4 Subscriptions ── #14 OPML
         └─ #5 Core player             │
             ├─ #6 Resume/played ── #7 Up Next ─┐
             ├─ #8 Downloads ───────────────────┼─ #9 New episodes feed (needs #4, #6, #7, #8)
             ├─ #10 Speed                       │     └─ #12 Settings (needs #7, #8, #9)
             ├─ #11 Sleep timer                 │           ├─ #13 Auto-download (needs #9, #12)
             │                                  │           └─ #19 Google sign-in sync (needs #4, #6, #12)
             └─ #16 Chapters ── #17 Transcripts │
 #15 Timestamps & share (needs #3, #6)
 #21 Foldable support (needs #2, #3, #5)
```

## Prioritization rationale

- **P0** = without it the app is not a credible podcast player (discover, subscribe, background play,
  resume, downloads, new episodes).
- **P1** = expected by most regular listeners; strong retention drivers (queue, speed, sleep timer,
  settings, auto-download, Google sign-in sync, OPML).
- **P2** = differentiators with smaller reach or dependence on feed adoption (timestamps/share,
  chapters, transcripts).
- Up Next is P1 but sits in M1 because the new-episodes feed and auto-advance build on it.
- Foldable support (#21) leads M2: it touches every core screen, so it lands before more UI is added. Layout
  guidance is in the "Foldables & postures" section of `docs/design/DESIGN_SYSTEM.md`.
- In-podcast episode search was folded into #3 (it is a small client-side filter).
- Owner decision: Google login stays, but as an **optional** sync/backup layer (#19) over the local DB rather
  than a gate. Conflict policy is last-write-wins by `updatedAt`; the release keystore SHA-1/SHA-256 must be
  registered in the Firebase console.

## Explicitly out of scope

- **Anything requiring a custom backend** (our own servers/Cloud Functions): server-side push notifications
  for new episodes, server-side feed crawling, recommendations, comments/social. (Cloud sync via managed
  Firebase Auth + Firestore is **in scope**, see #19.)
- Mandatory sign-in, non-Google sign-in providers (email/password, Apple) for now, and syncing downloads,
  queue order or settings (possible follow-ups to #19).
- Podcast hosting/creation, monetization, ads, paid/private feeds with auth (may revisit: basic-auth feeds).
- Video podcasts (play audio track only if enclosure is video).
- Android Auto / CarPlay, home screen widgets, dedicated tablet/desktop layouts beyond the foldable work in #21, Wear OS / watchOS, Chromecast/AirPlay UI beyond OS defaults:
  candidates for a future M4 once M1-M3 are stable.
- Podcasting 2.0 value-for-value (Lightning/boosts), live items, soundbites.
- Localization beyond English strings being extractable (i18n-ready, not translated).

## Success measures (no analytics backend)

Since we ship no analytics, success is judged by QA checklists and store reviews:
- Cold start to playable Discover < 2 s on a mid-range device with warm cache.
- Zero lost playback positions in QA kill/reboot scenarios.
- Playback survives 1 h locked-screen session on Android and iOS.
- OPML round-trip with exports from Apple Podcasts, Pocket Casts, Overcast and AntennaPod.

## Labels and milestones

- Labels: `feature`, `P0`/`P1`/`P2`, `area:playback`, `area:library`, `area:discovery`,
  `area:downloads`, `area:settings`, `area:adaptive`, `roadmap`.
- GitHub milestones: `M1 - Core listening`, `M2 - Power listener`, `M3 - Delight`.

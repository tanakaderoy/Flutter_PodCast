# Podcast App Design System

Status: v1, the chosen direction (no alternatives). Owner: Design. Implemented by: Engineering in `lib/core/theme/` and `lib/ui/`.
Target: current stable Flutter (3.4x/3.5x, Dart 3, null safety), Material 3. Material 3 Expressive ideas (springs, shape morphs, bolder type) are built with standard M3 widgets. If the decoupled Material package ships official Expressive components, prefer them where they match this spec.

## Contents

1. Audit of the current app
2. Design direction
3. Color
4. Typography
5. Tokens: spacing, radius, elevation, size
6. Iconography and imagery
7. Layout and adaptive navigation (incl. 7.1 Foldables and postures)
8. Components
9. Motion and micro-interactions
10. Accessibility
11. Screens
12. Theme implementation (Dart)
13. Dependencies and checklist

---

## 1. Audit of the current app

| Today (2020 code) | Problem | Replacement |
|---|---|---|
| `ThemeData.dark()` only, `Colors.lightBlueAccent` selected nav item, hard-coded `Colors.black45`, grey, pink and yellow spinners | No brand, no light theme, contrast not checked | Seeded M3 `ColorScheme`, light + dark + high contrast, roles only (no raw colors in widgets) |
| `BufferPage` shows an empty `Container` while top podcasts load, then forces `LoginPage` | Blank screen, sign-in wall | App opens on Home with skeletons. Sign-in is optional (Settings + a prompt in Library) |
| `BottomNavigationBar` (Home / Library / Account) + swipeable `PageView` | M2 widget; swiping tabs conflicts with carousels | `NavigationBar` (compact) / `NavigationRail` (medium+), 4 destinations, no swipe between tabs |
| Search is an `AppBar` floating over the carousel, results pushed as a fullscreen dialog | Hidden, no suggestions or history | M3 `SearchAnchor` on a Search destination, with history, suggestions, live results |
| `carousel_slider` auto-plays artwork with text over a gradient | Moving content, text on raw images | `CarouselView.weighted` for Featured, never auto-plays |
| Tapping a podcast shows a blocking `showDialog` spinner, then pushes the detail screen | Blocking modal, no feedback on failure | Navigate immediately, Hero artwork, skeleton episode list, inline error state |
| Episode details in a fixed-height (73%) bottom sheet with blurred art | Clipped on small screens, cannot deep link | Episode detail route; bottom sheets only for short actions |
| Mini-player: `Colors.black45` strip at 8% screen height with a marquee title, swipe down to stop | Marquee is hard to read, accidental stop | 64dp floating mini-player above the nav bar with a 2-line static title and a progress line; expands into Now Playing |
| Player: slider + ±10s + play | No speed, sleep, queue or chapters | Full Now Playing spec (section 11.6) |
| Library: pinned blurred header "My Library" + 2-column grid of favorites | Favorites only | Library: Shows / Downloads / History tabs + Up Next entry + sign-in prompt |
| Account: "Hi email" + blue `FlatButton` Sign out | Deprecated widget, dead end | Account section in Settings |

The `assets/google_logo.png` asset is kept for the "Continue with Google" button.

## 2. Design direction: "Warm Radio"

The app is a warm, confident listening companion. The artwork is the hero. The interface stays quiet until audio plays, then takes on the colors of the show.

Principles:
1. **Artwork first.** Cover art is the main visual material. The chrome uses tonal surfaces, not colored blocks, so covers never clash with it.
2. **The show sets the color.** The brand color (Tide) frames browsing. Now Playing and the mini-player take a color scheme from the current episode's artwork.
3. **One thumb.** Primary actions (play, queue, download) sit in the lower half of the screen and are at least 48dp.
4. **Calm motion with some bounce.** Springs for spatial movement, short fades for content. Content never moves on its own (no auto-playing carousels, no marquees). Ambient motion is limited to playback cues (breathing artwork, equalizer) and stops when paused.
5. **Honest states.** Each surface has designed loading, empty, error and offline states.

Voice: short, friendly, plain words. "Up next", not "Queue management". "Couldn't load episodes. Retry", not "Error 500".

## 3. Color

### 3.1 Brand seed
- **Seed: Tide `#1E6FE8`** (clear blue). Scheme: `ColorScheme.fromSeed(seedColor: Tide, dynamicSchemeVariant: DynamicSchemeVariant.tonalSpot)`.
- Light and dark are generated from the same seed. Dark is the default only when the system is dark (`ThemeMode.system`). The old app was dark-only.
- High contrast: also generate `contrastLevel: 1.0` schemes and pass them to `MaterialApp.highContrastTheme` / `highContrastDarkTheme`.

### 3.2 Dynamic color (Material You)
- Use `dynamic_color`'s `DynamicColorBuilder`. Setting: **Settings > Appearance > "Use wallpaper colors"**, **off by default** so the brand stays recognizable. The toggle is hidden where the platform returns `null` (iOS, Android < 12, web).
- When it is on, do not use the returned scheme directly (older plugin versions omit `surfaceContainer*` roles). Regenerate it with `ColorScheme.fromSeed(seedColor: dynamicScheme.primary, brightness: ...)` so all roles exist.
- Fallback is always the Tide scheme.

### 3.3 Artwork-derived player color
- Now Playing, the mini-player and the Episode detail header use a scheme built from the current artwork: `ColorScheme.fromImageProvider(provider: <100px artwork>, brightness: <current>, dynamicSchemeVariant: DynamicSchemeVariant.content)`.
- Compute it once per artwork URL and brightness, cache it in an LRU map (32 entries), and switch with `AnimatedTheme` (`Durations.medium4`, `Easing.standard`). Until the scheme is ready, use the brand scheme. Never block playback UI on it.
- The full `ThemeData` is rebuilt with `AppTheme.fromScheme(artScheme)` (section 12), so the slider, buttons and chips all follow the artwork.
- No `palette_generator`. The framework API is enough and produces contrast-safe M3 roles.

### 3.4 Role usage (only roles, never hex values in widgets)

| Use | Role |
|---|---|
| Screen background | `surface` |
| Cards, list groups, artwork placeholders | `surfaceContainerLow` / `surfaceContainerHighest` (placeholder) |
| Navigation bar, mini-player | `surfaceContainer` (mini-player: `surfaceContainerHighest` of the artwork scheme) |
| Search bar, bottom sheets, dialogs | `surfaceContainerHigh` / `surfaceContainerLow` / `surfaceContainerHigh` |
| Main play / subscribe button | `primary` / `onPrimary` |
| Play-with-time chip, selected nav indicator | `secondaryContainer` / `onSecondaryContainer` |
| Downloaded state, "New" badge | `tertiary` (`PodColors.downloaded`), `primary` (`PodColors.newEpisode`) |
| Played text, metadata | `onSurfaceVariant` |
| Dividers, outlines | `outlineVariant` |
| Snackbars | `inverseSurface` / `onInverseSurface`, action `inversePrimary` |
| Errors | `error`, `errorContainer` |
| Text on artwork | Only white over `PodColors.scrim` gradient (black 0% to 72%) |

## 4. Typography

- **Family: Figtree** (Google Fonts, variable weights 300 to 900) for all text. It is warm, geometric and very legible at small sizes. Bundle the font files in `assets/google_fonts/` and set `GoogleFonts.config.allowRuntimeFetching = false` so text renders offline and on first launch.
- Expressive touch: headlines use heavier weights (700/800) with slightly tight letter spacing. Body text stays at regular weight.
- All timestamps and durations use `FontFeature.tabularFigures()` so digits don't shift while playing.

| Role | Size / line height | Weight | Letter spacing | Used for |
|---|---|---|---|---|
| displaySmall | 36 / 44 | 800 | -0.5 | Onboarding hero |
| headlineLarge | 32 / 40 | 800 | -0.5 | Large-screen page titles |
| headlineMedium | 28 / 36 | 800 | -0.25 | Large top app bar titles (Home, Library) |
| headlineSmall | 24 / 32 | 700 | 0 | Podcast title on detail, episode title on Now Playing |
| titleLarge | 22 / 28 | 700 | 0 | Small app bar titles, section headers |
| titleMedium | 16 / 24 | 600 | 0.1 | Episode row title, card titles, sheet titles |
| titleSmall | 14 / 20 | 600 | 0.1 | Artwork card title |
| bodyLarge | 16 / 24 | 400 | 0.15 | Descriptions, show notes |
| bodyMedium | 14 / 20 | 400 | 0.25 | Row secondary text |
| bodySmall | 12 / 16 | 400 | 0.4 | Author line on cards |
| labelLarge | 14 / 20 | 600 | 0.1 | Buttons |
| labelMedium | 12 / 16 | 600 | 0.5 | Nav labels, chips, metadata line ("MAR 3 · 52 MIN") |
| labelSmall | 11 / 16 | 600 | 0.5 | Badges |

Episode metadata line: `labelMedium`, uppercase, `onSurfaceVariant`.

## 5. Tokens

Defined as `const` values in `lib/core/theme/tokens.dart`. Widgets use these names, never literal numbers.

### 5.1 Spacing (`Space`), 4dp grid
| Token | dp | Use |
|---|---|---|
| `Space.xxs` | 2 | Hairline gaps (progress line under mini-player) |
| `Space.xs` | 4 | Icon to text inside chips |
| `Space.sm` | 8 | Between lines of a row, gaps in card grids |
| `Space.md` | 12 | Gaps between items in horizontal rows |
| `Space.lg` | 16 | **Screen horizontal margin (compact)**, list tile padding |
| `Space.xl` | 24 | Margin on medium/expanded, gap between sections |
| `Space.xxl` | 32 | Now Playing vertical rhythm |
| `Space.xxxl` | 48 | Empty-state illustration spacing |

### 5.2 Radius (`Radii`)
| Token | dp | Use |
|---|---|---|
| `Radii.xs` | 4 | Progress bars, badges |
| `Radii.sm` | 8 | Small artwork (≤ 56dp), chips, snackbars |
| `Radii.md` | 12 | Artwork 57 to 160dp, cards, text fields |
| `Radii.lg` | 16 | Mini-player, large cards, featured carousel items |
| `Radii.xl` | 28 | Now Playing artwork, bottom sheets (top corners), dialogs, playing-state play button |
| `Radii.full` | 999 | Pills: buttons, search bar, play chip |

### 5.3 Elevation
M3 tonal elevation: depth comes from `surfaceContainer*` roles, not shadows.
| Level | Use |
|---|---|
| 0 | Everything by default (cards are flat with `surfaceContainerLow`) |
| 1 | Mini-player (shadow 1 so it separates from the scrolling list) |
| 3 | Scrolled-under app bar (`scrolledUnderElevation: 3`), FAB |
| Modal | Sheets and dialogs use the M3 defaults |
`surfaceTintColor` is transparent everywhere. Tonal surfaces are already handled by container roles.

### 5.4 Sizes (`Sizes`)
| Token | dp |
|---|---|
| `Sizes.minTouch` | 48 |
| `Sizes.artRow` | 56 (episode row thumbnail) |
| `Sizes.artCard` | 144 (compact), 168 (medium+) |
| `Sizes.artDetail` | 160 (detail header) |
| `Sizes.miniPlayer` | 64 (minimum, grows with text scale) |
| `Sizes.playButtonLarge` | 88 |
| `Sizes.navBar` | 72 |
| `Sizes.maxContentWidth` | 840 (center reading content on wide screens) |

## 6. Iconography and imagery

- **Icons: Material Symbols Rounded** (`material_symbols_icons` package, `Symbols.*`), weight 400, optical size 24, grade 0. Selected and active states use `fill: 1`. Do not mix with `Icons.*`.
- Default size 24. Now Playing transport icons: 32 (skip), 40 (play). Metadata icons: 16.
- Key icons: home, search, inbox, library_music, play_arrow / pause, replay_10, forward_30, speed, bedtime (sleep), queue_music (Up next), download / download_done / downloading, check_circle (played), more_vert, share, format_list_bulleted (chapters), subtitles (transcript), settings, account_circle, bolt (skip silence).
- **Artwork:** use `cached_network_image`. iTunes artwork URLs accept any size: replace `600x600bb` with `{px}x{px}bb` where `px = (dp * devicePixelRatio).ceil()` rounded up to 100, 200, 300, 600 or 1200. Always `BoxFit.cover`, always clipped to a `Radii` token, and given a 1dp `outlineVariant` border at 40% alpha so light covers stay visible on light surfaces.
- Artwork placeholder: `surfaceContainerHighest` with a centered `Symbols.podcasts` icon in `onSurfaceVariant`. Error state is the same placeholder, never a broken-image icon.
- No blurred `BackdropFilter` backgrounds. They are expensive on phones and lower text contrast. The artwork scheme replaces them.

### 6.1 Brand & App Icon (TanakaCast)

- **Mark concept ("Tide-T Broadcast Waveform"):** Five symmetric full-capsule vertical bars (`cornerRadius = width / 2`) forming an unmistakable **"T"** monogram and broadcast waveform silhouette. Canonical source vector: `docs/design/tanakacast_mark.svg`.
- **Canonical normalized bar coordinates (`0..1` square space)** for Flutter `CustomPainter` (`brand_mark.dart`) and native vector/raster assets:

| Bar | `cx` | `top` | `width` | `height` | `cornerRadius` |
|---|---|---|---|---|---|
| `outer_left` | `0.136` | `0.225` | `0.112` | `0.170` | `0.056` |
| `inner_left` | `0.308` | `0.170` | `0.136` | `0.280` | `0.068` |
| `center_stem` | `0.500` | `0.170` | `0.148` | `0.680` | `0.074` |
| `inner_right` | `0.692` | `0.170` | `0.136` | `0.280` | `0.068` |
| `outer_right` | `0.864` | `0.225` | `0.112` | `0.170` | `0.056` |

- **Launcher icon palette & depth:** Linear diagonal Tide gradient from `#267BF5` (top-left) through `#1E6FE8` to `#0E42A3` (bottom-right), with a subtle upper-center glow (`#5CA6FF` at 22% alpha) and low-alpha concentric broadcast rings (`#FFFFFF` at 6–10% alpha) behind the pure `#FFFFFF` emblem.
- **Safe zones & platform deliverables:**
  - **Android Adaptive + Monochrome:** `108dp × 108dp` canvas (`ic_launcher_background.xml`, `ic_launcher_foreground.xml`, `ic_launcher_monochrome.xml`). The flat `#FFFFFFFF` (foreground) and `#FF000000` (monochrome) emblem sits inside a centered `52dp × 52dp` box, safely within the `66dp` masked safe circle.
  - **iOS AppIcon:** 19 entries (15 unique PNGs) in `AppIcon.appiconset`, full-bleed square opaque `RGB` (no alpha channel), emblem scaled to `68%` of canvas.
  - **Notification small icon (`ic_stat_podcast.xml`):** `24dp × 24dp` pure `#FFFFFFFF` silhouette on transparent canvas with ~2dp optical padding.
  - **Splash & in-app circular badge:** Emblem scaled to `68%` (`0.68`) of the circular container diameter. Light splash uses `#FFF8F9FF` surface, `#FFD8E2FF` badge fill, and `#FF1E6FE8` emblem; dark splash uses `#FF111318` surface, `#FF004494` badge fill, and `#FFADC6FF` emblem (`112dp` badge inside `128dp` safe zone on Android 12+ `288dp` `ic_splash_logo.xml`). In-app badges use tonal `primaryContainer` / `onPrimaryContainer` or `primary` / `onPrimary`.

## 7. Layout and adaptive navigation

Window size classes use `MediaQuery.sizeOf(context).width`:

| Class | Width | Navigation | Mini / Now Playing | Content |
|---|---|---|---|---|
| Compact | < 600 | `NavigationBar` (bottom, 72dp) | Mini-player floats above nav bar; Now Playing is a full-screen expanding panel | 1 column, 16dp margins |
| Medium | 600 to 839 | `NavigationRail`, labels shown, 80dp | Mini-player docked at the bottom of the content pane | 24dp margins, grids 3 to 4 columns |
| Expanded | 840 to 1199 | `NavigationRail` + FAB-less header | Same as medium | List-detail: Podcast detail opens beside Library/Search lists (list 360dp), if the window is at least 480dp high |
| Large | ≥ 1200 | `NavigationRail` | **Persistent Now Playing side pane, 360dp**, replaces the mini-player | List-detail + player pane |

**Destinations (4):** Home, Search, Inbox, Library. Settings and Account are reached from the avatar `IconButton` at the end of every top-level app bar (signed out: `account_circle` icon; signed in: 32dp avatar). Tabs keep their state (`StatefulShellRoute.indexedStack` in go_router or an `IndexedStack`). Do not swipe between destinations. Reselecting the active destination scrolls to top.

Inbox shows a badge with the new-episode count (`Badge.count`, max "99+").

Shell structure (compact):
```
┌───────────────────────────────┐
│ status bar                    │
│ ┌ top app bar ──────────── (●)│  (●) = avatar → Settings
│ │ destination content         │
│ │ (scrolls under app bar)     │
│ │                             │
│ ├─────────────────────────────┤
│ │▣ Title of episode…   ⏸   ⋯ │  mini-player, 8dp side inset, r16
│ │▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔│  2dp progress
│ └─────────────────────────────┘
│  ⌂Home  ⌕Search  ✉Inbox  ▤Library │  NavigationBar
└───────────────────────────────┘
```
Scrollable content gets bottom padding equal to the mini-player height + 8dp while the player is visible, so the last row is never hidden.

### 7.1 Foldables and postures

Foldables are supported on top of the size classes. **The window size class picks the navigation and pane count. The posture decides where the panes go.** Content is never placed across a hinge or a half-opened fold.

**Detection** (`lib/core/layout/fold_info.dart`):
```dart
enum Posture { flat, tabletop, book }

class FoldInfo {
  const FoldInfo(this.posture, this.bounds);
  final Posture posture;
  final Rect? bounds; // the fold/hinge in logical px, window coordinates
  bool get separating => posture != Posture.flat;

  static FoldInfo of(BuildContext context) {
    for (final f in MediaQuery.displayFeaturesOf(context)) {
      if (f.type != DisplayFeatureType.fold && f.type != DisplayFeatureType.hinge) continue;
      final horizontalLine = f.bounds.width > f.bounds.height;
      // A hinge always occludes; a fold only separates when half-opened.
      final separating = f.type == DisplayFeatureType.hinge ||
          f.state == DisplayFeatureState.postureHalfOpened;
      if (!separating) return FoldInfo(Posture.flat, f.bounds);
      return FoldInfo(horizontalLine ? Posture.tabletop : Posture.book, f.bounds);
    }
    return const FoldInfo(Posture.flat, null);
  }
}
```
- Features are reported only while the app window overlaps them (not in split-screen on one half), and only for the current window. Always re-read them from `MediaQuery`; never cache them.
- Pane rects come from the fold bounds: the panes are `Rect.fromLTRB(0, 0, w, bounds.top)` and `Rect.fromLTRB(0, bounds.bottom, w, h)` (tabletop), or the left/right equivalents (book). A hinge's width is a gap; a fold has zero width.
- **Flat but unfolded** (vertical fold, `postureFlat`, width ≥ 840): use the normal expanded list-detail layout, but **snap the list/detail divider to the fold** when it falls within 35 to 65% of the width, so nothing important sits on the crease.

**Size classes and posture**

| Window class | Flat | Tabletop (horizontal fold, half-open) | Book (vertical fold/hinge) |
|---|---|---|---|
| Compact (outer cover screens, folded phones) | Section 7 compact | Top/bottom split (below) if the top pane is ≥ 200dp; otherwise compact | n/a |
| Medium / Expanded (unfolded) | Section 7 rules + divider snapped to the fold | Top/bottom split | Two panes split exactly at the hinge |
| Large (≥ 1200) | Section 7 | Top/bottom split | Two panes; the player pane goes in the right pane |

**Tabletop posture.** The top half is for viewing, the bottom half is for touch.
```
Now Playing                          Podcast detail
┌─────────────────────────────┐      ┌─────────────────────────────┐
│   ┌───────┐  Episode title  │      │ ┌─────┐ Show Title          │
│   │  art  │  Show name      │      │ │ art │ Author · Comedy     │
│   └───────┘  Chapter 3      │      │ └─────┘ [Subscribed ✓]      │
│  (art = min(topH-48, 280))  │      │ Description (3 lines)…      │
╞═════════════ fold ══════════╡      ╞═════════════ fold ══════════╡
│ ━━━━━━━━━●─────────  -40:11 │      │ ⌕ 312 episodes  [Newest ▾]  │
│     ⟲10    ( ▶ )    30⟳     │      │ EpisodeRow                  │
│  1.5×   ☾   ≡ 4   chapters  │      │ EpisodeRow (scrolls)        │
└─────────────────────────────┘      └─────────────────────────────┘
```
- Now Playing: artwork + titles in the top pane (artwork left of the text when the top pane is shorter than 360dp). Scrubber, transport and secondary controls go in the bottom pane. Transcript (if any) replaces the artwork in the top pane through a toggle in the bottom pane.
- **Auto-expand:** entering tabletop while audio plays expands the player panel. Leaving tabletop collapses it again, but only if it was auto-expanded.
- Podcast detail: the header (not collapsing) goes in the top pane and the episode list scrolls in the bottom pane.
- Other screens: content in the top pane. The bottom pane holds the mini-player as a "control deck" (artwork 56, title, play, ±skip) above the `NavigationBar`.
- Sheets open from the bottom (in the touch half). Dialogs: pass `anchorPoint` to `showDialog` and `showModalBottomSheet`. Material dialogs wrap themselves in `DisplayFeatureSubScreen`, so they stay on one side of the fold. Default anchor: the bottom pane.

**Book posture.** Two panes split exactly at the hinge, with nothing across it.
```
┌───────────────┃───────────────┐
│ ▤ Library  (●)┃ ←  Show Title │
│ [Shows|Down…] ┃ ┌───┐ Author  │
│ [art][art]    ┃ └───┘ [✓]     │
│ [art][art]    ┃ EpisodeRow    │
│ ▣ mini-player ┃ EpisodeRow    │
│ ⌂  ⌕  ✉  ▤    ┃               │
└───────────────┃───────────────┘
```
- Built with a `FoldAwareTwoPane` widget (own widget, no dependency): a `Row` of `SizedBox(width: bounds.left)`, a gap of `bounds.width`, and `Expanded`. Each pane gets its own `MediaQuery` (`removePadding` and `displayFeatures: []`) so its children lay out as an ordinary compact screen.
- The left pane holds the destination list plus the compact `NavigationBar` and mini-player (they never cross the hinge). The right pane holds the detail (Podcast/Episode detail, Settings group). Nothing is selected → `EmptyState` "Pick a show".
- Now Playing expands **inside the right pane**, so the list stays usable.

**Continuity on fold and unfold**
- The route stack is the single source of truth (go_router paths such as `/library/podcast/:id`). Layouts only decide how to *present* it. Unfold: a detail route on top becomes the right/detail pane. Fold: the detail pane becomes a pushed page over the list. Back still works in both.
- Scroll positions survive because list widgets keep the same `PageStorageKey` in every layout (and controllers live in state above the layout switch). Don't use `GlobalKey` to move subtrees.
- Playback lives in the audio service and is unaffected. The player panel's `t` (collapsed/expanded) is kept.
- Android: keep `configChanges` including `screenSize|smallestScreenSize|screenLayout|orientation` on the Flutter activity so fold events don't recreate it. Set `restorationScopeId` so state survives process death.
- Layout changes animate (section 9.10). They never jump.

**Outer cover screens**
- These use the compact layout unchanged. On very small windows (**width < 360 or height < 480**): `NavigationBar` labels show only for the selected item (`onlyShowSelected`), `PodcastCard` width 120, Now Playing moves the secondary row into the overflow and sizes the artwork `min(width - 32, height × 0.4)`. If height < 480, Now Playing uses its landscape (2-column) layout.
- The mini-player stays usable: 64dp, artwork + title + play/pause. The skip button is hidden below 360dp.

**Implementation** (`lib/core/layout/`)
- `WindowLayout.of(context)` is the only place that reads size class, posture and fold bounds. A posture needs 200dp on both sides of the fold. Inside a pane it describes the pane.
- Tab pages are `PanePage`s in the tab's own navigator. The shell publishes a `PaneLayout`, and each page places itself: beside the list, a detail page is a see-through route that fills only its pane. No subtree moves, so state, scroll offsets and back are the same in every layout.
- Lists open details with `openDetail(context, location)`. Side by side it replaces the open detail; otherwise it pushes.
- A flat window splits into list and detail only when it is at least 840dp wide **and 480dp high**, so a phone in landscape shows one page at a time. The list keeps the full width until something is opened. A book always shows both panes.
- Pages above the shell are wrapped in `FoldSafe`. A show or episode opened from one of them (Storage) is a page above the shell too, so back returns there. Every `showDialog` and `showModalBottomSheet` passes `anchorPoint: foldAnchorPoint`.
- `FoldSplitScrollView` gives a page its header above a horizontal fold and its list below.

**Testing:** cover tabletop, book and flat-unfolded by wrapping widgets in `MediaQuery(data: MediaQueryData(size: ..., displayFeatures: [DisplayFeature(bounds: ..., type: DisplayFeatureType.fold, state: DisplayFeatureState.postureHalfOpened)]))` in widget and golden tests. Also test on the foldable emulator profiles (7.6" Fold-in, 8" Fold-out).

## 8. Components

Each component goes in `lib/ui/components/` with the class name shown.

### 8.1 `ArtworkImage`
Props: `url`, `size` (dp), `radius` (defaults by size: ≤56 → `Radii.sm`, ≤160 → `Radii.md`, otherwise `Radii.lg`), `heroTag?`. It resizes the iTunes URL (section 6), shows the placeholder while loading or on error, and fades in over `Durations.short4`. `Semantics(image: true, label: '<podcast> artwork')`, or `excludeSemantics` when the parent row already names the show.

### 8.2 `PodcastCard` (grid and horizontal rows)
```
┌──────────┐
│          │  ArtworkImage 1:1, Radii.md
│   art    │  ● subscribed: 20dp tertiary check badge, top-right, 6dp inset
└──────────┘
Show title up to   ← titleSmall, 2 lines, ellipsis
Author name        ← bodySmall, onSurfaceVariant, 1 line
```
- Width `Sizes.artCard`. No card background: the artwork and text sit directly on the surface. Ink ripple covers the whole card (`InkWell` with `Radii.md`).
- Tap opens Podcast detail (Hero on artwork, tag `art-<collectionId>`). Long-press opens the podcast actions sheet (Subscribe/Unsubscribe, Share, Mark all played).
- Ranked variant (Top charts): rank number in `headlineSmall` w800 `primary` to the left of the title.

### 8.3 `FeaturedCarousel` (Home)
`CarouselView.weighted(flexWeights: const [7, 2, 1], itemSnapping: true)`, height 220 (compact) / 280 (medium+). Item: artwork cover-fit, `Radii.lg` (the default carousel shape), bottom scrim with title `titleLarge` white + author `bodyMedium` white 80%. The title is hidden when the item is narrower than 120dp. **No auto-play.** Tap opens Podcast detail.

### 8.4 `SectionHeader`
```
Top charts                         See all ›
```
`titleLarge` on the left. The optional trailing `TextButton` "See all" has a chevron icon. Padding: `Space.lg` horizontal, `Space.xl` above, `Space.sm` below. Semantics: `header: true`.

### 8.5 `EpisodeRow`
The most important component. It is used in Podcast detail, Inbox, Downloads, History, Up next and search results.
```
┌───────────────────────────────────────────────────┐
│ ▣  MAR 3 · 52 MIN · ⤓                    (label)  │  ▣ 56dp art (shown only when list mixes shows)
│    Episode title that can wrap onto two           │  titleMedium, 2 lines
│    lines before ellipsis…                         │
│    Short plain-text description, one line…        │  bodyMedium, onSurfaceVariant, 2 lines (Podcast detail only)
│                                                   │
│  ( ▶  23 min left )  ▬▬▬▬▬▭▭▭      ⤓    ≡+    ⋮   │  play chip · progress · download · queue · more
└───────────────────────────────────────────────────┘
```
- Padding 16 horizontal, 12 vertical. A divider is not used. Rows are separated by 8dp spacing; the whole row is an `InkWell` that opens Episode detail.
- **Play chip** (`FilledButton.tonal`, `Radii.full`, height 36 visual / 48 touch): the icon and text show state:
  - unplayed: `play_arrow` + total duration ("52 min")
  - in progress: `play_arrow` + "23 min left" + a 48×4dp `LinearProgressIndicator` next to it (`PodColors.progressTrack` track, `primary` value)
  - now playing: animated 3-bar equalizer icon + "Playing"; tapping pauses (label becomes "Paused")
  - played: `check_circle` (fill) + "Played", chip becomes `TextButton` style
- **Download button** (`IconButton`): `download` → `downloading` (inside a 24dp `CircularProgressIndicator` with determinate value; tap cancels) → `download_done` in `PodColors.downloaded`. Error: `error` icon in `colorScheme.error`; tap retries.
- **Queue button**: `playlist_add` → `playlist_add_check` (fill, primary) when queued. Hidden in the Up next list itself.
- **More**: opens the episode actions sheet (8.10).
- Played rows: title color `onSurfaceVariant`, no weight change. Now-playing row: background `secondaryContainer` at 35% alpha, `Radii.md`.
- "New" (Inbox / unseen): 8dp `primary` dot before the metadata line.
- Swipe (Inbox, Up next, Downloads only): `Dismissible` start-to-end = add to queue / mark played (context dependent, shown with an icon on a `secondaryContainer` background); end-to-start = remove (`errorContainer`). Each swipe shows an Undo snackbar. Every swipe action is also in the More sheet and in semantics custom actions.

### 8.6 Search (`SearchAnchor.bar`)
- Pill bar, height 56, `surfaceContainerHigh`, leading `search` icon, hint "Search podcasts". Trailing: a clear button while there is text, otherwise the avatar (on the Search destination only).
- The open view (`SearchViewTheme`, full screen on compact, docked 360×480 on medium+) shows:
  1. Empty query: "Recent" list of history entries (`history` icon, a trailing `north_west` fills the query, swipe to remove), then "Browse categories" chips.
  2. Typing: debounce 300ms, then up to 8 podcast suggestions (40dp art + title + author). Enter or Search shows full results.
- Results page: `SegmentedButton` to switch between Podcasts and Episodes; Podcasts in a grid of `PodcastCard`s, Episodes as `EpisodeRow` with art.

### 8.7 Navigation
- `NavigationBar`: height 72, `surfaceContainer`, indicator `secondaryContainer`, labels always shown, selected icon `fill: 1`.
- `NavigationRail`: `surface` background, `labelType: all`, the same icons; leading slot shows the app mark (24dp Tide waveform logo) on expanded widths.

### 8.8 `MiniPlayer`
```
┌─────────────────────────────────────────────┐
│ ▣  Episode title, max 2 lines          ⏸  ⋯ │  48dp art r8 · titleSmall
│    Podcast name                             │  bodySmall onSurfaceVariant
│▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔│  2dp progress, primary on progressTrack
└─────────────────────────────────────────────┘
```
- Floating card: 8dp side inset, 8dp above the nav bar, min height 64, `Radii.lg`, elevation 1, background `surfaceContainerHighest` of the **artwork scheme**.
- Controls: play/pause `IconButton.filledTonal` (48dp). Trailing: "skip forward 30" on compact.
- Gestures: tap or drag up expands to Now Playing (section 9.3). Long-press opens the Up next sheet. When paused, swiping horizontally dismisses (stops) it with an Undo snackbar; while playing, swiping does nothing.
- Appears with a slide-up + fade (`Durations.medium2`) the first time playback starts. Never marquee text.

### 8.9 Now Playing controls
- **Scrubber:** M3 `Slider` (track 16dp tall visual, rounded, `primary` active, `secondaryContainer` inactive). While dragging, a value indicator above the thumb shows the target time, and chapter title if there are chapters. Elapsed time at left, **remaining** time (with "-") at right, `labelMedium` tabular figures. Chapter boundaries are 2dp ticks on the track.
- **Transport row:** `replay_10` (IconButton 56dp) · **Play/Pause** 88dp · `forward_30` (56dp). Skip intervals come from Settings (back 5/10/15/30, forward 10/15/30/45/60; defaults 10/30), and the icon is chosen to match (`replay_5`, `forward_10`, ...; for values without an icon, use a `replay` icon with a number below it).
- **Play button shape morph (Expressive):** paused = circle (`Radii.full`); playing = rounded square (`Radii.xl`). Animate `borderRadius` with the spatial spring (section 9). `primary` fill, `onPrimary` icon 40dp. Buffering: a `CircularProgressIndicator` (`strokeWidth` 3, `onPrimary`) replaces the icon.
- **Secondary row** (each a 48dp tonal `IconButton` with a label below in `labelMedium`): **Speed** ("1.0×", label shows the value), **Sleep** (shows remaining "14:59" or "End" when active, `fill: 1`), **Up next** (count badge), **Chapters** (only if there are chapters), **Transcript** (only if there is one). If space runs out, Chapters/Transcript move into the overflow menu.

### 8.10 Bottom sheets (`showModalBottomSheet`)
- `surfaceContainerLow`, top radius 28, drag handle shown, `useSafeArea: true`, max width 640 centered. Title `titleMedium` at the top-left. Content scrolls when tall (`isScrollControlled: true` + `DraggableScrollableSheet` for lists).
- **Episode actions:** Play next, Add to end of queue, Download / Remove download, Mark played / unplayed, Share episode, Share at current time, Go to podcast.
- **Speed sheet:** large value "1.5×" `headlineMedium`; `Slider` 0.5 to 3.0 in steps of 0.1; preset chips 0.8, 1.0, 1.2, 1.5, 1.8, 2.0; `SwitchListTile` "Skip silence" (`bolt` icon) and "Volume boost" (Android only, hidden elsewhere). Segmented "This show / All shows" sets the scope.
- **Sleep timer sheet:** large value ("Off", "14:59" or "End of episode"); "Turn off" and "Extend 5 min", disabled when they don't apply; chips 5, 15, 30, 45, 60 min and End of episode; a "Custom" slider from 5 min to 2 hr in steps of 5, which starts the timer on release. Every control is always there, so nothing moves. The volume fades over the last 10s.
- **Share sheet (timestamp):** preview card (art, episode title), `SwitchListTile` "Start at 12:04" (on by default when opened from the player), then the system share sheet.

### 8.11 Snackbars
Floating, `inverseSurface`, `Radii.sm`, placed above the mini-player (set the Scaffold's floating offset, or raise the snackbar by the mini-player height). One action at most ("Undo", "Retry", "View"). Duration 4s; 6s for snackbars with an action, and they stay until dismissed when TalkBack/VoiceOver is on (`MediaQuery.accessibleNavigationOf`). Examples: "Subscribed to <show>" · "Added to Up next" · "Download failed. Retry" · "Marked as played. Undo".

### 8.12 Loading, empty and error states
- **Skeletons** (`Skeleton` widget, no dependency): rounded rectangles in `surfaceContainerHighest` with an opacity pulse from 1.0 to 0.5 (1200ms, `Easing.standard`, repeat reverse). They mirror the real layout: card skeleton (art square + 2 bars), row skeleton (2 bars + chip pill). Static (no pulse) when `MediaQuery.disableAnimationsOf` is true. Skeletons appear only after 150ms so fast loads don't flash. Semantics: one "Loading" label per region.
- **Empty state** (`EmptyState`): 96dp icon in a 160dp `secondaryContainer` circle, title `titleLarge`, body `bodyMedium` `onSurfaceVariant` (max 2 lines), one `FilledButton.tonal` action. Centered, max width 360.
- **Error state** (`ErrorState`): same layout, `cloud_off` (offline) or `error` icon, `errorContainer` circle, action "Retry". Inline errors inside a list are a `Card` (`errorContainer`) with a Retry `TextButton`.
- **Offline banner:** `MaterialBanner`-style strip under the app bar: "You're offline · Showing downloads" with a "Downloads" action. `surfaceContainerHighest`.
- Pull to refresh (`RefreshIndicator`) on Home, Inbox, Podcast detail and Library Shows.

### 8.13 Buttons and form controls
- `FilledButton` for the primary action on a screen (Subscribe, Continue with Google). `FilledButton.tonal` for secondary actions (play chip). `OutlinedButton` for "Subscribed" (selected/toggled state, with a check icon). `TextButton` for low-emphasis actions. All have `Radii.full` and a minimum height of 48.
- Toggles: `Switch` with the thumb icon (check / close) on. Single choice in sheets: `RadioListTile`. Settings choices with ≤ 3 options: `SegmentedButton`.

## 9. Motion and micro-interactions

Motion should feel **physical, quick and warm**. Spatial movement uses springs (Material 3 Expressive), content changes use short fades, and small rewards (subscribe, download done, inbox zero) get some extra delight. Every animation has a reduced-motion version (9.8) and a performance budget (9.7).

**Tooling decisions**
- **Built-ins first:** `AnimationController`, `AnimatedSwitcher`, `AnimatedIcon`, `TweenAnimationBuilder`, `AnimatedTheme`, `Hero`, `SliverAppBar`, `ReorderableListView`, `RefreshIndicator`, `CustomPainter`, `SpringSimulation`.
- **`animations` package:** `FadeThroughTransition` (switching destinations), `OpenContainer` (episode row to episode detail), `SharedAxisTransition` (Settings sub-pages, onboarding).
- **`flutter_animate`: allowed, only for staggered list entrances and one-shot empty-state effects.** Reason: building staggers and chained effects by hand needs a controller and `Interval` math per item. `flutter_animate` makes each one a single readable line, is pure Dart (no native code, small), and its effects are plain transforms and opacity. Do not use it for gesture-driven or player motion; those stay on controllers and springs.
- **No Lottie or Rive.** Every effect here can be built with icons, painters and transforms, so they would only add size and a runtime. The particle burst is a roughly 60-line `CustomPainter`.

### 9.1 Tokens

Durations and easing come from the framework classes `Durations` and `Easing`. Springs are defined in `Motion` (`tokens.dart`, section 12.1).

| Token | Value | Use |
|---|---|---|
| `Motion.springSpatial` | ratio 0.8, stiffness 380 | Player expand/collapse, panel settle, artwork pause shrink |
| `Motion.springSpatialFast` | ratio 0.9, stiffness 800 | Play-button shape morph, chips, press feedback, scrubber thickening |
| `Motion.springBouncy` | ratio 0.55, stiffness 600 | Moments of delight: subscribe check, speed chip select, badge bump, download check pop |
| `Motion.springEffects` | ratio 1.0, stiffness 1600 | Opacity and color that follow gestures |
| Micro | `Durations.short2` (100ms), `Easing.standard` | Time bubble in/out, press tints |
| Content fade | `Durations.short4` (200ms), `Easing.standard` | Icon/label swaps, image fade-in |
| Enter | `Durations.medium2` (300ms), `Easing.emphasizedDecelerate` | Mini-player appear, list item entrance, sheets |
| Exit | `Durations.short3` (150ms), `Easing.emphasizedAccelerate` | Dismissals, row removal |
| Large transform | `Durations.medium4` (400ms), `Easing.emphasized` | Episode row to detail (OpenContainer), hero flights |
| Color | `Durations.long2` (500ms), `Easing.standard` | Artwork palette crossfade |
| Ambient | 4000ms loop, `Curves.easeInOutSine` | Artwork breathing, empty-state float |

Rules: nothing that changes layout runs longer than 400ms (except the color crossfade, ambient loops, and springs that follow a gesture). Interruptible motion (anything the user can touch mid-animation) uses springs that start from the current value and velocity.

### 9.2 Navigation and transitions

| Transition | Spec | Implementation |
|---|---|---|
| Push/pop (Android) | Predictive back: the page shrinks and follows the back swipe, then commits or cancels | `PredictiveBackPageTransitionsBuilder` in `PageTransitionsTheme` (12.4). Requires `android:enableOnBackInvokedCallback="true"` in the manifest |
| Push/pop (iOS) | Native slide with edge swipe | `CupertinoPageTransitionsBuilder` |
| Switching destinations | Fade-through: outgoing fades out over 90ms, incoming fades in and scales 0.92 to 1.0 over 210ms | `animations` `FadeThroughTransition` inside go_router `StatefulShellRoute.indexedStack` with a custom `navigatorContainerBuilder`: keep all branches in a `Stack`; inactive branches are `Offstage` + `TickerMode(enabled: false)`; only the incoming branch is wrapped in the transition, so state is kept |
| Reselecting the active destination | Scroll to top | `ScrollController.animateTo(0, duration: Durations.medium4, curve: Easing.emphasizedDecelerate)` |
| Podcast card to Podcast detail | Artwork flies from the card into the detail header and its corner radius morphs `Radii.md` to `Radii.lg` | `Hero(tag: 'art-$collectionId')` + `flightShuttleBuilder` that animates `ClipRRect` radius with the flight animation. Use the same artwork URL size on both ends (or `placeholder` = small cached image) so the image doesn't flash |
| Podcast detail header | Collapsing header with parallax | `SliverAppBar(pinned: true, expandedHeight: 320, flexibleSpace: FlexibleSpaceBar(collapseMode: CollapseMode.parallax))`. Inside `flexibleSpace`, a `LayoutBuilder` computes collapse `c` from 0 to 1. Artwork scale 1.0 to 0.6 and opacity 1 to 0 over c 0 to 0.7; header text moves at a 0.5 parallax factor; the toolbar title fades in over c 0.8 to 1.0. The gradient background stays fixed |
| Episode row to Episode detail | Container transform: the row grows into the page | `OpenContainer` (`transitionType: fade`, `transitionDuration: Durations.medium4`, `closedShape` `Radii.md`, `closedElevation: 0`, `openColor`/`closedColor: surface`). Row buttons (play chip, download) keep handling their own taps |
| Sheets | M3 default slide-up; drag handle follows the finger | `showModalBottomSheet` (built-in) |
| Settings sub-pages, onboarding steps | Shared axis X | `SharedAxisTransition` via `PageTransitionSwitcher`, or route-level `SharedAxisPageTransitionsBuilder` |
| Search open | Bar expands into the full view | Built-in `SearchAnchor` animation |

### 9.3 Mini-player to Now Playing (signature transition)

The player panel is **one widget in the shell, not a route**, with expansion `t` from 0 (mini) to 1 (full), driven by an unbounded `AnimationController`.

1. **Gestures:** a vertical drag on the mini-player (up) or on Now Playing (down, anywhere outside the scrubber) sets `t = t0 - dy / panelTravel`. On release: target = 1 if `velocity < -300dp/s` or `t > 0.5`, else 0 (mirrored when collapsing). Run `controller.animateWith(SpringSimulation(Motion.springSpatial, t, target, velocityInT))`. Taps animate the same way. Beyond 0 or 1, the drag meets rubber-band resistance (excess × 0.3).
2. **Shared artwork:** the artwork is a single widget whose rect is `Rect.lerp(miniArtRect, fullArtRect, Easing.emphasized.transform(t))`. Its radius is `lerp(Radii.sm, Radii.xl)`. It is in the same tree, so it needs no `Hero`. Positioning uses `CustomMultiChildLayout`/`Positioned` from the panel's `LayoutBuilder`.
3. **In step with t:** panel height (64 to full screen); outer radius `Radii.lg` to 0; side inset 8 to 0; mini title/controls opacity 1 to 0 over t 0 to 0.25; Now Playing content opacity 0 to 1 over t 0.35 to 1.0 plus translateY 24dp to 0; nav bar translateY `t × navHeight`; scrim behind the panel 0 to 32%. The panel background lerps from the mini-player color (`surfaceContainerHighest`) to the Now Playing gradient.
4. **Collapse:** drag down, the ⌄ button, or system back.
5. **Predictive back:** when `t == 1`, use `PopScope(canPop: false)` and a `WidgetsBindingObserver` with `handleStartBackGesture` / `handleUpdateBackGestureProgress` / `handleCommitBackGesture` / `handleCancelBackGesture`. Progress `p` maps to a panel scale of `1 - 0.1p`, an outer radius of `p × Radii.xl`, and translateX `±8p` toward the swipe edge. Commit runs the spring to `t = 0`; cancel springs back to scale 1.
6. **Haptics:** `AppHaptics.tap` when a drag settles fully open. Nothing on collapse.
7. **Mini-player first appearance:** slide up from behind the nav bar (translateY 100% to 0) + fade, `Durations.medium2`, `Easing.emphasizedDecelerate`. Dismiss (paused + horizontal swipe): follows the finger, then exits with `Durations.short3` `emphasizedAccelerate`, then the Undo snackbar.
8. **Episode changes in the mini-player:** artwork crossfade (`Durations.short4`); title/subtitle `AnimatedSwitcher` with slide 8dp (from the right for next, from the left for previous) + fade.

### 9.4 Player micro-interactions

**Play/Pause button (Now Playing and mini-player)**
- Icon: `AnimatedIcon(icon: AnimatedIcons.play_pause, progress: c)`, `c` animated over `Durations.short4` with `Easing.emphasized`. This is the one allowed non-Symbols icon because its morph is built in.
- Shape morph (Now Playing only): paused = circle, playing = rounded square (`Radii.xl`). Animate `BorderRadius` with `Motion.springSpatialFast` (`TweenAnimationBuilder` cannot use springs, so drive an `AnimationController.animateWith(SpringSimulation)`).
- Press: scale to 0.92 on pointer down (spring fast); on release, spring back to 1.0 with slight overshoot (`springBouncy`). `AppHaptics.tap` on toggle.
- Buffering: the icon crossfades to a `CircularProgressIndicator` (stroke 3, `onPrimary`) after 300ms of buffering (shorter buffers show nothing).

**Artwork "breathing"**
- While playing and the panel is fully open: scale 1.0 ↔ 1.015, period 8s (4s each way, `Curves.easeInOutSine`), via `AnimationController.repeat(reverse: true)` + `ScaleTransition`, wrapped in `RepaintBoundary`.
- On pause: stop the loop and spring the scale to 0.92 (`Motion.springSpatial`). On play: spring to 1.0, then resume the loop.
- The loop stops when `t < 1`, when the app goes to the background (`AppLifecycleListener`), and with reduced motion.

**Artwork palette crossfade (episode changes)**
- The artwork image crossfades (`Durations.medium2`). The theme (the whole player, background gradient, slider, buttons) lerps through `AnimatedTheme` over `Durations.long2`, `Easing.standard` (12.6). The gradient reads theme colors, so it lerps for free. The image switches right away; the palette follows when ready (usually < 100ms after decode).

**Scrubber**
- Idle: track 8dp, thumb 4×24dp (M3 2024 style). On drag start: the track thickens to 16dp and the thumb to 4×44dp (`Motion.springSpatialFast`, via a `SliderTheme` whose values come from an animation). On release they return.
- Time bubble: while dragging, a pill above the thumb (`inverseSurface`, `labelLarge` tabular, padding 8×4, `Radii.full`) shows the target time and, on a second line, the chapter title. It fades and scales in from the thumb (0.8 to 1.0, `Durations.short2`). Built with `OverlayPortal` so it isn't clipped. The elapsed/remaining labels dim to 38% while dragging.
- Haptics: `AppHaptics.tick` on drag start and when crossing a chapter boundary (the tick briefly grows 2dp to 6dp).
- Smoothness: interpolate position between audio-stream updates with a `Ticker` (`lastPosition + elapsed × speed`). The bar then moves at display refresh rate without rebuilding on every stream event. Only the scrubber subtree listens.
- Jumps (timestamp tap, chapter tap): animate the thumb to the new value over `Durations.medium2`, `Easing.emphasized`.

**Skip ±seconds**
- On tap, the icon rotates (-30° for back, +30° for forward) and springs back (`springSpatialFast`). A floating label ("-10" / "+30", `labelLarge` w700 `primary`) rises 24dp from the icon and fades out over 600ms (`Easing.emphasizedDecelerate`).
- Repeated taps within 800ms add up: the label updates to "+60", "+90" with a scale bump (1.0 to 1.15 to 1.0, `springBouncy`) instead of spawning new labels. `AppHaptics.tap` per tap.
- Double-tap the left/right half of the Now Playing artwork to skip back/forward: a circular ripple (`secondaryContainer` at 40%, radius 0 to 120dp, 350ms, fades in the last 40%) spreads from the tap point with the same floating label.

**Speed**
- In the speed sheet, the large "1.5×" value changes like an odometer: `AnimatedSwitcher` with vertical slide (up when faster, down when slower) + fade, `Durations.short4`.
- Preset chips: on select, scale 1.0 to 1.08 to 1.0 (`springBouncy`), fill color crossfades `Durations.short4`, `AppHaptics.toggle`. The slider snaps to presets with an `AppHaptics.tick`.
- Skip silence on: the `bolt` badge on the Speed button pulses once (scale 1 to 1.3 to 1, `springBouncy`). The "Saved 3 min" counter ticks up with the odometer switcher.

**Sleep timer**
- The Sleep button is a 40dp `CircularProgressIndicator` ring (stroke 2.5, `primary`) around the moon icon. Its value is remaining / total and is tweened smoothly each second (`TweenAnimationBuilder`, 1000ms linear), so the ring drains continuously. The label below shows "14:59" (tabular).
- In the last 60s, the ring color lerps to `tertiary` and the moon icon slowly pulses opacity (1.0 ↔ 0.6, 2s).
- **Volume fade-out:** over the last 10s, the audio handler ramps volume 1.0 to 0.0 with `Curves.easeIn` (100ms steps), then pauses and restores volume to 1.0. When the app is next opened: snackbar "Sleep timer ended" with "Extend 5 min". No haptics (the user may be asleep).
- Setting a timer: `AppHaptics.tap`. The ring sweeps in from 0 to full (`Durations.medium4`, `Easing.emphasizedDecelerate`).

**Now-playing equalizer (episode rows, Up next, mini-player artwork badge)**
- 3 bars, 3dp wide, 2dp gap, in a 14dp box, `primary`, rounded caps. One `AnimationController` (1200ms, repeat) drives a `CustomPainter`. Bar heights are `0.35 + 0.65 × |sin(2π·v + φᵢ)|` with phases 0, 0.33, 0.66 and slightly different frequencies (1×, 1.5×, 0.75×) so they don't look looped.
- Paused: bars settle to the static heights 40/70/50% (`Durations.short4`). One painter per visible row; the `ListView` disposes off-screen rows, so no extra tickers.

### 9.5 List, library and action micro-interactions

**Staggered entrance (Discover sections, Library grid, Inbox, search results)**
- Runs only when content first replaces a skeleton. It does not run on tab revisit, scroll-in or refresh. Track a `hasAnimatedIn` flag in the screen's state or `PageStorage`.
- Each item: fade 0 to 1 + slideY 16dp to 0, `Durations.medium2`, `Easing.emphasizedDecelerate`, stagger 40ms. Only the first 8 visible items stagger; the rest appear immediately, so the whole entrance takes ≤ 600ms. Discover animates whole sections (header + row) as single units, with a 60ms stagger.
- `flutter_animate`: `child.animate(delay: (40 * i).ms).fadeIn(duration: 300.ms, curve: Easing.emphasizedDecelerate).slideY(begin: 0.05, end: 0)`.

**Skeleton to content**
- `AnimatedSwitcher(duration: Durations.medium1, switchInCurve: Easing.standard)` with a top-aligned `layoutBuilder`. Skeletons match the real layout, so nothing jumps. The stagger above runs on the incoming content. The skeleton pulse is described in 8.12.

**Pull to refresh (Home, Inbox, Podcast detail, Library)**
- M3 `RefreshIndicator` (`color: primary`, `backgroundColor: surfaceContainerHigh`), `AppHaptics.tap` when the refresh triggers.
- After a refresh that brings new episodes: snackbar "3 new episodes", and the new rows get a highlight flash (`secondaryContainer` background fading to transparent over 1200ms, `Easing.standard`).

**Subscribe (signature delight)**
- "+ Subscribe" (`FilledButton`) becomes "✓ Subscribed" (outlined) in one custom `SubscribeButton`:
  - Background `primary` to transparent and border 0 to 1dp `outline` (`Durations.short4`). The label crossfades and the width changes via `AnimatedSize` (`springSpatialFast` feel, `Durations.short4`).
  - Icon: the `+` rotates 90° and fades out while the check scales in 0 to 1 with `springBouncy` overshoot.
  - **Particle burst:** 10 particles (6 dots of 4dp, 4 four-point stars of 6dp) in `primary`, `tertiary` and `secondary`. They are emitted radially from the icon center (angles evenly spaced ± 12° jitter) and travel 24 to 40dp over 500ms with `Easing.emphasizedDecelerate`. Each scales 1 to 0.4 and fades out over the last 40%. Paint them with a `CustomPainter` in an `OverlayPortal`, so they aren't clipped, inside a `RepaintBoundary`.
  - `AppHaptics.success`. Snackbar "Subscribed to <show>".
- Unsubscribe (after the confirmation dialog): the reverse morph, no burst, `AppHaptics.destructive`.
- The same burst (smaller: 6 particles) plays once for "You're all caught up" in the Inbox.

**Download button**
- idle `download` → (tap, `AppHaptics.tap`) **queued**: indeterminate 24dp ring (stroke 2) around a small `stop` icon → **downloading**: determinate ring, value tweened over 300ms per update (`TweenAnimationBuilder`) so it never jumps → **done**: the ring sweeps to 100%, then the ring scales to 0.6 and fades (`Durations.short3`) while a `tertiaryContainer` circle pops in (`springBouncy`). A check is drawn inside by path animation (`PathMetric.extractPath`, 250ms, `Easing.emphasizedDecelerate`). The resting state is `download_done` in `PodColors.downloaded`.
- Failure: the ring turns `error` and shakes horizontally (3 oscillations, 4dp, 300ms); the icon becomes `error`, tap to retry.
- `AppHaptics.success` on completion only if the row is on screen and the download was started by the user in the last 2 minutes.

**Mark played**
- A `check_circle` is drawn with the same path animation. The row title color lerps to `onSurfaceVariant` (`Durations.medium2`). The progress bar in the play chip fills to 100% and then fades out.

**Swipe actions (Inbox, Up next, Downloads)**
- Custom `SwipeActionRow` (a horizontal `GestureDetector`, not `Dismissible`, so the elastic behavior can be controlled):
  - Reveal: the action icon behind the row scales 0.6 to 1.0 and fades in as the drag goes from 0 to the threshold (25% of width, max 96dp). The background is `surfaceContainerHigh` until the threshold, then crossfades (`Durations.short2`) to the action color (`secondaryContainer` for queue, `tertiaryContainer` for played, `errorContainer` for remove/archive). The icon bumps (`springBouncy`).
  - Crossing the threshold: `AppHaptics.tick` (both directions).
  - **Elastic:** past the threshold, the row moves at 0.35× the finger (rubber band). Below the threshold, release springs back (`Motion.springSpatial`, carrying release velocity).
  - Commit, non-destructive (queue, played): the row springs back to 0 and the icon checks (path draw); `AppHaptics.tap`; Undo snackbar.
  - Commit, destructive (remove, archive, delete): the row slides out (`Durations.short3`, `emphasizedAccelerate`), then collapses height (`SizeTransition`, `Durations.short4`); `AppHaptics.destructive`; Undo snackbar restores it with the reverse animation.

**Reorderable Up next**
- `ReorderableListView.builder` with a `proxyDecorator`: animated elevation 0 to 6, scale 1.0 to 1.03, background `surfaceContainerHighest`, radius `Radii.md`, all driven by the proxy animation (`Durations.short4`, `Easing.emphasizedDecelerate`). Other rows shift with the built-in animation.
- `AppHaptics.lift` on lift (`onReorderStart`), `AppHaptics.drop` on drop (`onReorderEnd`).
- "Added to Up next" from anywhere: the Up next count badge (Now Playing, Library card) bumps scale 1 to 1.3 to 1 (`springBouncy`).

**Description and long text "More"**
- `AnimatedSize(duration: Durations.medium2, curve: Easing.emphasized)` on the text block. The More/Less label crossfades.

**Empty states**
- Entrance: the circle scales 0.8 to 1.0 (`springBouncy`), the icon fades in with a 100ms delay, and the title/body/button follow with a 40ms stagger (`flutter_animate`).
- Ambient: the icon floats ±4dp vertically (4s loop, `easeInOutSine`). It stops after 3 cycles to save battery.

**Sign-in and sync (#19)**
- Avatar: crossfade from `account_circle` to the photo (`Durations.medium2`) on sign-in.
- Syncing: the `sync` icon rotates (`RotationTransition`, 1000ms linear repeat). When the sync completes, it crossfades to `cloud_done` with a path-drawn check.
- The Library sign-in prompt card dismisses with fade + `SizeTransition` (`Durations.short4`).

**Transcript and chapters (#16, #17)**
- Current transcript segment: background highlight crossfades between paragraphs (`AnimatedContainer`, `Durations.medium2`). Auto-scroll uses `Scrollable.ensureVisible(duration: Durations.medium2, curve: Easing.emphasizedDecelerate, alignment: 0.3)`. The "Back to current" FAB scales in (`springBouncy`) when the user scrolls away.
- Current chapter in the player: title `AnimatedSwitcher` (slide up 8dp + fade). The chapter list highlight moves with `AnimatedContainer`.

### 9.6 Haptics map

**Rule:** only `AppHaptics` (`lib/core/haptics/`) talks to the platform, and `test/core/haptics_guard_test.dart` enforces it. Callers name what happened; the strength is chosen in that one file. Repeated controls have it built in, so use them: `lib/ui/components/haptic_controls.dart` (`HapticInkWell`, `HapticSwitchListTile`, `HapticRadioGroup`, `HapticSegmentedButton`, `HapticFilterChip`, `HapticChoiceChip`, `HapticRefreshIndicator`), plus `SkipButton` and `PlayPauseButton`. Play buttons that go through `togglePlayback` get theirs there.

Nothing is sent while Settings > Accessibility > "Haptic feedback" is off (on by default), or on web and desktop.

| Interaction | `AppHaptics` |
|---|---|
| Play/Pause toggle, episode play button, skip ± | `tap` |
| Bottom bar / rail destination | `tick` |
| Open an episode or podcast from its row or card | `tick` |
| Scrub start, chapter boundary, chapter / timestamp / transcript seek | `tick` |
| Speed slider start | `tick` |
| Switch, chip, radio, segment (incl. speed preset) | `toggle` |
| Sleep timer set | `tap` |
| Follow | `success` |
| Unfollow, delete a download, swipe out of the queue | `destructive` |
| Download start / cancel | `tap` |
| Download complete (user-started in the last 2 minutes, button on screen) | `success` |
| Swipe crosses threshold / commits | `tick` / `tap` |
| Reorder lift / drop | `lift` / `drop` |
| Pull-to-refresh triggers, player panel settles open by drag | `tap` |
| Long-press (opens actions sheet) | `longPress` (`HapticInkWell`) |
| Errors, sleep timer end, background events | None |

**Strengths.** Flutter's `HapticFeedback` names don't match what Android plays, so `AppHaptics` maps per platform:

| Strength | Methods | Android constant | iOS |
|---|---|---|---|
| Tick | `tick` | `CONTEXT_CLICK` | selection click |
| Click | `tap`, `toggle`, `destructive`, `drop` | `VIRTUAL_KEY` | light impact |
| Heavy | `success`, `lift`, `longPress` | `LONG_PRESS` | medium impact |

On Android, `CLOCK_TICK` (Flutter's `selectionClick`) is too weak to feel on many phones and `KEYBOARD_TAP` (`mediumImpact`) follows the keyboard's vibration setting, so neither is used. All of these respect the system's touch feedback setting, which the Settings subtitle mentions; no `VIBRATE` permission is needed. Framework defaults the switch can't reach: text selection handles.

### 9.7 Performance

- **Target:** steady frames at the display's refresh rate (60, 90 or 120Hz). Budget during the player expand on a mid-range Android phone in `--profile`: UI thread < 6ms and raster < 6ms per frame. Check with the performance overlay and DevTools.
- **120Hz:** Flutter on Android follows the display rate. On iOS ProMotion, add `CADisableMinimumFrameDurationOnPhone = true` to `Info.plist`.
- **Isolate repaints:** use `RepaintBoundary` around the Now Playing artwork, the scrubber, each equalizer, skeleton blocks, the mini-player, the particle overlay and the sleep ring.
- **Rebuild narrowly:** position and progress streams feed leaf widgets only (`ValueListenableBuilder`, `StreamBuilder` or selectors at the scrubber/time labels/chip). Never call `setState` on a screen for playback ticks. Animated widgets take a `child` parameter so the static subtree isn't rebuilt (`AnimatedBuilder(child: ...)`).
- **Animate cheap properties:** transforms, opacity (`FadeTransition`, never an animated `Opacity` widget) and color. Avoid animating layout inside long lists (the only allowed exceptions are row removal `SizeTransition` and `AnimatedSize` on the description). No `BackdropFilter` or `saveLayer`. Use `Clip.antiAlias`, not `antiAliasWithSaveLayer`.
- **Stop idle tickers:** loops (breathing, equalizer, empty float, sync spin) stop when off screen (`TickerMode`, inactive branches), when the app is backgrounded (`AppLifecycleListener`), and when paused.
- **Images:** decode list artwork at display size (`memCacheWidth` = dp × devicePixelRatio) to avoid decode jank during flings. Precache the next episode's artwork (`precacheImage`) when the queue advances, so the palette crossfade doesn't wait for the network.
- **Palette extraction** (`ColorScheme.fromImageProvider`) uses a 100px image and runs at most once per URL (LRU cache, 12.6).

### 9.8 Reduced motion

Resolved by `Motion.reduced(context)` = `MediaQuery.disableAnimationsOf(context)` (Android "Remove animations", iOS "Reduce Motion") **or** the in-app Settings > Accessibility > "Reduce animations" switch.

| Effect | Reduced-motion behavior |
|---|---|
| Page transitions, predictive back | A `PageTransitionsTheme` whose builders all use a 150ms fade. Predictive back commits or cancels without the shrink |
| Destination switch | Instant |
| Mini-player ↔ Now Playing | Crossfade between the two states (`Durations.short3`). Drag still works (direct manipulation) but settles with a 150ms linear tween, no spring |
| Hero card to detail, OpenContainer | Fade only (`OpenContainer` `transitionType: fadeThrough`, Hero disabled with `HeroMode(enabled: false)`) |
| Parallax header | The header collapses without parallax or scale; only the title crossfade remains |
| Staggered entrance, empty-state entrance and float | None (content appears immediately) |
| Skeleton pulse, artwork breathing, equalizer, sync spin, sleep ring pulse | Static (equalizer shows fixed bars; sync shows a static icon + "Syncing…" text) |
| Play/pause icon morph, shape morph | Instant swap |
| Palette crossfade | 150ms |
| Particle burst, badge bumps, chip/icon overshoot | None. The final state appears with a 150ms fade |
| Skip floating label | The label appears in place, without rising, for 600ms, then disappears |
| Swipe actions | Follow the finger; no elastic overshoot; commit and spring-back use 150ms linear |
| Scrubber thickening, time bubble | Instant |
| Download / played check draw | Instant icon swap |
| Fold / unfold / posture change | Instant re-layout + 150ms crossfade |

Helper (add to `tokens.dart`):
```dart
extension MotionX on BuildContext {
  bool get reduceMotion =>
      MediaQuery.disableAnimationsOf(this) || AppSettings.of(this).reduceMotion;
  Duration motion(Duration normal) =>
      reduceMotion ? (normal == Duration.zero ? normal : Durations.short3) : normal;
}
```
`AppSettings.of` stands for whatever settings state the architecture provides (Riverpod/Provider etc.).

### 9.9 Where each animation is built (priority)

**Foundation (in the theme/shell work, before feature tickets; P0):**
1. `Motion` tokens, the `context.reduceMotion` helper, the reduced-motion page transitions theme and the `AppHaptics` wrapper.
2. Page transitions + predictive back (`PageTransitionsTheme`), destination fade-through with state kept, scroll to top on reselect.
3. Shared components with motion built in: `Skeleton` (pulse) + skeleton-to-content switcher, `EmptyState` entrance/float, `ErrorState`, snackbar placement above the mini-player, press-scale feedback for custom buttons, and `PathCheck` (the path-drawn check used by download, played and sync).
4. `ArtworkImage` fade-in and `AnimatedTheme` palette crossfade (`ArtworkTheme`).
5. `FoldInfo`, `FoldAwareTwoPane` and the posture re-layout animation (9.10). The tabletop Now Playing layout ships with #5.

**By feature ticket:**

| Ticket | Animations | Priority |
|---|---|---|
| #2 Discover / search | Staggered section entrance, Hero card → detail, `CarouselView` snapping, pull-to-refresh, search view (built-in) | P0 hero + refresh; P1 stagger |
| #3 Podcast detail | Collapsing parallax `SliverAppBar` (Hero target), description `AnimatedSize`, row → Episode detail `OpenContainer` | P0 header; P1 OpenContainer |
| #4 Subscriptions | Subscribe morph + haptic, **particle burst**, Library grid stagger, unplayed badge bump | P0 morph; P1 burst + stagger |
| #5 Core player + mini-player | **Mini → Now Playing transform with drag + predictive back**, mini-player appear/dismiss, play/pause `AnimatedIcon` + shape morph, scrubber thickening + time bubble + smooth ticker, skip rotate + floating label, double-tap skip ripple, artwork breathing / pause shrink, episode-change crossfades, equalizer on rows | P0 transform, play/pause, scrubber, skip label; P1 breathing, equalizer, double-tap ripple |
| #6 Resume / played | Animated progress in rows (`TweenAnimationBuilder`), mark-played check draw + title fade, "Resumed at" snackbar | P0 |
| #7 Up next | Reorder lift/shadow + haptics, swipe-to-remove collapse, count badge bump | P0 reorder; P1 badge bump |
| #8 Downloads | Ring → check morph, failure shake, delete swipe collapse, storage bar tween | P0 ring/check; P1 shake |
| #9 Inbox | Elastic swipe actions, new-row highlight after refresh, "all caught up" mini burst | P0 swipe; P1 highlight; P2 burst |
| #10 Speed / skip silence / boost | Odometer value, springy preset chips, bolt pulse, "time saved" counter | P1 |
| #11 Sleep timer | Countdown ring (sweep in, drain, tertiary last 60s), audio volume fade-out | P0 volume fade + ring; P1 pulse |
| #12 Settings | Theme mode / wallpaper color change animated by `MaterialApp` (`themeAnimationDuration: Durations.medium4`), shared-axis sub-pages, "Reduce animations" switch | P0 |
| #13 Auto-download | Reuses #8 | n/a |
| #14 OPML | Determinate import progress, success check draw in the result dialog | P2 |
| #15 Timestamps / share | Tapped timestamp ripple → scrubber jump animation | P1 |
| #16 Chapters | Chapter ticks, chapter title switcher, list highlight move, haptic at boundaries | P1 |
| #17 Transcripts | Segment highlight crossfade, smooth auto-scroll, "Back to current" FAB scale-in | P1 |
| #18 Roadmap | n/a | n/a |
| #19 Sign-in / sync | Avatar crossfade, sync spin → `cloud_done` check, prompt card dismiss | P1 |

### 9.10 Posture and window-change motion (foldables)

- **Pane re-layout** (fold, unfold, entering or leaving tabletop/book): panes and shared elements animate from their old rects to their new ones, without rebuilding. Each animated element (Now Playing artwork, title block, controls block, list pane, detail pane) is placed via a `RectTween` driven by one controller per layout (`Durations.medium4`, `Easing.emphasized`), restarted when `FoldInfo` or the size class changes. Start the animation after the new metrics arrive (one frame later via `addPostFrameCallback`) to avoid tweening from a stale size.
- **Now Playing → tabletop:** the artwork shrinks and slides into the top pane while the controls rise into the bottom pane, staggered 50ms. The auto-expand (if collapsed) uses the 9.3 spring first, then the re-layout.
- **Detail pane appears (unfold/book):** it slides in 48dp from the hinge side + fades (shared axis X, `Durations.medium4`, `Easing.emphasizedDecelerate`). The list pane resizes with the rect tween. **Detail pane becomes a page (fold):** 200ms crossfade from the two-pane layout to the pushed detail page (no slide, the content is already in view).
- **Divider snap** (flat, divider snapped to the fold): the divider moves with `Motion.springSpatial`.
- No haptics. Reduced motion: every posture change is an instant re-layout with a 150ms crossfade.

## 10. Accessibility

- **Contrast:** text only uses on-roles that pair with its container (`onSurface` on `surface*`, `onPrimary` on `primary`, ...). M3 generated schemes meet 4.5:1 for these pairs; the high-contrast scheme (`contrastLevel: 1.0`) is used when the OS asks for it (`MaterialApp.highContrastTheme`). Text on artwork always sits on `PodColors.scrim`. Test both themes with the artwork scheme on very light and very dark covers.
- **Targets:** all interactive elements are ≥ 48×48dp (`materialTapTargetSize: padded`, `IconButton` minimum size 48). Small visuals (36dp chip) keep a 48dp hit area. Inline links inside running text (such as timestamps in show notes) are exempt, as WCAG 2.5.8 allows for inline targets, and are exposed to screen readers with a "Play from <time>" label.
- **Semantics:**
  - `EpisodeRow` uses `MergeSemantics` and a label like: "<title>. <podcast>. March 3. 52 minutes. 23 minutes left. Downloaded." Hint "Opens episode". `customSemanticsActions`: Play/Pause, Download/Remove download, Add to Up next, Mark played. These match the swipe actions.
  - Icon-only buttons have a `tooltip` (the tooltip doubles as the semantic label): "Skip back 10 seconds", "Skip forward 30 seconds", "Playback speed, 1.5 times", "Sleep timer, 14 minutes left", "Up next, 4 episodes".
  - The scrubber uses `semanticFormatterCallback` → "12 minutes 4 seconds of 52 minutes", and its value changes in 30s steps for assistive increase/decrease.
  - Play/Pause button: `Semantics(button: true, label: playing ? 'Pause' : 'Play')`, live region off (do not announce every position tick).
  - Section headers have `header: true`. Artwork inside labelled rows has `excludeSemantics: true`.
  - Mini-player: label "Now playing: <title>. Double tap to open player." with a custom action "Play/Pause".
- **Text scaling:** supported up to 200% (`MediaQuery.textScalerOf`). No fixed heights on text containers (rows and the mini-player use `minHeight`). Above 1.3× scale: the episode row puts its action buttons on a line of their own, cards show 1-line titles, and the Now Playing secondary row wraps to two lines. Never clamp the text scale.
- **Motion:** respect `MediaQuery.disableAnimationsOf` and the in-app "Reduce animations" switch (section 9.8): parallax, ambient loops, bursts and springs turn off. No auto-playing carousels and no marquees in any mode.
- **Focus and keyboard:** logical traversal order (app bar → content → mini-player → nav). Visible focus outlines come from M3 defaults. Shortcuts on desktop/web/ChromeOS: Space = play/pause, ←/→ = skip, Shift+N = next in queue.
- **Haptics:** as in the map in section 9.6. While scrubbing, only the start and chapter boundaries tick.

## 11. Screens

Mapped to the PM tickets (GitHub issues #2 to #17). Each screen lists layout, states and behavior.

| Surface | Section | Tickets |
|---|---|---|
| Welcome | 11.1 | #19 (optional sign-in), #14 (OPML entry) |
| Home / Discover, Top charts | 11.2 | #2 |
| Search | 11.3 | #2 |
| Podcast detail | 11.4 | #3, #4 |
| Episode detail (show notes, timestamps, chapters, transcript) | 11.5 | #15, #16, #17 |
| Now Playing + mini-player | 11.6 | #5, #6, #10, #11 |
| Up next (queue) | 11.7 | #7 |
| Inbox | 11.8 | #9 |
| Library: Shows / Downloads / History | 11.9 | #4, #8 |
| Settings (incl. auto-download, OPML, account) | 11.10 | #12, #13, #14 |
| Account and sign-in | 11.11 | #19 |

### 11.1 Welcome (first launch only, skippable)
```
┌───────────────────────────────┐
│                               │
│        [ Tide waveform ]      │  96dp logo in primaryContainer circle
│                               │
│   Every show,                 │  displaySmall w800
│   right where you left off.   │
│                               │
│   Follow podcasts, download   │  bodyLarge onSurfaceVariant
│   for offline, pick up on     │
│   any device.                 │
│                               │
│ ┌───────────────────────────┐ │
│ │ [G] Continue with Google  │ │  FilledButton, google_logo.png 20dp
│ └───────────────────────────┘ │
│        Not now                │  TextButton → Home
│  Import from another app (OPML)  TextButton → OPML import
└───────────────────────────────┘
```
- Shown once (flag in shared preferences). It never blocks: "Not now" goes straight to Home. Sign-in errors show a snackbar and stay on this screen.

### 11.2 Home / Discover (#2, #32)
```
┌───────────────────────────────┐
│ Discover                  (●) │  large top app bar (headlineMedium), collapses on scroll
│ ╭─────────────────────────╮   │
│ │ ⌕ Search podcasts       │   │  SearchBar; tapping it switches to the Search tab (focused)
│ ╰─────────────────────────╯   │
│ Your shows          See all › │  only if at least one show is followed (#32): horizontal
│ [card][card][card][card] →    │  PodcastCards (compact width, up to 12), See all → Library
│ ┌─────────────┐┌───┐┌─┐       │  FeaturedCarousel (7:2:1)
│ │  featured   ││   ││ │       │
│ └─────────────┘└───┘└─┘       │
│ Continue listening            │  only if something is in progress (#34): horizontal
│ [▣ Ep title  (▶)] [▣ ...  →   │  resume cards 280 wide, min 88 (art 56 + text + play)
│ Top charts          See all › │
│ [card][card][card][card] →    │  ranked PodcastCards, horizontal ListView
│ [All][News][Comedy][Tech]...  │  FilterChips by genre (horizontal); refilters the row below
│ Popular in Comedy   See all › │
│ [card][card][card] →          │
│ From your subscriptions       │  if signed in/subscribed: latest 3 EpisodeRows → "Inbox ›"
└───────────────────────────────┘
```
- **Your shows (#32):** plain horizontal scrolling row (not a second `CarouselView`), above Featured. Contains followed shows only, up to 12, ordered by the later of follow time and last listen time (newest first; ties by title). Hidden completely when no shows are followed (no header, placeholder, skeleton or extra spacing). Independent of charts: remains visible while charts load or fail. Tapping a show opens its detail inside the Home tab; **See all** switches to the Library tab. Row height scales with text size. Stays a single scrolling row below and above 600dp, with no auto-scrolling or entrance animation.
- **Continue listening (#34):** horizontal row of resume cards between Featured and Top charts, for episodes with a saved position of at least 5s that are not marked played; most recently listened first, at most 10. While Home is on screen the cards keep their places (progress, additions and removals still apply), so one never moves under a finger; the next visit re-sorts. The episode in the player keeps its card if rewound below 5s. Each card: artwork, episode title (2 lines at every text size), show name, time left and a progress bar (both omitted when the length is unknown), and a separate 48dp play/pause button. Play resumes from the saved position without leaving Home; tapping the rest of the card opens the episode inside the Home tab. Hidden completely when empty. Independent of charts: while they load or fail it follows Your shows. No "See all". Card height follows the text; width is capped to the screen.
- Data: iTunes top podcasts (overall + per genre). Skeleton: carousel block + 2 rows of card skeletons. Error: `ErrorState` replaces the sections that failed; the sections that loaded stay.
- **Top charts (See all):** `CustomScrollView` with genre `ChoiceChip`s pinned under the app bar; a list of ranked rows (rank `titleLarge` w800 primary · 64dp art · title/author · Subscribe `IconButton` `add`/`check`). On medium+ it becomes a 3 to 4 column ranked grid.

### 11.3 Search (#2)
```
┌───────────────────────────────┐
│ ╭─────────────────────────╮(●)│  SearchAnchor.bar, autofocus when entered from Home
│ │ ⌕ Search podcasts       │   │
│ ╰─────────────────────────╯   │
│ Recent                        │  history (max 10) when the query is empty
│ ⟲ hardcore history        ↖   │
│ ⟲ flutter                 ↖   │
│ Browse                        │
│ [News][Comedy][True crime]... │  Wrap of genre ActionChips → Top charts filtered
└───────────────────────────────┘
Results:
│ "serial"         [Podcasts|Episodes]  SegmentedButton
│ [card][card]                  │  grid (2 cols compact, maxCrossAxisExtent 180)
```
- Empty results: `EmptyState` with `search_off`: "No shows match 'xyz'". Offline: `ErrorState` (cloud_off).

### 11.4 Podcast detail (#3, #4)
```
┌───────────────────────────────┐
│ ←                     ⤴   ⋮   │  app bar transparent → surface when scrolled
│ ┌──────┐ Show Title That      │  160dp art (Hero), Radii.lg
│ │ art  │ Wraps Two Lines      │  headlineSmall
│ │      │ Author Name          │  titleMedium primary
│ └──────┘ Comedy · 312 eps     │  labelMedium onSurfaceVariant
│ [ + Subscribe ]  [▶ Latest]   │  FilledButton / FilledButton.tonal; Subscribed → Outlined ✓
│ Description of the show which │  bodyLarge, 3 lines + "More" TextButton (expands in place)
│ can be long…  More            │
│ ───────────────────────────── │
│ 312 episodes  ⌕  [Newest ▾] ⚙ │  ⌕ = search within this show (#3); sort; filter (Unplayed/Downloaded)
│ EpisodeRow (no art)           │
│ EpisodeRow                    │
└───────────────────────────────┘
```
- The header is a collapsing `SliverAppBar` (expandedHeight 320, pinned) with parallax and the Hero artwork target (section 9.2). The toolbar title fades in when collapsed.
- In-podcast episode search (#3): the ⌕ icon expands an inline `SearchBar` (pill, 48dp) above the list that filters titles and descriptions as you type (debounce 200ms) and shows "12 of 312 episodes".
- Header background: a vertical gradient from the artwork scheme's `primaryContainer` (top, 60% alpha) to `surface` at 280dp. No blur.
- The overflow menu (⋮) holds: Podcast settings (sheet: per-show auto-download, speed override, skip intro seconds, notifications), Mark all played, Share, Open website.
- Unsubscribing asks for confirmation (dialog "Unsubscribe from <show>? Downloads will be deleted." with Unsubscribe/Cancel).
- Loading: header renders immediately from the search/list data; the episode list shows 6 row skeletons. Feed error: inline error card with Retry.
- Expanded width: shown as the detail pane beside the list it came from.

### 11.5 Episode detail (#15, #16, #17)
```
┌───────────────────────────────┐
│ ←                    ⤴    ⋮   │
│ ┌────┐ Show name ›            │  96dp art, show name links to podcast detail
│ └────┘ MAR 3 · 52 MIN         │
│ Episode Title Full Text       │  headlineSmall
│ ( ▶ Play  52 min )  ⤓  ≡+  ✓  │  play chip (large, 48dp), download, queue, mark played
│ [Notes] [Chapters] [Transcript]  TabBar (only tabs with content)
│ Show notes as rich text.      │  bodyLarge, links in primary with underline;
│ 12:04 We talk about…          │  timestamps (mm:ss / h:mm:ss) become tappable chips-in-text
│ 34:10 Listener questions      │  → seek (and start playing this episode if needed)
└───────────────────────────────┘
```
- Show notes: render the HTML with a sanitizing renderer (headings, links, lists, paragraphs only, no remote images, max width `Sizes.maxContentWidth`). Links open in an in-app browser tab. Timestamps in text are detected and styled `primary` w600 with a `play_circle` 16dp prefix.
- **Chapters tab** (#16): a list where each row is chapter art (40dp, if any) · title · start time (tabular) · duration. The current chapter is highlighted like the now-playing row. Tap seeks.
- **Transcript tab** (#17): paragraphs with speaker labels (`labelLarge`, primary) and timestamps; while this episode plays, the current segment is highlighted (`secondaryContainer`) and auto-scrolls. Auto-scroll pauses when the user scrolls and a "Back to current" FAB appears. There is a search-in-transcript field at the top. Text uses `bodyLarge` at 1.5 line height.
- Share (⤴): opens the share sheet (8.10) with an optional timestamp.

### 11.6 Now Playing (#5, #6, #10, #11)
```
┌───────────────────────────────┐
│ ⌄       Playing from Inbox  ⋮ │  collapse, context label (labelMedium), overflow
│                               │
│   ┌───────────────────────┐   │  artwork, width = min(screen-48, 360), Radii.xl
│   │                       │   │  breathes 1.0↔1.015 while playing; springs to 0.92 on pause (9.4)
│   │        ARTWORK        │   │
│   │                       │   │
│   └───────────────────────┘   │
│   Chapter 3: The Deep Dive    │  current chapter (labelLarge primary), tap → chapters
│ Episode title, two lines max  │  headlineSmall; tap → Episode detail
│ Show name                     │  titleMedium primary; tap → Podcast detail
│                               │
│ ━━━━━━━━━━●───┃──────┃────    │  scrubber with chapter ticks
│ 12:04                -40:11   │
│                               │
│     ⟲10     (  ▶  )     30⟳   │  transport; play morphs circle ↔ rounded square
│                               │
│  1.5×    ☾ 14:59    ≡ 4    ⁝  │  Speed · Sleep · Up next · Chapters/Transcript
└───────────────────────────────┘
```
- Background: the artwork scheme. Gradient from `primaryContainer` at the top to `surfaceContainer` at 60% of the height. The whole panel uses `AppTheme.fromScheme(artScheme)`.
- Overflow: Share at current time, Go to podcast, Episode details, Mark played, Playback settings, Cast/Output device (system route picker).
- **Resume (#6):** reopening an episode shows a "Resumed at 12:04" snackbar with the action "Start over". A position is saved every 5s and on pause.
- **Skip silence (#10):** when on, the Speed button shows a `bolt` badge, and the speed sheet shows "Saved 3 min" (time saved by skipping silence) in `labelMedium` tertiary.
- **Sleep (#11):** when active, the icon is filled and shows the countdown. The last 10 seconds fade the volume, and the mini-player shows a small moon badge on the artwork.
- **Landscape compact:** a 2-column layout (art on the left 40%, controls on the right).
- **Large (≥1200):** the same content in a persistent 360dp side pane; the artwork shrinks to 280.
- Errors (stream failed): an inline `errorContainer` card replaces the scrubber: "Can't play this episode. Retry · Download".

### 11.7 Up next (#7)
Opened from Now Playing (full-screen route on compact, sheet on medium+ at 70% height) and from the Library header card.
```
┌───────────────────────────────┐
│ ✕  Up next            Clear   │  Clear (TextButton) → confirm dialog
│ NOW PLAYING                   │  labelMedium
│ ▣ Current episode   ▬▬▭  ⏸   │  highlighted row
│ NEXT · 4 EPISODES · 3 H 12 M  │  total remaining time
│ ≡ ▣ Episode A          ⋮      │  ReorderableListView; drag handle (drag_indicator)
│ ≡ ▣ Episode B          ⋮      │  swipe end-to-start = remove (Undo)
│ ─ Auto-play ────────── [on]   │  SwitchListTile: "Continue with latest from subscriptions"
└───────────────────────────────┘
```
- Empty state: `queue_music` icon, "Nothing up next", "Add episodes with ≡+ or swipe in Inbox", button "Go to Inbox".
- Reordering has semantics actions "Move up" / "Move down" / "Move to top".

### 11.8 Inbox (#9)
```
┌───────────────────────────────┐
│ Inbox                 ✓✓  (●) │  "Mark all as seen" action
│ [All][Unplayed][Downloaded]   │  FilterChips
│ TODAY                         │  sticky date headers (labelMedium)
│ • EpisodeRow (with art)       │  new dot, swipe right = add to Up next, left = archive
│ • EpisodeRow                  │
│ THIS WEEK                     │
│   EpisodeRow                  │
└───────────────────────────────┘
```
- New episodes from subscriptions, newest first. Archiving removes an item from the Inbox only (Undo).
- Empty with no subscriptions: `inbox` icon, "Your new episodes land here", button "Discover shows". Empty with subscriptions: "You're all caught up".

### 11.9 Library (#4, #8)
```
┌───────────────────────────────┐
│ Library                ⇅  (●) │  sort: Recently updated / A–Z / Recently played
│ ╭ Sync your library ──────╮   │  sign-in prompt card (signed out only, dismissible)
│ │ Sign in to back up and  │   │  surfaceContainerLow, Radii.lg
│ │ sync across devices.    │   │
│ │ [Sign in]     Not now   │   │
│ ╰─────────────────────────╯   │
│ ╭ ≡ Up next · 4 episodes  ›╮  │  ListTile card → Up next
│ ╰──────────────────────────╯  │
│ [ Shows | Downloads | History]│  TabBar (secondary tab style)
│ [art][art][art]               │  Shows: grid of PodcastCards (maxCrossAxisExtent 160);
│ [art][art][art]               │  unplayed count badge (Badge.count) top-right
└───────────────────────────────┘
```
- **Shows:** subscriptions grid. Long-press opens podcast actions. Empty: "No shows yet", button "Discover shows" and secondary "Import OPML".
- **Downloads (#8):** a storage summary row at the top ("1.2 GB · 18 episodes", `LinearProgressIndicator` of device space, "Manage" → Settings > Downloads). Below: active downloads (row with determinate progress and pause/cancel), then downloaded `EpisodeRow`s with art; swipe left to delete. Empty: `download` icon, "Episodes you download appear here."
- **History:** played episodes grouped by day, with "Clear history" in the overflow.
- The sign-in prompt shows at most once per 14 days after "Not now", and never after a sign-in.

### 11.10 Settings (#12, #13, #14)
A `ListView` of grouped sections. Each group has a header (`titleSmall` primary) and `ListTile`s inside a `Card` (`surfaceContainerLow`, `Radii.lg`, tiles separated by 2dp gaps).
```
┌───────────────────────────────┐
│ ←  Settings                   │
│ ╭─────────────────────────╮   │  Account card (see 11.11)
│ │ (A) Ada Lovelace        │   │
│ │     ada@gmail.com       │   │
│ │     ✓ Synced 2 min ago  │   │
│ ╰─────────────────────────╯   │
│ Appearance                    │
│  Theme    [System|Light|Dark] │  SegmentedButton
│  Use wallpaper colors   [on]  │  Android 12+ only
│ Playback                      │
│  Skip back          10 s  ›   │  radio sheet
│  Skip forward       30 s  ›   │
│  Default speed      1.0×  ›   │  speed sheet
│  Skip silence           [ ]   │
│  Continue playing (auto-play) │
│  Resume rewind       3 s  ›   │  rewinds a little when resuming after > 1 h
│ Downloads (#13)               │
│  Auto-download new episodes ›│  → sub-page: Off / Subscribed shows / Per show
│  Download on Wi-Fi only  [on] │
│  Keep latest           3 eps ›│
│  Delete played episodes  [on] │
│  Storage used       1.2 GB  › │
│ Library (#14)                 │
│  Import subscriptions (OPML)  │  system file picker → progress dialog → result snackbar
│  Export subscriptions (OPML)  │  system share/save
│ Notifications                 │
│  New episodes            [on] │
│ Accessibility                 │
│  Reduce animations       [ ] │  also on automatically when the OS asks
│  Haptic feedback         [on] │
│ About                         │
│  Version 2.0.0 · Licenses     │
└───────────────────────────────┘
```
- OPML import result: a summary dialog "Imported 24 shows · 2 couldn't be found" with "View" to list the failures.
- Medium+: Settings uses list-detail (categories on the left, the selected group on the right).

### 11.11 Account and sign-in
Sign-in is optional; everything works signed out (data stays local).
- **Signed out**, Settings account card: `account_circle` 48dp · "Sign in to sync" `titleMedium` · "Back up subscriptions and progress" `bodyMedium` · `FilledButton` "[G] Continue with Google".
- **Signed in**: 48dp `CircleAvatar` (Google photo, or the initial on `primaryContainer`) · display name `titleMedium` · email `bodyMedium` · sync status line (`labelMedium`):
  - `cloud_done` tertiary "Synced 2 min ago"
  - `sync` (rotating) onSurfaceVariant "Syncing…"
  - `cloud_off` onSurfaceVariant "Offline. Will sync when connected"
  - `error` error "Sync failed. Will try again"
  
  Tapping the card opens the Account page: the same header, "Sync now", "Sign out" (`OutlinedButton`, a confirm dialog says local downloads are kept), "Delete cloud data" (`TextButton` error color, with a confirm dialog; also signs out).
- The app bar avatar shows the user's photo (32dp) with a 10dp status dot at the bottom-right only for "Sync failed" (`error`).
- The Library prompt is described in 11.9. The Welcome screen is described in 11.1.
- Signing in always merges this device's library with the account, without asking. Only if the library was last synced with another account does a dialog ask first: Combine / Cancel (signs out).

## 12. Theme implementation (Dart)

Files go in `lib/core/theme/`. The code uses only current APIs: `surfaceContainer*` roles, `WidgetStateProperty`/`WidgetState`, `CardThemeData`, `DialogThemeData`, `TabBarThemeData`, `Color.withValues`, `DynamicSchemeVariant`, `PredictiveBackPageTransitionsBuilder`. Avoid deprecated APIs: `background`/`onBackground`/`surfaceVariant`, `MaterialStateProperty`, `withOpacity`, `ButtonBar`, `useMaterial3: false`.

### 12.1 `tokens.dart`
```dart
import 'package:flutter/physics.dart';

abstract final class Space {
  static const double xxs = 2, xs = 4, sm = 8, md = 12, lg = 16, xl = 24, xxl = 32, xxxl = 48;
}

abstract final class Radii {
  static const double xs = 4, sm = 8, md = 12, lg = 16, xl = 28, full = 999;
}

abstract final class Sizes {
  static const double minTouch = 48, artRow = 56, artCardCompact = 144, artCardMedium = 168,
      artDetail = 160, miniPlayer = 64, playButtonLarge = 88, navBar = 72, maxContentWidth = 840,
      playerPane = 360;
}

abstract final class Breakpoints {
  static const double medium = 600, expanded = 840, large = 1200;
}

abstract final class Motion {
  static final springSpatial =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 380, ratio: 0.8);
  static final springSpatialFast =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 800, ratio: 0.9);
  static final springBouncy =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 600, ratio: 0.55);
  static final springEffects =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 1600, ratio: 1.0);
}
```

### 12.2 `pod_colors.dart` (ThemeExtension for app-specific semantic colors)
```dart
import 'package:flutter/material.dart';

@immutable
class PodColors extends ThemeExtension<PodColors> {
  const PodColors({
    required this.played,
    required this.downloaded,
    required this.newEpisode,
    required this.progressTrack,
    required this.artworkPlaceholder,
    required this.scrim,
    required this.nowPlayingRow,
  });

  /// Text/icon color for played episodes.
  final Color played;
  /// Downloaded indicator.
  final Color downloaded;
  /// "New" dot in Inbox / episode lists.
  final Color newEpisode;
  /// Inactive track for progress bars (rows, mini-player).
  final Color progressTrack;
  /// Background behind loading/failed artwork; also skeletons.
  final Color artworkPlaceholder;
  /// Bottom-end color of the gradient behind text on artwork.
  final Color scrim;
  /// Highlight behind the currently playing row.
  final Color nowPlayingRow;

  factory PodColors.fromScheme(ColorScheme cs) => PodColors(
        played: cs.onSurfaceVariant,
        downloaded: cs.tertiary,
        newEpisode: cs.primary,
        progressTrack: cs.secondaryContainer,
        artworkPlaceholder: cs.surfaceContainerHighest,
        scrim: Colors.black.withValues(alpha: 0.72),
        nowPlayingRow: cs.secondaryContainer.withValues(alpha: 0.35),
      );

  @override
  PodColors copyWith({
    Color? played,
    Color? downloaded,
    Color? newEpisode,
    Color? progressTrack,
    Color? artworkPlaceholder,
    Color? scrim,
    Color? nowPlayingRow,
  }) =>
      PodColors(
        played: played ?? this.played,
        downloaded: downloaded ?? this.downloaded,
        newEpisode: newEpisode ?? this.newEpisode,
        progressTrack: progressTrack ?? this.progressTrack,
        artworkPlaceholder: artworkPlaceholder ?? this.artworkPlaceholder,
        scrim: scrim ?? this.scrim,
        nowPlayingRow: nowPlayingRow ?? this.nowPlayingRow,
      );

  @override
  PodColors lerp(ThemeExtension<PodColors>? other, double t) {
    if (other is! PodColors) return this;
    return PodColors(
      played: Color.lerp(played, other.played, t)!,
      downloaded: Color.lerp(downloaded, other.downloaded, t)!,
      newEpisode: Color.lerp(newEpisode, other.newEpisode, t)!,
      progressTrack: Color.lerp(progressTrack, other.progressTrack, t)!,
      artworkPlaceholder: Color.lerp(artworkPlaceholder, other.artworkPlaceholder, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
      nowPlayingRow: Color.lerp(nowPlayingRow, other.nowPlayingRow, t)!,
    );
  }
}

extension ThemeContextX on BuildContext {
  ThemeData get theme => Theme.of(this);
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get text => Theme.of(this).textTheme;
  PodColors get podColors => Theme.of(this).extension<PodColors>()!;
}
```

### 12.3 `typography.dart`
```dart
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

TextTheme buildTextTheme(TextTheme base) {
  final t = GoogleFonts.figtreeTextTheme(base);
  TextStyle? w(TextStyle? s, FontWeight weight, [double? ls]) =>
      s?.copyWith(fontWeight: weight, letterSpacing: ls ?? s.letterSpacing);
  return t.copyWith(
    displaySmall: w(t.displaySmall, FontWeight.w800, -0.5),
    headlineLarge: w(t.headlineLarge, FontWeight.w800, -0.5),
    headlineMedium: w(t.headlineMedium, FontWeight.w800, -0.25),
    headlineSmall: w(t.headlineSmall, FontWeight.w700, 0),
    titleLarge: w(t.titleLarge, FontWeight.w700, 0),
    titleMedium: w(t.titleMedium, FontWeight.w600),
    titleSmall: w(t.titleSmall, FontWeight.w600),
    labelLarge: w(t.labelLarge, FontWeight.w600),
    labelMedium: w(t.labelMedium, FontWeight.w600),
    labelSmall: w(t.labelSmall, FontWeight.w600),
  );
}

/// Use for elapsed/remaining times and durations.
const tabular = [FontFeature.tabularFigures()];
```
In `main()`: `GoogleFonts.config.allowRuntimeFetching = false;` and bundle `Figtree-*.ttf` (or the variable font) under `assets/google_fonts/` (declared in pubspec `assets`).

### 12.4 `app_theme.dart`
> Recent Flutter renamed some component theme data classes (`AppBarThemeData`, `InputDecorationThemeData`). If the analyzer on the pinned SDK doesn't know them, use `AppBarTheme` / `InputDecorationTheme`; the fields are the same.

```dart
import 'package:flutter/material.dart';
import 'pod_colors.dart';
import 'tokens.dart';
import 'typography.dart';

abstract final class AppTheme {
  /// Brand seed: Tide (blue).
  static const Color seed = Color(0xFF1E6FE8);

  static ColorScheme scheme(
    Brightness brightness, {
    Color? dynamicPrimary,
    bool highContrast = false,
  }) =>
      ColorScheme.fromSeed(
        seedColor: dynamicPrimary ?? seed,
        brightness: brightness,
        dynamicSchemeVariant: DynamicSchemeVariant.tonalSpot,
        contrastLevel: highContrast ? 1.0 : 0.0,
      );

  static ThemeData light({Color? dynamicPrimary, bool highContrast = false}) =>
      fromScheme(scheme(Brightness.light,
          dynamicPrimary: dynamicPrimary, highContrast: highContrast));

  static ThemeData dark({Color? dynamicPrimary, bool highContrast = false}) =>
      fromScheme(scheme(Brightness.dark,
          dynamicPrimary: dynamicPrimary, highContrast: highContrast));

  /// Builds the full theme from any scheme (brand, wallpaper or artwork).
  static ThemeData fromScheme(ColorScheme cs) {
    final base = ThemeData(colorScheme: cs);
    final text = buildTextTheme(base.textTheme);
    const pill = StadiumBorder();
    const buttonMin = Size(64, Sizes.minTouch);

    return base.copyWith(
      textTheme: text,
      scaffoldBackgroundColor: cs.surface,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashFactory: InkSparkle.splashFactory, // Android feel; falls back where unsupported
      extensions: [PodColors.fromScheme(cs)],
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.fuchsia: FadeForwardsPageTransitionsBuilder(),
      }),

      appBarTheme: AppBarThemeData(
        backgroundColor: cs.surface,
        foregroundColor: cs.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 3,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(color: cs.onSurface),
      ),

      cardTheme: CardThemeData(
        elevation: 0,
        color: cs.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      ),

      navigationBarTheme: NavigationBarThemeData(
        height: Sizes.navBar,
        elevation: 0,
        backgroundColor: cs.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        indicatorColor: cs.secondaryContainer,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return text.labelMedium?.copyWith(
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? cs.onSurface : cs.onSurfaceVariant,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
              size: 24,
              color: states.contains(WidgetState.selected)
                  ? cs.onSecondaryContainer
                  : cs.onSurfaceVariant,
            )),
      ),

      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: cs.surface,
        indicatorColor: cs.secondaryContainer,
        labelType: NavigationRailLabelType.all,
        selectedIconTheme: IconThemeData(color: cs.onSecondaryContainer),
        unselectedIconTheme: IconThemeData(color: cs.onSurfaceVariant),
        selectedLabelTextStyle: text.labelMedium?.copyWith(
            color: cs.onSurface, fontWeight: FontWeight.w700),
        unselectedLabelTextStyle:
            text.labelMedium?.copyWith(color: cs.onSurfaceVariant),
      ),

      searchBarTheme: SearchBarThemeData(
        elevation: const WidgetStatePropertyAll(0),
        backgroundColor: WidgetStatePropertyAll(cs.surfaceContainerHigh),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: const WidgetStatePropertyAll(pill),
        constraints: const BoxConstraints(minHeight: 56),
        padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: Space.lg)),
        textStyle: WidgetStatePropertyAll(
            text.bodyLarge?.copyWith(color: cs.onSurface)),
        hintStyle: WidgetStatePropertyAll(
            text.bodyLarge?.copyWith(color: cs.onSurfaceVariant)),
      ),

      searchViewTheme: SearchViewThemeData(
        backgroundColor: cs.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        dividerColor: cs.outlineVariant,
        headerTextStyle: text.bodyLarge?.copyWith(color: cs.onSurface),
        headerHintStyle: text.bodyLarge?.copyWith(color: cs.onSurfaceVariant),
      ),

      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg),
        minVerticalPadding: Space.md,
        iconColor: cs.onSurfaceVariant,
        titleTextStyle: text.titleMedium?.copyWith(color: cs.onSurface),
        subtitleTextStyle: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
            minimumSize: buttonMin, shape: pill, textStyle: text.labelLarge),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: buttonMin,
          shape: pill,
          textStyle: text.labelLarge,
          side: BorderSide(color: cs.outline),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
            minimumSize: buttonMin, shape: pill, textStyle: text.labelLarge),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
            minimumSize: const Size.square(Sizes.minTouch)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: cs.primaryContainer,
        foregroundColor: cs.onPrimaryContainer,
        elevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      ),

      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
        side: BorderSide(color: cs.outlineVariant),
        labelStyle: text.labelLarge,
        backgroundColor: cs.surface,
        selectedColor: cs.secondaryContainer,
        checkmarkColor: cs.onSecondaryContainer,
      ),

      tabBarTheme: TabBarThemeData(
        labelColor: cs.primary,
        unselectedLabelColor: cs.onSurfaceVariant,
        labelStyle: text.titleSmall,
        unselectedLabelStyle: text.titleSmall,
        indicatorColor: cs.primary,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: cs.outlineVariant,
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cs.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: cs.onSurfaceVariant,
        constraints: const BoxConstraints(maxWidth: 640),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.xl)),
        ),
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: cs.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.xl)),
        titleTextStyle: text.headlineSmall?.copyWith(color: cs.onSurface),
        contentTextStyle: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: cs.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(color: cs.onInverseSurface),
        actionTextColor: cs.inversePrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
      ),

      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: cs.primary,
        linearTrackColor: cs.secondaryContainer,
        circularTrackColor: cs.secondaryContainer,
        linearMinHeight: 4,
      ),

      sliderTheme: SliderThemeData(
        activeTrackColor: cs.primary,
        inactiveTrackColor: cs.secondaryContainer,
        thumbColor: cs.primary,
        valueIndicatorColor: cs.inverseSurface,
        valueIndicatorTextStyle:
            text.labelLarge?.copyWith(color: cs.onInverseSurface),
      ),

      switchTheme: SwitchThemeData(
        thumbIcon: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected)
                ? const Icon(Icons.check, size: 16)
                : null),
      ),

      badgeTheme: BadgeThemeData(
        backgroundColor: cs.primary,
        textColor: cs.onPrimary,
        textStyle: text.labelSmall,
      ),

      dividerTheme: DividerThemeData(color: cs.outlineVariant, thickness: 1, space: 1),

      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: cs.surfaceContainerHighest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.md),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
```
Notes:
- The Switch thumb icon in the code uses `Icons.check` because `ThemeData` must not depend on the icon package. Everywhere else, use `Symbols.*` (section 6).
- On the SDK in use, if the default `Slider`/`LinearProgressIndicator` are still the 2023 shapes, pass `year2023: false` on the Now Playing scrubber and the row progress bars to get the current M3 rounded track with a gap. Set it per widget, not in the theme.

### 12.5 App root with dynamic color (`lib/app.dart`)
```dart
DynamicColorBuilder(
  builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
    final useWallpaper = settings.useWallpaperColors && lightDynamic != null;
    // Regenerate from the wallpaper primary so all surfaceContainer* roles exist.
    final lightSeed = useWallpaper ? lightDynamic.primary : null;
    final darkSeed = useWallpaper ? darkDynamic?.primary : null;
    return MaterialApp.router(
      title: 'TanakaCast',
      debugShowCheckedModeBanner: false,
      themeMode: settings.themeMode, // ThemeMode.system by default
      theme: AppTheme.light(dynamicPrimary: lightSeed),
      darkTheme: AppTheme.dark(dynamicPrimary: darkSeed),
      highContrastTheme: AppTheme.light(dynamicPrimary: lightSeed, highContrast: true),
      highContrastDarkTheme: AppTheme.dark(dynamicPrimary: darkSeed, highContrast: true),
      routerConfig: router,
    );
  },
);
```
`settings.supportsWallpaperColors = lightDynamic != null` decides whether the Settings toggle is shown.

### 12.6 Artwork-derived theme (`artwork_theme.dart`)
```dart
import 'dart:collection';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'app_theme.dart';

/// Caches artwork-derived schemes (LRU, 32 entries).
class ArtworkSchemeCache {
  ArtworkSchemeCache._();
  static final instance = ArtworkSchemeCache._();
  final _cache = LinkedHashMap<String, ColorScheme>();

  Future<ColorScheme> resolve(String artworkUrl, Brightness brightness) async {
    final key = '$artworkUrl|${brightness.name}';
    final hit = _cache.remove(key);
    if (hit != null) return _cache[key] = hit; // move to most-recent
    // Small image is enough for quantization and much faster.
    final small = artworkUrl.replaceFirst(RegExp(r'\d+x\d+bb'), '100x100bb');
    final scheme = await ColorScheme.fromImageProvider(
      provider: CachedNetworkImageProvider(small),
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.content,
    );
    _cache[key] = scheme;
    if (_cache.length > 32) _cache.remove(_cache.keys.first);
    return scheme;
  }
}

/// Wraps the player UI; crossfades to the artwork's palette when it's ready.
class ArtworkTheme extends StatefulWidget {
  const ArtworkTheme({super.key, required this.artworkUrl, required this.child});
  final String? artworkUrl;
  final Widget child;
  @override
  State<ArtworkTheme> createState() => _ArtworkThemeState();
}

class _ArtworkThemeState extends State<ArtworkTheme> {
  ColorScheme? _scheme;
  String? _resolvedFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(ArtworkTheme old) {
    super.didUpdateWidget(old);
    if (old.artworkUrl != widget.artworkUrl) _resolve();
  }

  Future<void> _resolve() async {
    final url = widget.artworkUrl;
    final brightness = Theme.of(context).brightness;
    final key = '$url|$brightness';
    if (url == null || key == _resolvedFor) return;
    _resolvedFor = key;
    try {
      final s = await ArtworkSchemeCache.instance.resolve(url, brightness);
      if (mounted && _resolvedFor == key) setState(() => _scheme = s);
    } catch (_) {/* keep brand scheme */}
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final scheme = _scheme;
    final data = (scheme == null || scheme.brightness != base.brightness)
        ? base
        : AppTheme.fromScheme(scheme);
    return AnimatedTheme(
      data: data,
      duration: Durations.long2,
      curve: Easing.standard,
      child: widget.child,
    );
  }
}
```
Wrap the mini-player, the Now Playing panel and the Episode detail header in `ArtworkTheme`. Do **not** wrap list screens.

## 13. Dependencies and checklist

| Package | Why |
|---|---|
| `google_fonts` | Figtree (bundled, runtime fetching off) |
| `dynamic_color` | Wallpaper colors (Android 12+), opt-in |
| `material_symbols_icons` | Material Symbols Rounded with fill axis |
| `animations` | `FadeThroughTransition`, `SharedAxisTransition`, `OpenContainer` |
| `flutter_animate` | Staggered list entrances and empty-state effects only (reasons in section 9) |
| `cached_network_image` | Artwork caching + `CachedNetworkImageProvider` for artwork schemes |
| `flutter_html` *or* `html` + own renderer | Sanitized show notes (engineering's choice, as long as only the allowed tags are rendered) |
Not needed: `palette_generator` (replaced by `ColorScheme.fromImageProvider`), `shimmer` (own `Skeleton`), `carousel_slider` (replaced by `CarouselView`), `modal_progress_hud` (no blocking spinners), `animated_text_kit` and the marquee widget (removed).

Engineering checklist:
- [ ] `lib/core/theme/{tokens,pod_colors,typography,app_theme,artwork_theme}.dart` as in section 12
- [ ] No `Colors.*` literals in `lib/ui/` except `Colors.transparent` and the scrim (lint by grep in CI)
- [ ] Light, dark, high-contrast and 200% text scale checked on every screen (golden tests for `EpisodeRow`, `PodcastCard`, `MiniPlayer`, Now Playing)
- [ ] Every icon-only button has a tooltip; `EpisodeRow` has custom semantics actions
- [ ] Reduced motion path verified (section 9.8)
- [ ] Compact / medium / expanded / large layouts verified (section 7)
- [ ] Foldables: tabletop, book, flat-unfolded and cover-screen layouts verified, with route, scroll and playback preserved across fold/unfold (section 7.1)

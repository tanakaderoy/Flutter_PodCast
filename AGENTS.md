# AGENTS.md

Rules for anyone, human or AI agent, working on a ticket in this repo. Read this before you write code.

## Before you start

- **Pick a ticket from the roadmap** ([#18](https://github.com/tanakaderoy/Flutter_PodCast/issues/18)). Implement one ticket per PR, and nothing outside its scope.
- **Check that nobody else is on it.** Look at the open PRs and the issue's assignee. If the ticket overlaps an open PR (same screens, same tables), stop and ask in the issue.
- **Read the docs that apply:**
  - [`docs/architecture/ARCHITECTURE.md`](docs/architecture/ARCHITECTURE.md): stack, layers, decisions
  - [`docs/design/DESIGN_SYSTEM.md`](docs/design/DESIGN_SYSTEM.md): tokens, components, motion, adaptive layouts, accessibility
  - [`docs/product/ROADMAP.md`](docs/product/ROADMAP.md): scope and priorities
  - [`docs/ci/CI.md`](docs/ci/CI.md): what CI checks

## Branches and PRs

- **Base branch:** branch from `dev` and target it. `main` only takes releases.
- **Branch name:** `feature/<issue>-<short-name>` (for example `feature/14-opml`). Fixes: `fix/<short-name>`.
- **PR title:** gitmoji + summary + ticket, for example `✨ OPML import and export (#14)`.
- **PR body:** fill in the template. Include `Closes #<issue>`, how to test it on the preview APK, and any deviation from the ticket.
- **Keep PRs small and reviewable.** Rebase or merge the base branch in when it moves; resolve conflicts by keeping both sides' intent.
- **Never force-push** a shared branch, and never push to `main` or `dev` directly.
- **Releases:** the maintainer merges `dev` into `main` with a merge commit (not a squash), which publishes a release.

## Commits

- **[Gitmoji](https://gitmoji.dev) messages:** `✨ Add OPML export`, `🐛 Fix resume position`, `♻️ Extract feed cache`, `✅ Add queue tests`, `🗃️ Add downloads table`, `💄 Polish episode row`, `♿️ Label skip buttons`, `📝 Document sync`, `⬆️ Bump just_audio`, `👷 Cache Gradle`.
- **Small commits that each pass CI.** Commit and push often.

## Code rules

- **Material import:** `import 'package:material_ui/material_ui.dart';`, never `package:flutter/material.dart` (deprecated).
- **No code generation:** no `build_runner`, freezed, json_serializable, riverpod_generator or drift. Models and providers are hand-written. The only generated code is `gen_l10n`, which is never committed.
- **State:** Riverpod 3 with hand-written providers. Routing: go_router.
- **Pure-Dart logic goes in `packages/podcast_core`:** parsing, models, network clients. It must not import Flutter or contain user-facing strings.
- **Errors:** repositories return `Result<T>` for expected failures (network, parse) and don't throw across the boundary. Failures map to text only in `lib/core/l10n/`.
- **Networking:** use the shared, size-capped `http.Client`. Use https only, and never enable cleartext traffic.
- **Database:** sqflite with hand-written SQL.
  - Each schema change bumps `kSchemaVersion` in `lib/core/database/migrations.dart` and adds a migration step. Never edit an existing step.
  - Only one open PR should change the schema at a time. If another PR already bumps it, say so in your PR and expect to renumber.
- **Dependencies:** add one only when it's clearly needed and well maintained. Justify it in the PR body. Commit the updated `pubspec.lock`.
- **Secrets:** never commit keys, keystores, `google-services.json` changes, `.env` files or tokens. Firebase and signing config change only through the maintainer.

## Strings and accessibility

- **Every user-facing string goes in `lib/l10n/app_en.arb`** with an `@key` description, and is used through `context.l10n`. `test/l10n/no_bare_strings_test.dart` fails on bare literals in `Text(...)`.
- **Follow the design system:** theme tokens (`Space`, `Radii`, `Sizes`, colors from the theme), not hard-coded values.
  - Tap targets are at least 48dp.
  - Icon buttons have tooltips or semantic labels.
  - Honour reduced motion.
  - Check dark mode, and widths below and above 600dp.

## Tests and CI

- **CI is the gate:** `.github/workflows/ci.yml` must be green. A PR from this repo gets a bot comment with a signed preview APK.
- **What CI runs:**
  ```sh
  git ls-files -z -- '*.dart' | xargs -0 dart format --output=none --set-exit-if-changed
  flutter analyze
  flutter test
  (cd packages/podcast_core && dart analyze --fatal-infos && dart test)
  ```
  Run them locally before pushing.
- **Analyze fails on any issue, including `info` lints** (for example `unnecessary_import`, `prefer_initializing_formals`, `cancel_subscriptions`). A clean `flutter analyze` prints `No issues found!`.
- **Theme shortcuts** like `context.text` and `context.colors` come from `lib/core/theme/pod_colors.dart` (spacing tokens from `tokens.dart`) and need that import. `context.l10n` comes from `lib/core/l10n/l10n.dart`.
- **Add tests with the change:**
  - unit tests for logic (pure-Dart tests in `packages/podcast_core/test`)
  - widget tests for UI states (use `test/helpers/` for fakes, `pumpApp` and a test database)
  - a regression test for every bug fix
- **Don't weaken or delete existing tests** to make CI pass. Fix the cause, or explain in the PR why a test was wrong.

## Areas that need coordination

These files are shared by many tickets. Keep changes there minimal and mention them in the PR body:

- `lib/features/player/` (audio handler, mini player, Now Playing)
- `lib/app/app_shell.dart` and `lib/app/router.dart`
- `lib/core/database/migrations.dart`
- `.github/workflows/`, `android/` and `ios/` build files

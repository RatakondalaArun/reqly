# Reqly

A lightweight, local-first REST API client in Flutter for macOS, Windows and Linux. Quick Request (⌘N, paste a
URL or `curl`, send) comes first. No account, no cloud, no telemetry.

## Layout

Dart pub workspace, three packages:

- `packages/reqly_core`: pure Dart, no Flutter. Models, variables, HTTP executor, cURL, Postman, OpenAPI and Reqly
  import/export, code generation, diff, chaining. Keep it free of `package:flutter`.
- `packages/reqly_ui`: the design system. Tokens (`RqColors`, `RqSpace`, `RqFonts`, `RqMotion`), theme and every
  custom widget (`Rq*`). `example/` is a widget gallery (`make gallery`).
- `apps/reqly_app`: the desktop app. Riverpod 3 notifiers (no codegen), GoRouter, Drift (schema v3,
  `lib/data/db/database.dart`). `lib/features/<feature>/` for screens, `lib/state/` for providers and tabs,
  `lib/data/` for repositories, secrets and settings.

Docs: `docs/ARCHITECTURE.md`, `docs/PROGRESS.md` (checklist), `docs/ERRORS.md` (error message rules),
`docs/RELEASING.md`, `design/README.md` (tokens, logo).

## Commands

Flutter is pinned by FVM (`.fvmrc`): use `.fvm/flutter_sdk/bin/flutter` and `.fvm/flutter_sdk/bin/dart`, or the
Makefile.

- `make check`: format check, analyze, and the core, ui and app tests. Run it before saying work is done.
- `make format`, `make analyze`, `make test-core|test-ui|test-app`.
- `make gen` after changing Drift tables.
- `make run` (`DEVICE=macos|windows|linux`), `make build`, `make dmg`.
- `make integration`, `make perf`, `make bench`: real app, slower, not part of `make check`.
- `make screenshots`: redraws `docs/screenshots/` from `apps/reqly_app/screenshots/screenshots_test.dart`.
- `python3 design/logo/generate.py --assets`: redraws every app icon from the logo source.

## Conventions

- Strict analyzer and lints (`analysis_options.yaml`), page width 120. Fix import order with
  `dart fix --apply --code=directives_ordering`.
- Import `package:material_ui/material_ui.dart` for Material widgets.
- New custom UI goes in `packages/reqly_ui` as an exported `Rq*` widget with a test, not in the app.
- Shortcut labels are written with `⌘` and passed through `keys()` (`lib/features/shell/shortcut_map.dart`), which
  shows `Ctrl+` off macOS.
- Interactive widgets need a semantics label and a visible focus ring (`RqFocusRing`); respect
  `RqMotion.reduced`.
- User-facing error text follows `docs/ERRORS.md`: what happened, then what to do.
- App tests use `test/helpers.dart`: `memoryDb()`, `FakeExecutor`, `testContainer`, `db0` for database calls
  inside widget tests, and `settle` instead of `pumpAndSettle`.
- Update `docs/PROGRESS.md`, `README.md` and `docs/ARCHITECTURE.md` when a feature changes. Only claim what works.
- Add a line under Unreleased in `CHANGELOG.md` for every change a user would notice, then `make changelog`
  (the app bundles a copy; a test checks they match). The version lives in pubspec and `lib/app_version.dart`.

## Security rules

- Secret variable values live in the OS keychain (`lib/data/secrets/`), never in SQLite, logs or exports by
  default. Mask them in the UI.
- Never run imported scripts, never send imported requests automatically, never execute Postman JavaScript.
- Imports are size and depth limited; OpenAPI remote `$ref`s are never fetched.
- Requests have timeouts; disabling SSL verification shows a clear warning.

## Working with the owner

- Plan and prototype before building a feature, and get the plan approved.
- Commit only when asked.
- Windows and Linux builds and installers come from GitHub Actions (`.github/workflows/`). Do not start Docker or
  OrbStack locally.
- On this Mac an accessibility client keeps semantics on, which slows perf runs; compare memory with `footprint`,
  not RSS.

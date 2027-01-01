# Architecture

Reqly is a Dart pub workspace with one app and three packages. Dependencies point one way:

```
apps/reqly_app  ──▶  packages/reqly_core   (pure Dart: models, variables, HTTP, import/export)
                └─▶  packages/reqly_ui     (Flutter only: tokens, theme, widgets)
packages/reqly_ui/example                  (gallery app for reqly_ui)
```

`reqly_core` and `reqly_ui` never import each other or the app.

## reqly_core

| Area | Files | Notes |
| --- | --- | --- |
| Models | `src/model/` | `RequestSpec` describes every request (quick, saved, imported). Body and auth are sealed classes. `Variable.toJson` leaves out secret values unless asked. |
| Variables | `src/variables/variable_resolver.dart` | `VariableScopeChain` resolves `{{name}}` with precedence Local > Environment > Collection > Global. Values are not resolved again, and unknown names stay as written and are reported. Dynamic values: `$uuid`, `$timestamp`, `$isoTimestamp`, `$randomInt`. |
| Request building | `src/http/request_builder.dart` | Pure. Turns a spec into a `ResolvedRequest`: substitutes variables, encodes query and body, applies auth (an explicit header wins, with a warning), and adds a default `Content-Type`. |
| URL/params sync | `src/http/url_query.dart` | Works on raw text, so `{{vars}}` and `%XX` escapes survive. |
| Execution | `src/http/io_request_executor.dart` | `dart:io` `HttpClient`. |

`IoRequestExecutor` works as follows:

- It follows redirects itself and records each hop. A 303, or a 301/302 after a POST, switches the method to GET. `Authorization` and `Cookie` are dropped when a redirect goes to another origin.
- It decodes gzip and deflate itself, so it reports both wire size and decoded size.
- Response bodies stay in memory up to 20 MB, then spill to a temp file. Above 500 MB the request stops with `tooLarge`.
- A timeout and a cancel token apply to the whole exchange.
- Failures come back as typed `ExecutionError`s, not exceptions.
- Only HTTP/1.1 is supported, and there is no DNS or TLS phase timing.

cURL import and export live in `src/import_export/curl/`:

- The tokenizer handles bash/zsh quoting, `$'..'`, and `\` or `^` continuations.
- The importer maps flags to the spec and reports what it skipped as `CompatIssue`s.
- The exporter writes POSIX-quoted, multi-line commands.

Collection import and export live next to it:

| Files | Notes |
| --- | --- |
| `bundle.dart` | `Bundle`: folders, requests, environments, globals and the `CompatIssue` report. Core types only. `ImportLimits` (20 MB, 10,000 requests, depth 32). |
| `detect.dart` | `importText(text)` detects the format from content and parses; JSON or YAML (`yaml` package). |
| `postman/` | Collection v2.0/v2.1 and environment importers and exporters. Request scripts are kept in `RequestSpec.extras['postmanEvents']` and never run. |
| `openapi/openapi_importer.dart` | OpenAPI 3.x: folders by tag or path, servers become environments, local `$ref` with a cycle guard, no remote fetch. |
| `reqly/reqly_format.dart` | `.reqly.json` v1, lossless; new ids on import. |
| `curl/secret_fields.dart` | Finds a credential in a pasted JSON body and moves it to a secret variable. |

Every exporter leaves secret values out unless `includeSecrets` is set. Fixtures are in `test/fixtures/`.

Phase 6 additions:

| Files | Notes |
| --- | --- |
| `src/chaining/json_path.dart` | `JsonPathLite`: `$`, `.key`, `['key']`, `[0]`. Wildcards and filters are refused. |
| `src/chaining/extractor.dart` | `Extractor` rules on `RequestSpec.extractors` (JSON body, header, status, regex → variable, environment or globals, secret flag). `Extractors.apply` is pure. |
| `src/codegen/code_generator.dart` | `CodeGenerator.resolve` masks every secret (request-local too) with `SecretPlaceholders`; `generate` writes cURL, fetch, Python `requests` or Go, turning placeholders into environment lookups. |
| `src/diff/line_diff.dart` | Myers line diff with prefix and suffix trimming, hunks with folds, 50,000-line and edit limits; `canonicalJson`, `diffHeaders`. |
| `src/model/proxy_settings.dart` | `ProxyConfig`: none, system (`HTTPS_PROXY`, `HTTP_PROXY`, `NO_PROXY`) or manual with bypass and Basic credentials. The executor keeps one client per TLS and proxy setting and records `ResponseData.proxy`. |

Tests in `test/` run the real executor against an in-process `HttpServer`, so they need no network.

## reqly_ui

- **Tokens:** `RqColors` (dark and light, as a `ThemeExtension`), `RqText`, `RqSpace`, `RqRadius`, `RqSize`. The values are listed in `design/README.md`.
- **Theme:** `RqTheme.build(brightness)` returns the Material 3 `ThemeData` with both extensions attached.
- **Widgets:**
  - Controls and labels: `RqButton`, `RqIconButton`, `RqSegmented`, `RqUnderlineTabs`, `RqTextField`, `RqVariableController` (colours `{{vars}}`, with unknown names in red).
  - Editors and layout: `RqKeyValueEditor`, `RqTabStrip`, `RqSplitPane` (resize with drag or the keyboard).
  - Overlays: `RqCommandPalette`, `RqToaster`, `RqDialog`.
  - Data display: `RqCodeView` (virtualized, highlighted), `RqTreeRow`, `RqMethodBadge`, `RqStatusBadge`, `RqBanner`, `RqEmptyState`, `RqDiffView` (virtualized unified diff), `RqStatBar` (run summary).
  - Phase 6: `RqFuzzy` and ranked, sectioned palette results; `RqShortcutSheet`; `RqHotkeyRecorder`; `RqCompatReport` and `RqFileDropZone` (Phase 5).
- `RqDialog` takes its `width` as the maximum width; Material 3 alone would cap it at 560.
- **Fonts:** Inter and JetBrains Mono are bundled at weights 400, 500 and 600, under the SIL OFL (licences in `fonts/`).

`RqToaster` sits above the Navigator, so it brings its own `Overlay` for its tooltips.

## reqly_app

```
lib/
  main.dart            draws the launch screen at once (ReqlyBoot), then runs start-up behind it
  boot.dart            startApp: opens the DB, loads theme, active project and environment, secrets, then tabs;
                       ReqlyBoot: RqSplash while it runs (logo after 400 ms, status after 1.5 s, skip the
                       keychain after 4 s), an error screen if it fails, then the app
  platform/            macOS title bar (window_manager): hidden native bar, full-screen inset; Open/Save dialogs
                       (file_selector) behind `FileAccess`; global shortcut (hotkey_manager) behind `HotkeyService`
  app.dart             MaterialApp.router; routes are screens (/, /environments, /settings, /runner); tabs are state;
                       keeps the global shortcut in step with Settings
  data/db/             Drift schema v3 (9 tables, v1→v2→v3 migrations), generated database.g.dart
  data/secrets/        SecretStore (in-memory cache, change notifier) over the keychain or memory
  data/body_files.dart BodyFiles: deletes response bodies kept on disk once no tab, Compare buffer or runner row
                       holds them; all on quit; files over a day old at launch
  platform/bench.dart  REQLY_BENCH=1 mode for tool/bench.dart: own database, memory secrets, prints timings
  data/settings/       AppPrefs: request defaults, proxy, global shortcut; stored as JSON under `prefs`
  data/changelog.dart  parses the bundled CHANGELOG.md (assets/) into RqChangelogRelease values
  app_version.dart     appVersion and appBuild, kept equal to pubspec.yaml by a test
  data/repositories/   Settings, Project, Workspace (folders, requests, order, duplicate, move, tags), History, Tabs,
                       Environment (environments, variables of every scope, folder auth), Transfer (import a
                       Bundle in one transaction; build bundles for export)
  state/               Riverpod providers (active project and environment, variable chain, tag filter,
                       window layout in layout_controller.dart); TabsController (tabs, edits, send,
                       history; detach/reattach/sync when saved requests change outside their tab)
  features/
    shell/             workspace page: title bar, shortcuts, resizable sidebar, tab strip, split, status bar
    request/           URL bar (cURL paste, autocomplete, hover), tag row, params/headers/body/auth/vars/settings
                       editors, save dialog
    environments/      title bar switcher, Environments screen, keychain banner
    variables/         variables editor (table and bulk), folder settings dialog, autocomplete and hover helpers;
                       VariableActions writes a value edited in a variable card to its scope (secrets to the
                       keychain), and lists where an undefined one can be added
    response/          status, timing, size, body (pretty/raw, wrap), headers, cookies, timeline
    sidebar/           project switcher and manage dialog; collections tree (menus, inline rename, drag and
                       drop, ⌥↑/⌥↓, tag filter); history list; search (sidebar_search.dart: query, word
                       matching, focus nodes shared with ⌘F)
    workspace/         actions shared by tree, menus and palette; folder picker; Move dialog
    import_export/     Import dialog (cURL and File tabs, preview, report, target project), Export dialog
    palette/           command palette: search index over every project, favourites, open tabs, history, commands
    settings/          theme, request defaults, TLS, proxy, global shortcut, shortcut sheet; About (version,
                       changelog, What's new dialog, one-time update toast)
    chaining/          Extract tab; ExtractionService writes results through EnvironmentRepository (secrets to the
                       keychain) and undoes them; the toast
    codegen/           Generate code dialog; Copy as cURL uses the same generator
    compare/           Compare dialog over the tab's last 5 responses (at most 32 MB in memory, newest always
                       kept); diffs over 200 KB use an isolate
    runner/            RunnerController (one per folder or project, kept until quit) and the Runner screen. Each
                       request is built with a chain read fresh from the database plus a run overlay of extracted
                       values; nothing goes to history. Bodies are kept for the last 200 rows and failed rows
```

### Performance

- The collections tree flattens to a list of entries and builds rows lazily (`ListView.builder`). Screen reader
  positions ("3 of 5") are worked out only when the semantics tree is on.
- `prepareBody` (response view) decodes, pretty-prints and indexes bodies over 256 KB in a background isolate.
  `RqCodeDocument` keeps line starts and fold ends in typed arrays. The view draws only the visible lines.
- Frame and start-up numbers: `make perf`, `make bench`. The latest are in `PROGRESS.md`.

### Accessibility

- Focusable custom controls draw `RqFocusRing`.
- The workspace has five `FocusRegion`s (title bar, sidebar, tabs, request, response). Each is a
  `FocusTraversalGroup`, and F6 and Shift+F6 move between them (`features/shell/focus_regions.dart`).
- Switches are `RqSwitch`, which needs a label.
- `RqMotion` durations are zero when the OS asks for reduced motion.
- Shortcut labels go through `keys()`, which shows Ctrl, Shift and Alt on Windows and Linux.

### Platforms and releases

- On macOS the title bar is drawn by Reqly. On Windows and Linux the system title bar stays, with the toolbar
  under it.
- The binary is `reqly` on Windows and Linux.
- `ci.yml` runs `make check` once. Then it does a release build and the integration flows on macOS, Windows and
  Linux.
- `release.yml` builds the installers from `packaging/` and publishes them on a `v*` tag. See `RELEASING.md`.

### Ordering

Folders and requests have a `sort_key` string. New keys come from `SortKeys.between` (reqly_core), which always
finds a key between two others, so a move rewrites one row. Rows from schema v1 all have `'m'`; the first move in
such a list re-spreads that list's keys once.

### Tags

`RequestSpec.tags` is the source; every save copies it into `request_tags` (lower-case, 1–24 of `a-z 0-9 - _`), so
the sidebar filter and tag counts are indexed queries.

### Variables and secrets

`variableChainProvider(collectionId)` builds the chain for a request: the active environment, then each folder from
the request's own folder up to the top, then the project's globals. `RequestBuilder` puts the request's own
variables in front. Within one kind, scopes keep their order, so the nearest folder wins.

Secret values never go into SQLite. `variables.value` is `NULL` for a secret, and request-local secret values are
taken out of `spec_json` and `open_tabs.spec_json` before writing. Values live in the OS keychain as one item
(`reqly/secrets`) holding a JSON map keyed `reqly/var/<variableId>`, `reqly/req/<requestId>` and
`reqly/tab/<tabId>`. `SecretStore` reads it once at launch and keeps it in memory, so building a request never waits
on the keychain. If the keychain cannot be read, the store is not `ready`: nothing is written or deleted, a banner
offers Retry, and sends warn about secrets that have no value.

### Send pipeline

`TabsController.send(tabId)` does the following, in order:

1. Finds the inherited folder auth.
2. Runs `RequestBuilder.resolve`. If the URL is invalid, the tab shows the error and nothing is sent.
3. Marks the tab as running, with a cancel token.
4. Calls `RequestExecutor.execute`.
5. Stores the outcome on the tab.
6. Writes a history row, unless the user cancelled.

Widgets never do I/O.

### Storage

SQLite via Drift. Foreign keys are on, and folders cascade on delete.

- **Saved requests:** each request's full config is a JSON column (`spec_json`). The other columns are copies used for listing.
- **History:** stores the spec as written, with `{{vars}}` and without request-local secret values. It keeps the newest 1,000 entries.
- **Open tabs:** saved 400 ms after each change and again on quit, then restored at launch.
- **Theme:** stored as `app_settings.theme_mode` (`light`, `dark` or `auto`). The default is auto, which follows the OS.

### Quick Request flow

- ⌘N / Ctrl+N (also ⌘T) opens a quick tab and focuses the URL field.
- Pasting text that starts with `curl` into the URL field fills the whole tab. The app re-reads the clipboard, because a single-line field drops newlines. A toast offers **Undo** and **Save**.
- ⌘K / Ctrl+K opens the command palette:
  - Pasting a cURL command into it closes the palette and opens a new filled tab.
  - Typing a command shows a "Create request from this cURL command" row.
- ⌘S saves the tab. For a quick tab it opens the save dialog (name, plus a folder or a new folder). The request then appears in the sidebar tree. For a saved tab it updates the request in place.

### Security

These rules are already in place:

- Nothing imported is executed. A cURL paste only fills fields; it never sends. Postman scripts are stored as text
  and shown read-only.
- Imports are parsed in an isolate and limited by size, request count and depth. Remote `$ref`s are not fetched.
- Exports leave secret values out by default; including them asks for confirmation.
- TLS verification is on by default. Turning it off, per request, shows a warning banner on that request.
- Redirects to another origin drop credentials.
- History never stores environment secrets, because they are not in the spec.
- Secret values are kept in the OS keychain only and are never logged.
- There is no logging of request or response content.

## Commands

From the repo root (Flutter is pinned by `.fvmrc`):

```sh
.fvm/flutter_sdk/bin/flutter pub get
.fvm/flutter_sdk/bin/dart format .                     # 120-column width, from analysis_options.yaml
.fvm/flutter_sdk/bin/flutter analyze
(cd packages/reqly_core && ../../.fvm/flutter_sdk/bin/dart test)
(cd packages/reqly_ui && ../../.fvm/flutter_sdk/bin/flutter test)
(cd apps/reqly_app && ../../.fvm/flutter_sdk/bin/flutter test)
(cd apps/reqly_app && ../../.fvm/flutter_sdk/bin/dart run build_runner build)   # after schema changes
(cd apps/reqly_app && ../../.fvm/flutter_sdk/bin/flutter run -d macos)
(cd apps/reqly_app && ../../.fvm/flutter_sdk/bin/flutter test integration_test/flows_test.dart -d macos)
```

Or `make check`, `make integration`, `make perf`, `make bench`, `make dmg`.

# Progress

Updated 2027-01-01. A box is ticked only when the feature works in the app and has a test, or was checked by hand
as noted.

## Phase 1: Foundation

- [x] Git repo, pub workspace, `.fvmrc` (Flutter 3.50.3), shared lints, 120-column formatter
- [x] `reqly_ui`: tokens (dark and light), theme, widgets, bundled fonts, gallery app (`packages/reqly_ui/example`)
- [x] `reqly_core`: request, body, auth, settings, variable and response models with JSON round-trip
- [x] Drift schema v1 (8 tables, 2 indexes, foreign keys on), schema test
- [x] Riverpod providers, GoRouter (`/`, `/settings`)
- [x] 3-panel layout: sidebar, request and response. Resizable split.
- [x] Sidebar: drag its edge to resize (200 to 480 px, double-click resets), ⌘B or the title bar button hides
  it, dragging it to the window edge hides it; names use the full row width and show in full on hover
- [x] Response on the right or at the bottom (title bar toggle, ⇧⌘L, palette); stacks when the request area is
  under 720 px. Sidebar width, visibility and response position are remembered (`window_layout`)
- [x] Light / Dark / Auto theme selector (title bar, settings, palette), stored in `app_settings`
- [x] macOS: app bar drawn in the window's title bar (`window_manager`, hidden title bar, traffic lights kept,
  drag and double-click to zoom on empty areas, no inset in full screen)
- [x] macOS release build: launches and creates its database

## Phase 2: Quick Request MVP

- [x] Method selector, URL field with `{{var}}` highlighting, params kept in step with the URL
- [x] Path variables: `:id` and `{id}` path segments get a value table under Params, are highlighted in the URL,
  encoded on send, and come in from cURL
- [x] Headers editor; bodies: none, JSON (with Format), text, XML, form URL-encoded, multipart (`@path` files)
- [x] Auth: inherit, none, Basic, Bearer, API key (header or query)
- [x] Per-request settings: timeout, follow redirects, TLS verification (with a warning banner when off)
- [x] `IoRequestExecutor`: redirects, gzip/deflate, temp-file spill, size limit, timeout, cancel, typed errors
- [x] Response viewer: status, time, size, Pretty/Raw, wrap, copy, headers, cookies, timeline with redirect hops
- [x] JSON response folding: gutter arrows per `{}` / `[]` block, Fold all / Unfold all
- [x] Error states with a hint and Try again
- [x] History (written on every send, newest 1,000 kept, grouped by day, opens in a new tab, clear with confirm)
- [x] Tabs restored at launch, unsaved-changes dot, ⌘W close, Ctrl+Tab / ⌘⇧] to switch
- [x] ⌘N new quick tab; pasting cURL into the URL field fills every field, with Undo and Save
- [x] ⌘K command palette: commands, saved requests, theme; pasting cURL creates a new request
- [x] Save dialog (name, folder or new folder); saved requests appear in the sidebar tree; ⌘S updates in place
- [x] Copy as cURL (palette)
- [ ] Not yet checked by hand in the running app against a public API. Automated tests cover the flows.
- [ ] Multipart file picker. Today a file is typed as `@/path`.
- [ ] Response "save to file".

## Phase 3: Projects and collections

- [x] Schema v2: `request_tags` table, v1→v2 migration that copies tags out of stored specs (migration test)
- [x] Fractional sort keys (`SortKeys`): a move writes one row; v1 lists are re-spread on first move
- [x] Projects: switcher in the sidebar, Manage dialog (rename, delete with counts, last one protected), new
  project, active project remembered, palette entries
- [x] Tabs stay open across project switches; a saved request always saves back to its own project
- [x] Row menu (right-click or `⋯`): open in new tab, rename, duplicate, move to, tags, copy as cURL, delete
- [x] Inline rename (F2, Enter, Esc; click away saves); keyboard: ↑/↓ select, Enter open, ⌘D duplicate, ⌫ delete
- [x] Duplicate request ("copy", placed below) and deep folder copy (subfolders, requests, tags, auth)
- [x] Move to… dialog: any project and folder; a folder cannot go into itself or below
- [x] Delete request with 8 s Undo; folder delete confirms; deleted requests' tabs become unsaved requests
- [x] Drag and drop: between rows, into folders (opens after 0.6 s), to the top level; ⌥↑/⌥↓ reorders
- [x] Tags: chip row under the URL bar for saved requests, tag field in the save dialog, chips in the tree,
  any-of tag filter with chips and a hidden count
- [ ] Not yet checked by hand: drag and drop, menus and project switching were verified by widget tests and the
  app was launched on a migrated v1 database, but not clicked through.

## Phase 4: Environments and variables

- [x] Schema v3: `environments.color`, index on `variables (scope, scope_id)`; v2→v3 migration test
- [x] Environments per project with colours; active one remembered per project (`active_env:<projectId>`)
- [x] Title bar switcher (⌘E), palette entries, Environments screen (⇧⌘E): globals, environments, rename,
  colour, set active, duplicate (secrets included), delete, edits saved as you type, precedence and live preview
- [x] Globals per project; folder variables and folder auth in "Folder settings…"; request Vars tab
- [x] Precedence Request › Environment › Folder (nearest first) › Global, checked by unit and widget tests
- [x] Secrets in the OS keychain for every scope, including request-local values and open tabs; the database
  holds `NULL`; tests check no secret value is stored in any table
- [x] Masked secret values with reveal; making a secret plain text asks first; bulk edit keeps `••••` secrets
- [x] Keychain unavailable: banner with Retry; sending warns that a secret's value is unavailable
- [x] `{{` autocomplete (URL and value cells) with scope and masked value; hover card on URL variables
- [x] Inherited auth note in the request's Auth tab, naming the folder, with "Edit folder"
- [x] Fixed: the sidebar tree did not update after folder-only changes (rename, auth) once requests had loaded
- [x] Keychain checked in the sandboxed macOS debug build: write, read and delete work
- [ ] Not yet checked by hand: the new screens were verified by widget tests and the app was launched on a
  migrated v2 database, but menus, dialogs, autocomplete and hover were not clicked through.

## Phase 5: Import and export

- [x] One Import dialog (⌘O, sidebar footer, project menu, palette) with cURL and File tabs; paste a file's text
  instead of choosing one
- [x] Format detected from content: Postman Collection v2.0 / v2.1, Postman environment, OpenAPI 3.0 / 3.1 (JSON
  or YAML), Reqly `.reqly.json`; Swagger 2.0 refused with a clear message
- [x] Preview with a compatibility report before anything is written; import in one transaction into the current
  project, another project or a new one; names that exist get " (2)"; toast with "Show report"
- [x] Postman: nested folders, URL objects and strings, disabled params and headers, path variables, every body
  mode (GraphQL as JSON), Basic / Bearer / API key auth on collection, folder and request, collection variables
  (secret type kept), dynamic variables mapped; unsupported auth becomes No auth and is reported
- [x] Postman request scripts kept read-only under "Imported scripts (not run)" in the Settings tab and exported
  again; never run
- [x] OpenAPI: folders by tag or by path, one environment per server (server variables filled in), `base_url`,
  security mapped to auth with empty secret variables, parameters, example bodies from schemas, local `$ref` with a
  cycle guard; remote `$ref` reported and never fetched
- [x] cURL tab: parsed preview; a password in a JSON body is offered as a secret variable `{{login_password}}`
- [x] Export dialog from folder menu, project menu and Environments screen: Reqly, Postman Collection v2.1,
  Postman environment; secret values off by default, turning them on asks first; system Save dialog
- [x] Limits: 20 MB, 10,000 requests, 32 levels; errors name where (`item[3].request.url`); parsing in an isolate
- [x] Imported secrets go to the keychain only (tested: no secret value in any table); a keychain failure rolls
  the whole import back
- [ ] Not yet checked by hand: the macOS Open and Save dialogs. The build carries the
  `files.user-selected.read-write` entitlement; the flows are covered by widget tests with a fake file picker.

## Phase 6: Productivity

- [x] Global search in the command palette: requests and folders of every project with folder path, project and
  tags; favourites, open tabs and history sections; fuzzy word-start matching with highlights; `#tag` and `>`
- [x] Favourites: star in the URL bar, tree menu, palette and ⇧⌘F; Favourites section at the top of the tree; the
  star survives saves from open tabs
- [x] Keyboard shortcuts sheet (⌘/) from the palette and Settings
- [x] Extract tab: JSON path, header, status and regex rules into the active environment (globals when none) or
  globals, optionally secret (keychain); toast with the values (secrets masked) and Undo; a warning toast lists
  rules that found nothing; 4xx and 5xx run no rules
- [x] Collection runner (`/runner`): folder menu "Run folder…", project menu "Run project…", palette; reorder and
  skip for one run, environment, iterations 1–100, delay, stop on first failure, 4xx/5xx as passed; Cancel stops
  after the current request; results with response, headers and the request sent (credentials masked); Copy JSON
  (no secret values); last run kept per folder until quit; nothing written to history
- [x] Exit test: a local server with `/login` and `/me`; the runner logs in, extracts the token into the
  environment as a secret, and `/me` passes; a wrong password stops the run with "stop on first failure"
- [x] Generate code (⌥⌘C, URL bar, tree menu, palette): cURL, fetch, Python `requests`, Go; secrets as environment
  lookups unless "Include secret values" is confirmed; Copy as cURL uses the generator
- [x] Compare: the last 5 responses per tab, body line diff (pretty JSON, optional key sort, changes only with
  expandable folds) and header changes; over 2 MB not diffed
- [x] Settings: default timeout, redirects, TLS (turning it off asks first; status bar warning), proxy (none,
  system, manual with bypass and keychain password; "via proxy" on the response), global shortcut with recorder
- [ ] Not yet checked by hand: the global shortcut on macOS, Windows and Linux (registration errors are shown in
  Settings and leave it off), and a real proxy (covered by tests with an in-process proxy server)

Deviations from `PHASE6.md`:

- The palette shows **open tabs** where the plan said "recently opened".
- Compare opens as a dialog from the response header rather than a side panel.
- Copy as cURL no longer writes secret values; it reads them from environment variables, like generated code.
- Request-local secret variables are masked in generated code too.

## Phase 7: Polish

Built, not committed. Plan and outcome: [PHASE7.md](PHASE7.md).

Measured on 2026-12-31: Apple M1, macOS 27.2.1, Flutter 3.50.3. Start-up uses the release build (median of 5
after a warm-up); frames use the profile build.

| Measure | Empty workspace | 5,000 requests | Target |
| --- | --- | --- | --- |
| Exec to URL field focused and painted | 309 ms | 322 ms | under 800 ms: met |
| First frame, inside the app | 87 ms | 104 ms | |
| Idle memory, physical footprint | 98 MB | 106 MB | under 150 MB: met |
| Idle memory, resident set | 152 MB | 160 MB | includes shared system libraries |

| Frames | Result | Target |
| --- | --- | --- |
| 5,000-request tree, 24 scrolls and 6 expand/collapse (about 740 frames) | 20 to 32 frames over 16 ms; worst 19 to 24 ms; p90 11.2 ms; raster worst 6.4 ms; semantics tree on (an accessibility client was running) | no dropped frames: **not met** |
| 20 MB JSON, Send to Pretty view | 1,265 ms; worst build 8.7 ms; worst raster 21.4 ms; 0 build frames over budget | under 2 s, no frame over 32 ms: met |

- [x] Start-up benchmark (`make bench`, `tool/bench.dart`). It reports footprint as well as RSS, which counts
  shared libraries and display surfaces. The URL field now has focus at launch.
- [x] Frame tests (`make perf`): lazy tree rows; large bodies prepared in an isolate; the Pretty view goes up to
  25 MB
- [x] Memory: Compare capped at 32 MB of in-memory bodies per tab; the runner keeps bodies for the last 200 rows and
  failed rows; response files kept on disk are deleted when nothing holds them, on quit, and at launch (before,
  they were never deleted)
- [x] Contrast: new `faint` (dark `#7D858F`, light `#68707A`); contrast and labelled-target guideline tests on the
  workspace, Settings and Environments, light and dark
- [x] Focus ring on buttons, icon buttons, tabs, segmented controls, section tabs and tree rows. F6 and Shift+F6
  move between the five areas of the window. Labels on tree rows (kind, method, favourite, position), status
  badges, diff lines and every switch. 130% and 200% text without overflow. Reduced motion respected.
- [x] Errors (`docs/ERRORS.md`):
  - A failed connection through a proxy names the proxy.
  - A rejected proxy password fails at once with "The proxy … refused the user name or password". Before, it
    retried inside Dart's `HttpClient` until the timeout.
  - Hints for timeout, too large, too many redirects, file not found and connection failed.
  - No password in any message.
- [x] Windows and Linux:
  - The binary is named `reqly`, and shortcut labels show Ctrl, Shift and Alt.
  - The global shortcut reports that it does not work on Wayland.
  - A banner appears when secret values are missing from the keychain, which Windows can cause by deleting its
    DPAPI file.
  - The README now describes Windows secret storage correctly.
- [x] Phase 2–6 flows as integration tests (`integration_test/flows_test.dart`, 5 tests):
  - cURL paste, send and save into a folder;
  - an environment secret sent as a header;
  - Postman import and export without secrets;
  - the runner chaining a token;
  - codegen and Compare.
  - They pass on macOS. They use a mocked, empty clipboard.
- [x] GitHub Actions:
  - `ci.yml`: format, analyze, tests; then build and flows on macOS, Windows and Linux.
  - `release.yml`: dmg, Inno Setup installer and zip, .deb, AppImage and tar.gz, checksums, and a GitHub release
    on a `v*` tag, with optional signing (`docs/RELEASING.md`).
  - `make dmg` built a 28 MB universal disk image here, and it mounts and contains the app.
- [ ] **Not run:** both workflows. The repository has no GitHub remote, so nothing has been built or tested on
  Windows or Linux. The YAML parses, and its job references were checked. The Linux and Windows packaging
  scripts have not been run.
- [ ] **Not checked by hand:** VoiceOver, high-DPI Windows scaling, Wayland
- [ ] Guideline tests on the runner, import, export, codegen and Compare dialogs; labels on runner rows; a focus
  ring on palette rows
- [ ] Tree scrolling with the semantics tree on misses the frame budget, as in the table above

## 0.2.0

- [x] Sidebar search (⌘F, palette): requests by name, method, URL and folder name, history by URL, method and
  status; matches highlighted, folders with a match opened, a count line, Esc clears, Down moves into the results
  (`sidebar_search_test.dart`, checked in the running app)
- [x] Edit a variable where it is used: a card on hover or ⌥↵ in the URL, params, headers, raw body and auth
  fields. Saves to the scope the value comes from (environment, folder, global or request); an undefined name can
  be added to any of them. Secrets start empty and masked and are saved to the keychain; Enter in the card saves
  and does not send (`variable_edit_test.dart`; opening with ⌥↵ checked in the running app)
- [x] `CHANGELOG.md` (Keep a Changelog) with a copy bundled in the app (`make changelog`); tests check the copy,
  that `lib/app_version.dart` matches pubspec and that the version has a section
- [x] Version in the status bar (opens What's new) and Settings › About (version, build, platform, Copy version,
  changelog with a version picker); a one-time toast after an update (`last_seen_version`); palette item
- [x] Release notes come from the version's CHANGELOG section (`tool/changelog_notes.sh`); a tag without a
  section fails the release
- [ ] Not yet checked by hand: Settings › About and the What's new dialog (widget tests only)

## Unreleased

- [x] Fixed: an undefined `{{variable}}` in the host showed a raw `FormatException`. It now stops with
  **Undefined variable**, naming it, and a hint to add it (⌥↵); a host with spaces or braces gets a plain message;
  invalid-URL messages no longer quote the whole URL (core and widget tests)
- [x] Launch screen (`RqSplash`, `lib/boot.dart`): background only on a fast start, logo and bar after 400 ms,
  what it waits for after 1.5 s, **Start without secrets** after 4 s while the keychain is slow, an error screen
  (Show database folder, Copy details, Quit) when start-up fails. macOS window background matches it before the
  first frame; Windows and Linux already show the window on the first frame (`boot_test.dart`, ui tests; the
  release build launched here)
- [x] `make bench` on 2027-01-01, release build: exec to URL field 337 ms (empty) and 356 ms (5,000 requests)
  with the launch screen, 327 and 336 ms without it; footprint 115 and 124 MB with it, 116 and 142 MB without
- [ ] Not yet checked by hand: the slow-start stages, the keychain skip and the error screen in the running app
  (widget tests only); the Windows and Linux builds

## Later phases

See `PLAN.md`. All seven phases are built.

## Last checks

| Check | Result |
| --- | --- |
| `flutter analyze` (whole workspace) | No issues |
| `make check` (format, analyze, all tests) | Passed |
| `reqly_core` tests | 105 passed |
| `reqly_ui` tests | 34 passed |
| `reqly_app` tests | 119 passed (unit, Drift, migrations, secrets, import/export, runner against a local server, widget flows, accessibility guidelines, memory caps) |
| `integration_test/flows_test.dart` on macOS | 5 passed |
| `make dmg` | `Reqly-0.1.0-macos.dmg`, 28 MB, universal, ad-hoc signed |

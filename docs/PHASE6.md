# Phase 6 plan: productivity

Status: **done** (2026-12-31). See the Phase 6 section of `PROGRESS.md` for deviations. Screens: `design/prototype/Phase6.html`.

## Goal

Make repeated work fast: find any request in a keystroke, keep the important ones at hand, pass a token from
one response into the next request, run a folder top to bottom, turn a request into code, see what changed
between two responses, and set proxy, TLS and timeout defaults once.

Exit test (from the approved plan): **run Login → extract token → authenticated call as a chain with the
runner**, against a local server, in an automated test.

## Scope

### 1. Global search (⌘K)

- The palette searches, in one list grouped by kind:
  - **Favourites**, then **Requests** in every project (name, URL, method, tags), **Folders**, **History** (URL,
    newest 1,000), **Environments** and **Commands**.
- Matching is fuzzy on word starts (`gu` finds "Get user"), with the matched letters highlighted.
- Results from another project show its name. Opening one switches to that project and opens the request.
- An empty query shows favourites and recently opened requests.
- `#tag` limits results to a tag. `>` limits results to commands.

### 2. Favourites

- Star a request from its row menu, the star in the URL bar, or ⇧⌘F. Uses the existing `requests.favorite` column,
  so there is no schema change.
- A **Favourites** section at the top of the Collections tree, collapsible, shows starred requests from the
  current project in tree order.
- Favourites rank first in search. A Reqly export keeps the star; a Postman export drops it.

### 3. Keyboard shortcut map

- ⌘/ opens a **Keyboard shortcuts** sheet, grouped as General, Request, Tabs and Sidebar. It shows the right
  modifiers for each platform. The same list is in Settings and in the palette.
- Shortcuts cannot be changed in this phase.

### 4. Response extractors (request chaining)

- A new request tab, **Extract**, is a table of rules. Each rule has:
  - **From:** JSON body (`$.data.token`), header (`X-Request-Id`), status code, or a regular expression over the
    body (first group).
  - **Into:** a variable name, and where it goes: **Active environment** (the default, falling back to globals
    if none is active) or **Globals**.
  - **Secret:** the value goes to the keychain and is masked, like any secret.
- Rules run after every successful response (2xx or 3xx), from a normal send and from the runner. A toast says
  what was set: "Set access_token in Development". Values are masked if secret, and Undo restores the
  previous values.
- A rule that finds nothing leaves the variable unchanged, and the toast or runner row says which rule missed.
- The JSON path is a small, safe subset: `$`, `.key`, `['key']`, `[0]`. Nothing is evaluated, no filters, no
  scripts.
- Stored in `RequestSpec.extractors`, serialised in `spec_json`, so there is no schema change. A Reqly export keeps
  them; a Postman export lists them as lost.

### 5. Collection runner

- **Run folder…** from the folder menu, project menu ("Run project…") and the palette opens the **Runner**
  screen (`/runner?folder=`).
- **Setup panel:**
  - The folder's requests in tree order, with checkboxes and drag-to-reorder for this run only.
  - The environment to use (defaults to the active one).
  - Iterations (1–100), delay between requests (0–60,000 ms), and stop on first failure.
- **Run:**
  - Requests go one at a time through the normal send pipeline: variables, auth inheritance, settings,
    extractors. A value one request extracts is used by the next.
  - **Failure:** a network error, or a status of 400 or more. A switch can treat 4xx and 5xx as passing.
  - Cancel stops after the current request. Nothing from the run is written to history.
- **Results:**
  - One row per request per iteration: method, name, status, time, size, and the variables it set.
  - A summary bar shows passed, failed and total time.
  - Click a row to see its response, read-only, with request and response headers.
- **Kept until the app quits:** the last run per folder, so leaving the screen and coming back shows it. Copy
  results as JSON.
- Postman test scripts are never run. Pass and fail come from status codes only. This is said on the screen.
- Data files (CSV, JSON) per iteration are out of scope.

### 6. Code generation

- **Generate code…** from the request menu, the palette and ⌥⌘C opens a dialog. It offers four languages, as
  the approved plan lists: cURL, JavaScript `fetch`, Python `requests` and Go `net/http`.
- Code is built from the resolved request, so variables, auth and the body are what would actually be sent.
- **Secret values are not written.** A secret stays as an environment lookup in the code, such as
  `os.environ["TOKEN"]` or `process.env.TOKEN`. An **Include secret values** switch asks first, like export.
- A Copy button is provided. "Copy as cURL" in the palette uses the same generator.

### 7. Response compare

- Each tab keeps its **last 5 responses** in memory. They are not saved and are gone on restart.
- The response panel gets a **Compare** button. It opens a two-pick menu (the default is latest vs previous).
  It shows:
  - **Status, time and size** side by side, with the change marked.
  - **Body diff:** unified, line by line, with + and − gutters and "changes only" folding of unchanged runs. JSON
    is pretty-printed first. An option sorts keys, so order-only changes disappear.
  - **Header diff:** added, removed and changed headers.
- Bodies over 2 MB, or 50,000 lines, are not diffed. The panel says so.

### 8. Settings: request defaults, proxy, TLS

- The **Requests** section becomes editable:
  - Default timeout, follow redirects, max redirects, and response size limits.
  - **TLS verification default.** Turning it off asks first. It shows a warning in the status bar while it is
    off.
- A new **Proxy** section offers:
  - **None.**
  - **System:** reads `HTTPS_PROXY`, `HTTP_PROXY` and `NO_PROXY`. The setting says this is environment variables,
    not macOS network settings.
  - **Manual:** host, port, optional user name and password (the password goes to the keychain), and a bypass
    list (default `localhost, 127.0.0.1`).
- The proxy applies to every request. It is shown on the response timeline ("via proxy host:8080").
- Stored in `app_settings`. No schema change.

### 9. System-wide shortcut (opt-in)

- Settings → **Global shortcut**, off by default. It records a key combination (suggested ⌃⌥Space). Pressing it
  anywhere brings Reqly to the front with a new quick tab.
- Uses `hotkey_manager`. On Linux under Wayland it usually cannot work, and the setting says so. A combination the
  system refuses shows an error and stays off.

## Out of scope

- Rebinding shortcuts. Runner data files. Assertions or tests written in Reqly. Scheduled or CLI runs.
- Code generation for other languages. Side-by-side diff (unified only). Comparing across tabs or with history
  entries, which have no stored body.
- Client certificates, custom CA files, PAC files and macOS system proxy settings.
- Turning Postman `pm.environment.set(...)` scripts into extractors. This may come later.

## Code changes

- **`reqly_core`:**
  - `chaining/`: `Extractor` (source, expression, target, scope, secret), `JsonPathLite` and
    `ExtractorRunner.apply(rules, response) → List<ExtractResult>`. Pure, with no I/O.
  - `codegen/`: `CodeGenerator` for each language, over `ResolvedRequest`, plus `SecretPlaceholders` for the env
    lookups. The cURL exporter moves behind it.
  - `diff/line_diff.dart`: Myers diff on lines, with `hunks(context: 3)`. Also `canonicalJson(sortKeys)`.
  - `ProxySettings` (none, system, manual) in `EffectiveSettings`. `IoRequestExecutor` sets
    `HttpClient.findProxy` and proxy credentials, and records the proxy on the timeline.
  - `RequestSpec.extractors`. Reqly format v1 gains it as an optional key, so older files still import.
- **`reqly_ui`:**
  - `RqDiffView`: virtualized unified diff with gutters and folded unchanged runs.
  - `RqShortcutSheet`.
  - `RqHotkeyRecorder`.
  - `RqStatBar`: the runner summary.
- **`reqly_app`:**
  - `features/search/`: a search index built from the tree, history and projects. It is rebuilt on change and
    kept in memory.
  - `features/runner/`: the Runner screen and a `RunnerController`, a Notifier for each folder over the
    executor and the variable chain. It holds a run-scoped overlay chain, so a value extracted mid-run is used
    even when writing it back to the environment is slow.
  - `features/codegen/`: the Generate code dialog.
  - `features/compare/`: the Compare panel. `TabsController` keeps a ring buffer of 5 responses per tab.
  - The Extract tab in the request editor. Extract results are applied through `EnvironmentRepository`, with
    secrets to the keychain.
  - The Settings page becomes editable. `defaultSettingsProvider` reads `app_settings`. The proxy password goes in
    the keychain key `reqly/proxy`.
  - Favourites: a section in the tree, the URL bar star, the row menu item and ⇧⌘F.
  - New dependency: `hotkey_manager`, with no extra macOS entitlement.

## Tests

- **Core:**
  - JSON path cases, including missing keys, out-of-range indexes and non-JSON bodies.
  - Each extractor source.
  - Code generation golden files per language, with secrets left as placeholders.
  - Diff: insert, delete, change, empty sides, the large-input cut-off, and sort-keys normalisation.
  - Proxy: requests go through an in-process proxy server, and `NO_PROXY` bypasses it.
- **App DB:**
  - Extracted secret values go to the keychain, never SQLite.
  - Favourite toggling, and the favourites order.
  - Settings saved and read back.
- **Widget flows:**
  - ⌘K finds a request in another project and opens it there.
  - Star from the URL bar shows the request in Favourites.
  - The Extract rule sets a variable and the toast shows it.
  - Generate code with and without secrets.
  - Compare two sends.
- **Exit test:** a local server with `/login`, which returns a token, and `/me`, which requires
  `Bearer <token>`. The runner runs both, the token is extracted into the environment, and both rows pass. A
  wrong password makes `/me` fail with 401, and the runner stops when "stop on first failure" is set.

## Risks

- `hotkey_manager` depends on the platform. If it does not build on the pinned Flutter, the global shortcut is
  dropped from this phase and noted, rather than blocking the rest.
- Diffing large bodies on the UI isolate could stutter. The diff runs in `Isolate.run` above 200 KB.
- Runner and extractors write to environments while the user edits them. Writes go through the same repository,
  and the Environments screen already follows the database stream.

## Order of work

1. Core: extractors and JSON path, code generators, line diff, and the proxy in the executor, with tests.
2. Settings (defaults, TLS, proxy), favourites, and the search index with palette groups and shortcut sheet.
3. Extract tab and toast, Generate code dialog, response ring buffer and Compare panel.
4. Runner screen, controller and the exit test.
5. Global shortcut, docs and macOS build check.

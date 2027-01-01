<img src="design/logo/reqly-icon.svg" width="96" alt="Reqly">

# Reqly

A lightweight, local-first REST API client for macOS, Windows and Linux, built with Flutter. No account, no cloud,
no telemetry: requests, history and settings live in a SQLite file on your computer.

The first feature is **Quick Request**: open the app, press ⌘N (Ctrl+N), paste a URL or a whole `curl` command,
and send it. You can save it into a folder later.

![Reqly: collections, a request and its JSON response](docs/screenshots/workspace-dark.png)

## What works today

- Quick requests in tabs with GET, POST, PUT, PATCH, DELETE, HEAD and OPTIONS
- Params kept in step with the URL; headers; JSON, text, XML, form and multipart bodies
- Basic, Bearer and API key auth, set on folders and inherited by their requests
- Environments per project with a title bar switcher, globals, folder and request variables, `{{` autocomplete
  and hover values
- Edit a variable where it is used: point at a `{{name}}` in the URL, params, headers, body or auth, or put the
  caret in it and press ⌥↵ (Alt+Enter), to change its value in the scope it comes from, or add an undefined one
  to the environment, folder, globals or request. Secret values are never shown
- Secret variables kept in the system keychain, masked on screen
- Per-request timeout, redirect and TLS settings
- Paste a `curl` command into the URL bar to fill every field (Undo and Save in the toast)
- Command palette (⌘K / Ctrl+K): fuzzy search over requests and folders in every project, favourites, open
  tabs, history and commands (`#tag` filters by tag, `>` shows commands only). Paste a `curl` command to create a
  request.
- Favourites: star a request from the URL bar, the tree menu or ⇧⌘F; starred requests sit at the top of the tree
- Response viewer: status, time, size, pretty or raw body, headers, cookies, redirect timeline
- History of every send; saved requests in folders; tabs restored at launch
- Light, Dark and Auto (follow the system) themes
- Copy a request as `curl`, or generate cURL, JavaScript `fetch`, Python `requests` or Go code (⌥⌘C). Secret
  values are read from environment variables in the code unless you choose to include them
- Extract rules (Extract tab): after a 2xx or 3xx response, copy a JSON path, header, status or regex match into
  an environment or global variable, with Undo
- Collection runner: run a folder or project in order, with iterations, delay, stop on first failure and
  results as JSON. Values one request extracts are used by the next
- Compare the last five responses of a tab: a line diff of the bodies (JSON pretty-printed, keys optionally
  sorted) and of the headers
- Settings: default timeout, redirects and TLS verification; a proxy (system or manual, with bypass list and a
  password kept in the keychain); an optional system-wide shortcut that brings Reqly forward with a new request
- Keyboard shortcuts sheet (⌘/)
- Search the sidebar (⌘F): requests by name, method, URL or folder, and history by URL, method or status, with
  the matches highlighted
- Resize the sidebar by dragging its edge, or hide it (⌘B); put the response on the right or at the bottom (⇧⌘L).
  The layout is remembered
- A launch screen while Reqly loads, with what it is waiting for when start-up is slow and what to do if it fails
- The version in the status bar and Settings › About, with the changelog (`CHANGELOG.md`) in the app and a note
  once after an update
- Import Postman collections (v2.0, v2.1) and environments, OpenAPI 3.0 / 3.1 (JSON or YAML) and Reqly files,
  with a compatibility report before anything is saved
- Export folders, projects and environments as Reqly or Postman files, with secret values left out unless you ask

See [docs/PROGRESS.md](docs/PROGRESS.md) for what is done and what is checked.

## Screenshots

| | |
| --- | --- |
| ![Command palette](docs/screenshots/command-palette.png) | ![Environments with secret variables](docs/screenshots/environments.png) |
| **Command palette** (⌘K): requests, folders and actions, or paste a cURL command. | **Environments**: secret values stay in the system keychain and are masked. |
| ![Collection runner](docs/screenshots/runner.png) | ![Compare two responses](docs/screenshots/compare.png) |
| **Runner**: a folder in order, several iterations, extracted variables passed along. | **Compare** two responses of the same request, line by line. |
| ![Generate code](docs/screenshots/generate-code.png) | ![Light theme](docs/screenshots/workspace-light.png) |
| **Generate code** for cURL, JavaScript, Python and Go; secrets read from the environment. | **Light theme**, or follow the system. |

`make screenshots` renders these from the real app with example data; the API answers are made up.

## Keyboard

| Keys (macOS / Windows, Linux) | Action |
| --- | --- |
| ⌘N / Ctrl+N | New quick request |
| ⌘K / Ctrl+K | Command palette |
| ⌘↵ / Ctrl+Enter | Send |
| ⌘S / Ctrl+S | Save |
| ⌘W / Ctrl+W | Close tab |
| ⌘L / Ctrl+L | Focus URL |
| ⌘E / Ctrl+E | Switch environment |
| ⇧⌘E / Ctrl+Shift+E | Manage environments |
| ⌘O / Ctrl+O | Import |
| ⌘/ / Ctrl+/ | Keyboard shortcuts |
| ⇧⌘F / Ctrl+Shift+F | Add to or remove from favourites |
| ⌥⌘C / Ctrl+Alt+C | Generate code |
| ⌘F / Ctrl+F | Search the sidebar |
| ⌥↵ / Alt+Enter | Edit the variable under the caret |
| ⌘B / Ctrl+B | Show or hide the sidebar |
| ⇧⌘L / Ctrl+Shift+L | Response on the right or at the bottom |
| Esc | Cancel a running request |

## Build

Flutter is pinned with [FVM](https://fvm.app) in `.fvmrc`.

```sh
fvm install
.fvm/flutter_sdk/bin/flutter pub get
cd apps/reqly_app && ../../.fvm/flutter_sdk/bin/flutter run -d macos   # or windows, linux
```

Or use the Makefile: `make get`, `make run` (`DEVICE=windows|linux`), `make check` (format, analyze, all tests),
`make build`, `make gallery`. Run `make` to list every target.

On Linux, install the build dependencies first, even to run the tests (a dependency compiles C against GTK):
`sudo apt-get install ninja-build clang cmake pkg-config libgtk-3-dev libx11-dev libxi-dev libsecret-1-dev
libkeybinder-3.0-dev`.

More targets:

- `make integration` runs the end-to-end flows in the real app.
- `make perf` runs the frame-timing tests on 5,000 requests and a 20 MB body.
- `make bench` measures start-up time and memory.
- `make dmg` builds a macOS disk image.
- `make screenshots` redraws the README screenshots.

## Install

Releases come from GitHub Actions: a macOS `.dmg`; a Windows installer and a portable `.zip`; and a Linux `.deb`,
AppImage and `.tar.gz`. CI builds and tests every push on macOS, Windows and Linux. See
[docs/RELEASING.md](docs/RELEASING.md) for making a release and for the optional signing secrets.

## Repository

| Path | What |
| --- | --- |
| `apps/reqly_app` | The desktop app (Riverpod, GoRouter, Drift) |
| `packages/reqly_core` | Pure Dart engine: models, variables, HTTP, cURL, Postman, OpenAPI and Reqly import/export |
| `packages/reqly_ui` | Design system: tokens, theme, widgets. Run `example/` for a gallery. |
| `design/` | Approved UI prototype and design tokens |
| `docs/` | Plan, architecture, progress, error messages, releasing |
| `packaging/` | Disk image, Windows installer and Linux package scripts |
| `.github/workflows/` | CI (`ci.yml`) and release installers (`release.yml`) |
| `tool/` | `bench.dart`: start-up and memory benchmark |
| `apps/reqly_app/screenshots/` | Renders `docs/screenshots/` |

## Security

- Nothing imported is ever run or sent automatically. Postman scripts are kept as text and never executed.
- Imported files are limited to 20 MB, 10,000 requests and 32 levels of nesting; OpenAPI remote `$ref`s are
  never fetched.
- Exports leave secret values out unless you turn them on and confirm.
- TLS verification is on unless you turn it off for a request, and the app then shows a warning. Turning it off
  for every request in Settings asks first and keeps a warning in the status bar.
- Generated code and Copy as cURL read secret values from environment variables (`$API_KEY`) unless you turn on
  "Include secret values" and confirm.
- Extract rules only read the response; nothing is run. The runner decides pass or fail from status codes only and
  writes nothing to history.
- The proxy password is kept in the keychain, never in the database.
- Credentials are not forwarded on redirects to another host.
- History keeps `{{variables}}`, not their values.
- Secret values are stored by the system, never in the Reqly database:
  - macOS: Keychain.
  - Linux: libsecret.
  - Windows: a file encrypted with DPAPI for the signed-in user, `flutter_secure_storage.dat` in the app data
    folder. This is not Credential Manager. If the file cannot be decrypted (another user profile or computer),
    it is deleted, and Reqly shows a banner listing how many secret values are missing.
- Secret values are masked on screen and in autocomplete.
- No error message includes a password from the URL or the proxy settings (see `docs/ERRORS.md`).
- Response bodies over 20 MB are kept in temporary files that are deleted when no tab or runner row needs them,
  on quit, and at the next launch.

Fonts: Inter and JetBrains Mono, both under the SIL Open Font License (see `packages/reqly_ui/fonts/`).

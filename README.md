# Reqly

A lightweight, local-first REST API client for macOS, Windows and Linux, built with Flutter. No account, no cloud,
no telemetry: requests, history and settings live in a SQLite file on your computer.

The first feature is **Quick Request**: open the app, press ⌘N (Ctrl+N), paste a URL or a whole `curl` command,
and send it. You can save it into a folder later.

## What works today

- Quick requests in tabs with GET, POST, PUT, PATCH, DELETE, HEAD and OPTIONS
- Params kept in step with the URL; headers; JSON, text, XML, form and multipart bodies
- Basic, Bearer and API key auth, set on folders and inherited by their requests
- Environments per project with a title bar switcher, globals, folder and request variables, `{{` autocomplete
  and hover values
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
- Import Postman collections (v2.0, v2.1) and environments, OpenAPI 3.0 / 3.1 (JSON or YAML) and Reqly files,
  with a compatibility report before anything is saved
- Export folders, projects and environments as Reqly or Postman files, with secret values left out unless you ask

See [docs/PROGRESS.md](docs/PROGRESS.md) for what is done and what is checked.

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

## Repository

| Path | What |
| --- | --- |
| `apps/reqly_app` | The desktop app (Riverpod, GoRouter, Drift) |
| `packages/reqly_core` | Pure Dart engine: models, variables, HTTP, cURL, Postman, OpenAPI and Reqly import/export |
| `packages/reqly_ui` | Design system: tokens, theme, widgets. Run `example/` for a gallery. |
| `design/` | Approved UI prototype and design tokens |
| `docs/` | Plan, architecture, progress |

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
- Secret values are stored in the system keychain (macOS Keychain, Windows Credential Manager, libsecret), never
  in the Reqly database. They are masked on screen and in autocomplete.

Fonts: Inter and JetBrains Mono, both under the SIL Open Font License (see `packages/reqly_ui/fonts/`).

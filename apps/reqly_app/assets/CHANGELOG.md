# Changelog

Every change to Reqly that a user would notice, newest first. Versions follow
[Semantic Versioning](https://semver.org). The version is `version:` in `apps/reqly_app/pubspec.yaml`; the app
shows it in the status bar and in Settings › About, with this list.

When you change something, add a line under Unreleased. When you release, rename Unreleased to the new version and
date, then follow `docs/RELEASING.md`.

## [Unreleased]

### Added

- A launch screen while Reqly loads. A fast start looks as before; a slow one shows the logo, then what it is
  waiting for. When the system keychain is slow to answer, **Start without secrets** skips the wait. If the
  database cannot be opened, Reqly says so and what to try, instead of showing an empty window. On macOS the
  window no longer flashes white before the first frame in dark mode.

### Fixed

- Sending a request whose host is an undefined variable, such as `{{base}}/users`, showed a raw `FormatException`.
  It now says which variable is not defined and how to add it. Error messages no longer include the whole URL.

## [0.2.0] - 2027-01-01

### Added

- Search in the sidebar (⌘F): requests by name, method, URL or folder name, and history by URL, method or status
  code. Matches are highlighted, folders with a match open, and Down moves into the results.
- Edit a variable where it is used: point at a `{{name}}` in the URL, params, headers, body or auth fields, or put
  the caret in it and press ⌥↵, to change its value in the scope it comes from. An undefined name can be added to
  the active environment, the request's folder, globals or the request. Secret values are never shown; a new one
  goes to the system keychain.
- Resize the sidebar by dragging its edge (200 to 480 px; double-click resets), or hide it with ⌘B, the title bar
  button or by dragging it to the window edge.
- Put the response on the right or at the bottom (title bar toggle or ⇧⌘L). The sidebar and response layout are
  remembered.
- The app version in the status bar and Settings › About, this changelog in the app, and a note after an update.

### Fixed

- Request names in the sidebar were cut off at half the row width. Long names now show in full on hover.
- History rows overflowed in a narrow sidebar.

## [0.1.0] - 2026-12-31

### Added

- Quick Request: ⌘N, paste a URL or a whole `curl` command, send. Tabs, restored on restart.
- Projects, folders and saved requests, with drag and drop, inline rename, tags, favourites and history.
- Command palette (⌘K) with fuzzy search over every project.
- Environments, folder variables and globals, with secret values in the system keychain.
- Import Postman collections and environments, OpenAPI 3.0 and 3.1, and Reqly files, with a compatibility report.
  Export folders, projects and environments as Reqly or Postman files.
- Extract values from responses into variables, run a folder or project, generate code, and compare responses.
- Settings for timeouts, redirects, TLS, proxy and a system-wide shortcut. Light, dark and auto themes.

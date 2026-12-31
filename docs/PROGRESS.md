# Progress

Updated 2026-12-31. A box is ticked only when the feature works in the app and has a test, or was checked by hand
as noted.

## Phase 1: Foundation

- [x] Git repo, pub workspace, `.fvmrc` (Flutter 3.50.3), shared lints, 120-column formatter
- [x] `reqly_ui`: tokens (dark and light), theme, widgets, bundled fonts, gallery app (`packages/reqly_ui/example`)
- [x] `reqly_core`: request, body, auth, settings, variable and response models with JSON round-trip
- [x] Drift schema v1 (8 tables, 2 indexes, foreign keys on), schema test
- [x] Riverpod providers, GoRouter (`/`, `/settings`)
- [x] 3-panel layout: sidebar, request and response. Resizable split; stacks below 1,100 px.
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

## Later phases

See `PLAN.md`. Environments (Phase 4) is the next dependency for `{{variables}}` beyond request-local ones.

## Last checks

| Check | Result |
| --- | --- |
| `flutter analyze` (whole workspace) | No issues |
| `reqly_core` tests | 44 passed |
| `reqly_ui` tests | 13 passed |
| `reqly_app` tests | 19 passed (unit, Drift, widget flows) |
| `flutter build macos --release` | Built `Reqly.app` (52 MB); launches, creates `reqly.sqlite` in the sandbox container |

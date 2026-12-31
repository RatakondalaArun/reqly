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

## Later phases

See `PLAN.md`. Phase 5 (import and export) is next; environment import and export belong there.

## Last checks

| Check | Result |
| --- | --- |
| `flutter analyze` (whole workspace) | No issues |
| `reqly_core` tests | 54 passed |
| `reqly_ui` tests | 19 passed |
| `reqly_app` tests | 51 passed (unit, Drift, migrations, secrets, widget flows) |
| `flutter build macos --release` | Built `Reqly.app` (52 MB); launches, creates `reqly.sqlite` in the sandbox container |

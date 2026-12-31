# Plan

The approved architecture and implementation plan is a shared doc:
<https://claude.ai/artifact/1wAi6TtvsQseCt7ULhVxPM> (Reqly: architecture and implementation plan).

The approved UI prototype is at <https://claude.ai/artifact/NSgsQmeU6y7qYM52SUpJ89>. A local copy is in
`design/prototype/`.

## Phases

| Phase | Scope | Status |
| --- | --- | --- |
| 1 Foundation | Workspace, lints, `reqly_ui` tokens/theme/widgets + gallery, `reqly_core` models, Drift schema v1, Riverpod, GoRouter shell, 3-panel layout, Light/Dark/Auto theme | Done |
| 2 Quick Request MVP | Executor, send pipeline, response viewer, error states, history, tab restore, cURL paste, command palette, save, path variables (added) | Done (see `PROGRESS.md` for gaps) |
| 3 Projects and collections | Projects CRUD, drag-and-drop tree, duplicate/move, tags | Not started |
| 4 Environments | Variables per scope, keychain secrets, switcher, autocomplete, folder auth UI, request-variables editor (added) | Not started |
| 5 Import and export | Postman v2.0/2.1, OpenAPI 3.0/3.1 (`{id}` path params map to path variables), native format, compatibility report | cURL done; rest not started |
| 6 Productivity | Search, favourites, runner, chaining, code generation, compare, proxy settings, global hotkey | Not started |
| 7 Polish | Profiling, accessibility pass, Windows and Linux builds | Not started |

## Where the code differs from the plan

These choices were made during Phase 1–2. Each one is smaller or simpler than the plan:

- **Models are hand-written, not `freezed`.** The model set is small, and plain classes keep codegen out of
  `reqly_core`. Each class has `copyWith`, `==` and JSON.
- **Eight tables, not nine.** `request_tags` waits for Phase 3 tags. History keeps the unresolved spec and the raw
  URL. It does not store response bodies yet.
- **The request body editor is a plain multi-line field.** `re_editor` comes in when bodies need folding and search.
  Responses already use the virtualized `RqCodeView`.
- **Material comes from `material_ui`.** Flutter 3.50 deprecates `package:flutter/material.dart` in favour of that
  package.
- **Path variables were added after approval.** `:name` and `{name}` segments in the URL path get a "Path
  variables" table under Params. Values are encoded as one path segment and may use `{{variables}}`. An empty value
  leaves the segment as written and adds a warning. Rows follow the URL, so stored rows never go stale.
- **The request-variables editor moves into Phase 4.** Requests already store their own variables (the
  top-precedence scope), but no screen edits them yet.
- **`flutter_secure_storage` is not a dependency yet.** Nothing stores secrets until Phase 4. It was removed so the
  app does not ask for keychain entitlements it does not use.

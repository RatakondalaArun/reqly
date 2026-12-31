# Phase 3 plan: projects and collections

Status: **done** (approved 2026-12-31). Screens: `design/prototype/Phase3.html` (open it in a browser).

## Goal

Organise saved requests: several projects, a tree you can rearrange by dragging, duplicate and move, and tags to
group requests across folders.

## Scope

### 1. Projects

- **Switcher** replaces the "MY WORKSPACE" label at the top of the sidebar: the project name with a ▾. Its menu lists
  projects (check on the active one), then "New project…" and "Manage projects…".
- **Manage projects** dialog: list with request counts; rename inline; delete with a confirm that names the number of
  folders and requests removed. The last project cannot be deleted.
- The active project is stored in `app_settings` (`active_project`) and restored at launch.
- `projectIdProvider` becomes a Notifier, so the tree, save dialog and palette follow a switch.
- **Tabs are not per project.** Open tabs stay open on a switch; saving a quick request saves into the active project.
  A tab of a saved request from another project keeps working and saves back to its own project.
- Palette: "Switch project: <name>" entries and "New project".

### 2. Tree actions

One menu, opened by right-click or the row's `⋯` button:

| Request | Folder |
| --- | --- |
| Open in new tab | New request here |
| Rename (F2) | New folder inside |
| Duplicate (⌘D) | Rename (F2) |
| Move to… | Duplicate (deep copy) |
| Tags… | Move to… |
| Copy as cURL | Delete folder and its requests… |
| Delete (⌫, with Undo toast) | |

- **Rename is inline** in the row (Enter saves, Esc cancels) instead of today's dialog.
- **Duplicate** puts "<name> copy" right below the original and selects it. A folder copy includes subfolders,
  requests and folder auth.
- **Move to…** opens the folder picker from the save dialog (project root or a folder; folders that would create a
  cycle are disabled). It can also move to another project.
- **Delete a request** removes it at once and shows an Undo toast for 8 seconds. Folders keep the confirm dialog.
- A deleted request's open tab stays open as an unsaved quick request (dirty dot), so nothing typed is lost.

### 3. Drag and drop

- Drag any row. Drop targets: **between rows** (a 2 px accent line at the drop depth) or **onto a folder** (folder
  row highlighted; it opens after hovering 600 ms).
- A folder cannot be dropped into itself or a descendant: the target shows no indicator.
- Order is stored in the existing `sortKey` columns using fractional keys (a key between two neighbours), so a move
  writes one row.
- Keyboard alternative: ⌥↑ / ⌥↓ moves the selected row among its siblings; "Move to…" covers the rest.

### 4. Tags

- New table `request_tags (request_id, tag)`, primary key on both, cascade delete. Schema v1 → v2 with a migration
  and a migration test.
- Tags are lower-case, 1–24 characters, letters, digits, `-` and `_`.
- **Edit**: "Tags…" in the row menu, and a tag chip row under the URL bar for saved requests (`+ tag` opens an input
  with suggestions from existing tags). Quick requests get tags when saved: the save dialog has a tag field.
- **Show**: up to two small chips after the request name in the tree, `+N` for more.
- **Filter**: a tag filter button next to the project switcher. Picking tags shows only matching requests (and the
  folders that contain them). The filter is shown as removable chips above the tree.

## Out of scope (stays in later phases)

- Sidebar text search and favourites (Phase 6).
- Folder auth editing and collection variables (Phase 4).
- Import into a project (Phase 5).

## Code changes

| Package | Change |
| --- | --- |
| `reqly_core` | `util/sort_keys.dart`: `keyBetween(a, b)` fractional keys, with tests |
| `reqly_ui` | `RqTreeRow`: drag handle, drop indicators, inline rename, context menu hook. New `RqMenu` (shared context/popup menu), `RqTagChip`, `RqTagInput` |
| `reqly_app` data | Schema v2 (`request_tags`), migration; `ProjectRepository` (CRUD, counts); `WorkspaceRepository`: move, reorder, duplicate (deep), tags |
| `reqly_app` state | `activeProjectProvider` (Notifier, persisted), tag filter provider, tree watches the active project |
| `reqly_app` UI | Project switcher and manage dialog, tree menu, drag and drop, move dialog (reuses save picker), tag chips, tag filter, Undo toast on delete |

## Tests

- Fractional keys: ordering, many inserts between the same pair, edges.
- Repository: move with cycle rejection, reorder, deep duplicate, cascade deletes, tags round trip, project counts.
- Migration v1 → v2 keeps data.
- Widget flows: switch project updates the tree; duplicate; delete with Undo; drag a request into a folder; tag
  filter hides non-matching requests.

## Order of work

1. Schema v2, fractional keys, repositories (with tests).
2. Projects: provider, switcher, manage dialog, palette entries.
3. Tree menu, inline rename, duplicate, move, delete with Undo.
4. Drag and drop.
5. Tags: editing, chips, filter.
6. Docs, `make check`, macOS build, hand check.

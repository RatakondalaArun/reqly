# Phase 4 plan: environments and variables

Status: **done** (see `PROGRESS.md` for what was not checked by hand). Screens: `design/prototype/Phase4.html` (new screens) and
`design/prototype/Environments.dc.html` (approved earlier).

## Goal

`{{variables}}` resolve from four scopes, secrets never touch the database, and switching between Development,
Staging and Production takes one click.

Precedence, first match wins (already implemented in `reqly_core` `VariableScopeChain`):

**Local (request) › Environment › Collection (folders, nearest first) › Global**

## Scope

### 1. Environments

- **Per project.** Each project has its own environments and its own active environment (stored in
  `app_settings` as `active_env:<projectId>`). "No environment" is allowed.
- **Switcher** in the title bar between search and the theme toggle, as in the prototype: colour dot, name, ▾. The
  menu lists environments, "No environment", and "Manage environments…". ⌘E opens it. The palette gets "Switch
  environment: <name>".
- **Environments screen** (route `/environments`, like Settings; Esc goes back), following
  `Environments.dc.html`:
  - Left list: **Globals**, then the project's environments with variable counts; "New environment".
  - Right: name (inline rename), colour (six swatches), **Set active**, **Duplicate**, **Bulk edit**, Delete.
  - Variable table: enable, name, value, type (text / secret), delete. Secret values are masked as `••••••••` plus
    the last 4 characters, with a reveal toggle per row.
  - Side panel: precedence and a **resolution preview**: type a string with `{{vars}}` and see the result, with
    each name's source scope and warnings for undefined ones. Secrets stay masked in the preview.
- **Bulk edit**: a text area with one `name: value` per line (secret values shown as `••••`; editing one replaces
  it). Lines starting with `#` are disabled variables.

### 2. Globals

- **Per project**, stored with `scope = 'global'` and `scope_id = <projectId>`. (Postman's globals are per
  workspace; a Reqly project is the closest match.)

### 3. Collection (folder) variables and folder auth

- Folder menu gets **Folder settings…**: a dialog with two tabs.
  - **Auth**: Inherit / None / Basic / Bearer / API key, the same editor as a request's Auth tab. Requests set
    to "Inherit" use the nearest folder that sets one (the send pipeline already does this).
  - **Variables**: the same variable table as environments.
- A request's Auth tab shows where inherited auth comes from: "Inherited from folder "Users" (Bearer)".

### 4. Request (local) variables

- New **Vars** tab in the request editor, after Auth: the same table. These variables are stored with the
  request and win over every other scope.

### 5. Secrets

- Secret values go to the OS keychain through `flutter_secure_storage` (macOS Keychain, Windows Credential
  Manager, Linux libsecret), under `reqly/var/<variableId>`. The database keeps the variable with `value = NULL`.
- Request-local secrets move to the keychain too, under `reqly/req/<requestId>/<variableId>`. Today they are
  stored in the request's JSON; on first save after upgrade they are moved out.
- Values are read once per scope and kept in memory while the app runs; nothing secret is printed or logged.
- Changing a variable from secret to text asks first, since the value then sits in the database.
- If the keychain cannot be reached, a banner says so; secret values cannot be saved, and requests that use
  them warn "secret value unavailable".
- History already stores the unresolved request, so it never holds environment secret values.

### 6. Autocomplete and hints

- Typing `{{` in the URL, header and param values, auth fields and the body opens a list of variable names with
  their scope and value (secrets masked). ↑/↓ choose, Enter or Tab inserts `name}}`, Esc closes.
- Hovering a `{{name}}` in the URL bar shows its value and source scope (secret masked), or "not defined".

## Out of scope

- Importing or exporting environments (Phase 5: Postman environment files, native export with secrets
  left empty by default).
- Dynamic values beyond the existing `{{$uuid}}`, `{{$timestamp}}`, `{{$randomInt}}`.
- Scripts that set variables. Imported scripts are never run.

## Code changes

| Package | Change |
| --- | --- |
| `reqly_core` | `VariableScopeChain.explain(name)` (value and source scope) for the preview and hover; bulk edit parse and format; tests |
| `reqly_ui` | `RqVariableTable` (variables with type and masked secrets), `RqVariableAutocomplete` (overlay for `{{`), hover tooltip in `RqVariableController` fields, colour swatches |
| `reqly_app` data | Schema v3: `environments.color`; `EnvironmentRepository` (environments, variables per scope, duplicate, bulk replace); `SecretStore` interface with a keychain implementation and an in-memory one for tests; folder auth read and write |
| `reqly_app` state | `activeEnvironmentProvider` (per project, persisted), `variableChainProvider` built from the request, its folders, the active environment and globals, secrets cached in memory |
| `reqly_app` UI | Title bar switcher, `/environments` screen, Folder settings dialog, Vars tab, inherited-auth note, keychain banner, palette entries |

## Tests

- Chain building: precedence across all four scopes, nearest folder first, disabled variables skipped, secrets
  resolved from the store.
- Repository: environment CRUD, duplicate copies secrets, delete removes keychain entries, bulk edit round trip,
  migration v2 → v3.
- Secrets never in the database: after saving a secret, no table holds its value.
- Widget flows: switch environment changes the sent URL; add a secret and see it masked; autocomplete inserts a
  name; folder auth is used by a request set to Inherit.

## Risks

- **macOS keychain in the sandbox.** Unsigned debug builds can fail with errSecMissingEntitlement. The plan uses
  the classic keychain (`useDataProtectionKeyChain: false`), which works in the sandbox without a team ID. If it
  still fails, the banner in 5 applies and I report it.

## Order of work

1. Schema v3, `SecretStore`, `EnvironmentRepository` (with tests).
2. Chain building and `activeEnvironmentProvider`; sends use real variables.
3. Environments screen, switcher, palette.
4. Folder settings (auth, variables), Vars tab, inherited-auth note.
5. Autocomplete and hover.
6. Docs, `make check`, macOS build, keychain check in the built app.

## Deviations from this plan

- **All secrets share one keychain item.** The classic macOS keychain refuses to list items with their data
  (`errSecParam`, -50), so `KeychainBackend` keeps a JSON map `{key: value}` in one item named `reqly/secrets`. The
  keys inside the map are as planned (`reqly/var/<id>`, `reqly/req/<requestId>`, `reqly/tab/<tabId>`). One item
  also means one keychain access prompt.
- **Open tabs keep their request-local secrets in the keychain too** (`reqly/tab/<tabId>`), so the `open_tabs`
  table never holds a secret value. Closed tabs lose their entry.
- **⇧⌘E opens the Environments screen**, and ⌘E opens the switcher menu.
- **The variable table is `RqKeyValueEditor` with a Type column** (`typeColumn: true`) rather than a separate
  `RqVariableTable`.
- **Hover cards are on the URL bar only.** `{{` autocomplete is on the URL bar and on every key/value value cell
  (params, path variables, headers, variable tables), but not in the body editor.

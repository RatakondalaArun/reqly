# Phase 5 plan: import and export

Status: **done** (approved and built 2026-12-31; see [Deviations](#deviations-from-this-plan)). Screens: `design/prototype/Import.dc.html` (approved earlier) and
`design/prototype/Phase5.html` (new screens).

## Goal

Bring work in from Postman, OpenAPI and other Reqly installs, and take it out again, without running anything and
without leaking secrets.

## Scope

### Import

One **Import** dialog. It opens from the sidebar footer, the palette ("Import…") and ⌘O. It has two tabs:

- **cURL.** This tab is the approved screen. It parses as you type. If a JSON body field looks like a password,
  token or secret, the tab offers to move it into a request secret variable, such as `{{login_password}}`.
- **File.** Choose a file or paste its text. The format is detected from the content, not the file name.

| Format | What comes in |
| --- | --- |
| Postman Collection v2.0 and v2.1 (JSON) | Folders and requests in order, method, URL, query, path variables (`:id`), headers, bodies (raw JSON/text/XML, urlencoded, form-data with file parts as paths), auth (basic, bearer, API key, inherit, none), collection and folder variables, descriptions |
| Postman environment (JSON) | One environment; `secret` type values become secret variables |
| OpenAPI 3.0 and 3.1 (JSON or YAML) | One request per operation, grouped by tag or by path; parameters (query, header, path as `{id}` path variables); an example JSON body; servers as environments with `base_url`; security schemes as folder auth |
| Reqly export (`.reqly.json`) | Projects or folders with auth, variables, tags and requests; environments and globals |

Each import has the same steps:

1. **Parse and preview.** The dialog shows the file name, format and version, and counts. It also shows a
   **compatibility report** listing what is imported, what is kept but not run, and what is unsupported, with
   what was done instead. **Nothing is written to the database before you press Import.**
2. **Choose a target.** Collections go into a project you pick, or into a new project named after the file. A
   collection becomes a top-level folder, and its variables and auth become that folder's variables and auth.
   Environments go into the chosen project.
3. **Import.** Everything is written in one transaction. Secret values go to the keychain. A toast says what was
   imported and links to the report.

Imports keep requests in their source order, and no request is opened or sent. A name that already exists gets
" (2)" and so on. Nothing is replaced, so importing twice gives two copies.

### Kept but not run

- **Postman scripts.** Pre-request and test scripts on requests are stored with the request as read-only text.
  They appear in the request's Settings tab under "Imported scripts (not run)" and go back out in a Postman
  export. Scripts on the collection or on folders are counted in the report but not kept, because Reqly folders
  have no place for them.
- **Unsupported auth** (OAuth 1/2, Digest, Hawk, AWS, NTLM, OpenID Connect) becomes No auth and is listed by name
  in the report.
- **Postman dynamic variables.** `{{$guid}}`, `{{$timestamp}}`, `{{$isoTimestamp}}` and `{{$randomInt}}` map to
  Reqly's own. Other `{{$…}}` values stay as written and are reported.

### Export

- **Folder menu → Export…, project menu → Export project…, Environments screen → Export…** open one Export
  dialog.
- The dialog has a format choice:
  - **Reqly**, which keeps everything.
  - **Postman Collection v2.1**, for folders and projects.
  - **Postman environment**, for one environment.
- **Secret values are left out by default.** Secret variables are exported with an empty value and marked
  secret. An **Include secret values** switch asks for confirmation first and says the file will hold them in
  plain text.
- The dialog lists what will not survive in the chosen format. For example, tags are lost in Postman and a
  request's own variables become Postman request comments.
- The file is saved with the system Save dialog.

### Safety rules

- No script, imported or kept, is ever run, and no imported request is sent.
- **Files:** larger than 20 MB are refused. A file with more than 10,000 requests or nesting deeper than 32 levels
  is refused, with a message saying why.
- **OpenAPI references:** remote `$ref`s (http, file) are never fetched; each one is reported. Local `$ref`s are
  resolved with a cycle guard. Generated example bodies stop at depth 6.
- Parsing runs in a background isolate, so a large file never freezes the window.
- Errors name what is wrong and where (`item[3].request.url`) but never show variable values.

## Out of scope

- OpenAPI export and Insomnia or Bruno import (Phase 6 or later).
- Dropping a file onto the window. Opening files with Reqly from Finder.
- Syncing or re-importing changes into requests that already exist.

## Code changes

- **`reqly_core`, `import_export/`:**
  - `PostmanCollectionImporter`, `PostmanEnvironmentImporter`, `OpenApiImporter` and `ReqlyImporter`, with their
    exporters (`PostmanCollectionExporter`, `PostmanEnvironmentExporter`, `ReqlyExporter`).
  - All importers return an `ImportBundle`: a tree of folders, requests and environments with its
    `List<CompatIssue>`. `ImportBundle` uses core types only, so it is unit-testable without the database.
  - `detectFormat(text)`.
  - New dependency: `yaml` (pure Dart).
- **`RequestSpec.importedScripts`:** a list of `(event, text)`, read-only. It is serialised in `spec_json`, so
  there is no schema change.
- **`reqly_app`:**
  - `ImportRepository.apply(bundle, target)` writes one transaction, places names, and sends secrets to the
    keychain.
  - `ExportService` gathers folders, requests, variables and secrets for an exporter.
  - `features/import_export/`: the Import dialog, the Export dialog, and the report list.
  - New dependency: `file_selector`. macOS gets the `files.user-selected.read-write` entitlement.
- **`reqly_ui`:** `RqCompatReport` (coloured dot, text, note per row) and `RqFileDropZone`, a click-to-choose box
  with a paste link.

## Tests

- **Fixtures** under `packages/reqly_core/test/fixtures/`:
  - Postman 2.0 and 2.1 collections: nested folders, every body kind, every auth kind, scripts, path variables,
    dynamic variables.
  - A Postman environment with secrets.
  - OpenAPI 3.0 YAML and 3.1 JSON: tags, servers, `$ref` cycles, a remote `$ref`, security schemes.
  - A Reqly export.
- **Round trips:**
  - Reqly → Reqly is lossless.
  - Postman → Reqly → Postman keeps requests, auth, variables and scripts.
- **Limits:** too large, too deep and too many requests; malformed JSON and YAML; unknown format.
- **Secrets:** an export without the switch has no secret value; an imported secret goes to the keychain, never
  to SQLite.
- **Widget flows:**
  - Paste cURL with a password and accept the secret.
  - Import a Postman file into a new project, with the report.
  - Export a folder with and without secrets.

## Risks

- Postman files in the wild vary: v2.0 vs v2.1 URL objects, and string vs object bodies. Importers accept both
  shapes and report anything else rather than failing the whole file.
- OpenAPI specs can be very large (thousands of operations). Parsing in an isolate and building the preview from
  counts keeps the dialog responsive.
- `file_selector` needs the sandbox entitlement. Without it, the macOS dialog returns nothing; this will be
  checked in the built app.

## Order of work

1. Core importers and exporters with fixtures and tests (Postman, then Reqly, then OpenAPI).
2. `ImportRepository` and `ExportService` with database tests.
3. `reqly_ui` report and file zone; then the Import dialog (cURL and File tabs) and the Export dialog.
4. Entry points (sidebar footer, palette, ⌘O, menus), imported scripts panel, docs, macOS build check.

## Deviations from this plan

- **Scripts are kept in `RequestSpec.extras['postmanEvents']`**, not in a new `importedScripts` field. The raw
  Postman event list goes back out unchanged in a Postman export, and `extras` already round-trips through
  `spec_json`, so no model change was needed. The panel in the Settings tab reads it with `postmanScriptText`.
- **One `TransferRepository`** does both jobs planned for `ImportRepository` and `ExportService`:
  `apply(bundle, target)` and `exportFolder` / `exportProject` / `exportEnvironment`.
- **The bundle type is `Bundle`** (not `ImportBundle`) and detection is `importText(text)`, which detects and
  parses in one call.
- **Globals are merged on import:** a global the project already has keeps its value.
- **No Reqly fixture file.** The Reqly format is tested by exporting the Postman fixture and importing the result,
  with and without secrets.
- **cURL secret offer.** A JSON body field named like a credential (`password`, `token`, `api_key`, …) with a
  literal value is offered as a request secret variable; `password` becomes `{{login_password}}`.
- **Fixed on the way:** `SecretStore` told its listeners inside the import's database transaction. Provider
  rebuilds scheduled from there read the database after the transaction closed and failed. The store now notifies
  in the zone it was created in.
- **OpenAPI grouping:** a Tags / Paths choice in the preview re-parses the file.
- **The macOS file dialog was not clicked through.** The debug build has the
  `files.user-selected.read-write` entitlement (checked with `codesign`), but the dialog was not opened by hand.

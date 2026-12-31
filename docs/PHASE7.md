# Phase 7 plan: polish

Status: **built, not committed** (2026-12-31). Approved on 2026-12-31 with these answers: Windows and Linux
through GitHub Actions, with installers; no local Linux container; the new `faint` colours.
Screens: `design/prototype/Phase7.html`.

## Goal

From the approved plan: profile against the performance targets, cut memory, do an accessibility pass (focus
order, screen reader labels, contrast), build and fix Windows and Linux, and review every error message.

Exit check (from the approved plan): **targets met, or gaps documented with numbers; all three OS builds run the
phase 2–6 checks.**

## Outcome

Measured on an Apple M1, macOS 27.2, Flutter 3.50.3, release build (start-up) and profile build (frames):

| Target | Limit | Result |
| --- | --- | --- |
| Cold start to an interactive URL field | under 800 ms | **Met.** 309 ms from exec (87 ms inside the app); 322 ms with 5,000 requests |
| Idle memory | under 150 MB | **Met for the app's own memory:** 98 MB physical footprint (106 MB with 5,000 requests). The resident set is 152 MB (160 MB): it also counts about 235 MB of shared system libraries partly paged in, and a 40 MB window surface that depends on the display |
| 5,000-request tree | no dropped frames | **Not met while an accessibility client is running.** 20 to 32 of about 740 frames went over 16 ms (worst 19 to 24 ms, p90 11.2 ms, raster worst 6.4 ms). The semantics tree was on for every run on this Mac (recorded in the report). An earlier run of this phase's tree code had 0 frames over (p90 8.1 ms), but whether semantics was on then was not recorded |
| 20 MB JSON response | Pretty within 2 s, no frame over 32 ms | **Met.** 1,265 ms from Send to the Pretty view; worst build 8.7 ms, worst raster 21.4 ms |

What changed for the numbers:

- The tree builds rows lazily (`ListView.builder` with `findChildIndexCallback`), not all 5,000 at once.
- Tree rows drop their `Opacity` and border when they are not dimmed or a drop target.
- Bodies over 256 KB are pretty-printed and indexed in a background isolate (`prepareBody`). The view keeps line
  offsets in typed arrays (`RqCodeDocument`), not a list of strings. The Pretty view now goes up to 25 MB (was 5 MB).
- The URL field takes focus at launch, which it did not before.

Memory:

- Compare keeps at most 32 MB of in-memory bodies per tab and always keeps the newest; it says when older ones were
  dropped. Bodies kept on disk do not count.
- The runner keeps bodies for the last 200 rows and for every failed row. Other rows keep status, headers and size.
- Response files kept on disk (bodies over 20 MB) were never deleted. `BodyFiles` now deletes each file when no
  tab, Compare buffer or runner row holds it, deletes them all on quit, and deletes files older than a day at launch.

Accessibility:

- `faint` passes AA in both themes.
- `RqFocusRing` (2 px accent outline) on buttons, icon buttons, the tab strip, segmented controls, section tabs and
  tree rows.
- F6 and Shift+F6 move between the title bar, sidebar, tabs, request and response. Each is a `FocusTraversalGroup`.
- Labels: tree rows ("Login, POST request, 1 of 2", folders, favourites), status badges ("Status 200 OK"), diff
  lines, and every switch (`RqSwitch` needs a label).
- Layouts hold at 130% and 200% text. Animations stop when the OS asks for reduced motion.
- Tests check contrast and labelled tap targets on the workspace, Settings and Environments in both themes.
- **Not done:** VoiceOver by hand; guideline tests on the runner, import, export, codegen and Compare dialogs;
  labels on runner rows; a focus ring on palette rows (they use the list's selection highlight).

Errors: see `docs/ERRORS.md`. A failed connection through a proxy names the proxy. A rejected proxy password
fails at once with a clear message. Before, it retried until the timeout, because of a Dart `HttpClient` loop.
Every error kind has a hint.

Windows and Linux:

- The binary is named `reqly`, and shortcut labels show Ctrl, Shift and Alt there.
- The global shortcut reports that it does not work on Wayland.
- A banner appears when secret values are missing from the keychain at launch. On Windows, the plugin deletes its
  encrypted file when it cannot decrypt it.
- **Built and tested only in CI, which has not run yet** (no GitHub remote). Nothing was run on Windows or Linux
  from this Mac.

## Scope

### 1. Profiling against the targets

The targets, measured on a release (or profile) build, never claimed without a number:

| Target | Limit | How it is measured |
| --- | --- | --- |
| Cold start to an interactive URL field | under 800 ms (Apple M-series) | `tool/bench.sh`: launches the release binary with `REQLY_BENCH=1`; the app prints `REQLY_BENCH first_frame_ms=…` once the URL field has focus; the script also times from exec to that line |
| Idle memory | under 150 MB RSS | The same script: RSS from `ps` after 10 s idle, with an empty workspace and with the 5,000-request seed |
| 5,000-request tree | no dropped frames while expanding and scrolling | `integration_test/perf_tree_test.dart` in profile mode: seeds 5,000 requests in 250 folders, expands all, scrolls; records `FrameTiming`s; reports p90/p99 build and raster times and the count over 16 ms |
| 20 MB JSON response | Pretty view within 2 s, no frame over 32 ms | `integration_test/perf_body_test.dart`: a local server returns 20 MB of JSON; times from Send to the first painted line of the Pretty view; worst frame |

- `make bench` runs all four and writes a table to `docs/PROGRESS.md` (date, machine, Flutter version, numbers).
- Whatever misses a target gets fixed in this phase, or is documented with its number and the reason.
- Likely hot spots to look at first, not assumed: pretty-printing and line indexing of large bodies (move to an
  isolate if it blocks), the tree's flat list rebuild on every database event, palette ranking over every request.

### 2. Memory work

- **Compare buffer:** today 5 responses per tab, each up to 20 MB in memory (larger ones are already on disk).
  Cap the buffer at 32 MB of in-memory bodies per tab; older responses drop first; Compare says when one was
  dropped.
- **Runner:** each result row keeps its response body. Keep bodies for the last 200 rows and every failed row;
  others keep status, headers and size only, and the detail pane says the body was not kept.
- **Closed tabs:** check that a closed tab's response, spilled temp file and timers are released (temp files are
  deleted on close and at launch).
- **History list and palette index:** check they do not hold more than the visible window (history query is
  already limited to 200).
- Each change is verified with the idle-RSS number before and after.

### 3. Accessibility pass

- **Contrast (WCAG AA, 4.5:1 for text):** measured today, `faint` fails as a text colour in both themes:
  dark 3.28 on bg / 2.90 on raised, light 2.86 on bg / 2.94 on raised. Every other text token passes (lowest:
  light `success` and `warning` at 4.56 on bg). Change `faint`:
  - dark `#5D6570` → `#7D858F` (5.18 bg, 4.95 panel, 4.58 raised)
  - light `#8A929C` → `#68707A` (4.56 bg, 5.02 panel, 4.68 raised)
  - Trade-off: faint and muted get closer, so placeholder and secondary text look a little heavier. Shown in
    frame 1 for approval.
- **Focus:** every focusable control shows a visible 2 px accent focus ring (buttons, icon buttons, tabs,
  segmented controls, tree rows, switches, menu items, palette rows). Today some custom `InkWell` rows show only
  the hover tint.
- **Focus order:** title bar → sidebar (view switch, tree) → tab strip → URL bar (method, URL, star, Send, Save,
  code) → request tabs and editors → response. `FocusTraversalGroup`s per region, so Tab stays in a region and
  F6 / ⇧F6 moves between regions. Dialogs keep focus inside and return it to the control that opened them.
- **Screen reader labels:**
  - Every icon-only button has a label (from its tooltip; checked by a test over every screen).
  - Tree rows announce kind, name, method, expanded or collapsed, starred and position ("Login, POST request,
    3 of 5").
  - Tabs announce name, method, unsaved and selected. Status badges announce "200 OK", not just the colour.
  - Toasts are announced (live region), including their action.
  - Runner rows announce passed or failed; the diff view announces added and removed lines.
- **Text size:** layouts hold at 130% and 200% text scale (OS setting) without overflow: dialogs scroll, rows grow,
  long labels ellipsize with a tooltip.
- **Reduced motion:** skip non-essential animations when the OS asks.
- Checked on macOS with VoiceOver by hand; automated with Flutter's `meetsGuideline(textContrastGuideline)` and
  `labeledTapTargetGuideline` in widget tests for each screen.

### 4. Windows and Linux builds

Decided at approval: GitHub Actions for both, with installers. No local Linux container.

- **`.github/workflows/ci.yml`** (push to `main`, pull requests): format, analyze and the three test suites on
  Ubuntu. Then, on macOS 15, Windows Server 2022 and Ubuntu 22.04, a release build and the phase 2–6 flows
  (`integration_test/flows_test.dart`, under `xvfb-run` on Linux).
- **`.github/workflows/release.yml`** (tag `v<version>`, or by hand without publishing). It builds:
  - macOS: a universal `.dmg`.
  - Windows: an Inno Setup installer and a portable `.zip`, with the Visual C++ runtime bundled.
  - Linux: `.deb`, AppImage and `.tar.gz`, built on Ubuntu 22.04 for older glibc.
  - It checks that the tag matches the pubspec version and publishes a GitHub release with `SHA256SUMS.txt`.
    Signing is optional and needs secrets (`docs/RELEASING.md`).
- **Linux dependencies:** GTK 3, `libsecret` (keychain), `keybinder-3.0` (global shortcut, X11 only).
- **Title bar:** the system title bar stays on Windows and Linux, with the Reqly toolbar under it. The custom
  title bar is macOS only.
- Known risks to check on Windows: `flutter_secure_storage` keeps secrets in a DPAPI-encrypted file
    (`flutter_secure_storage.dat` in the app support folder), not Credential Manager, and it deletes that file
    if it cannot decrypt it, which would lose every secret silently; Reqly should notice and show the keychain
    banner instead. Also `\r\n` in pasted cURL; paths with drive letters in multipart file fields and import;
    `Ctrl` shortcut labels; HiDPI scaling at 125% and 150%.
  - The README says Windows uses Credential Manager. That is wrong for this plugin version and gets corrected.
- **Phase 2–6 checks as `integration_test` flows** (shared by all three OSes): quick request and cURL paste;
  save into a folder and reorder; environment switch with a secret; import a Postman file and export it; the
  runner chain against a local server; generate code; compare.

### 5. Error message review

- A table of every user-facing error in `docs/ERRORS.md`: where it appears, the text, and the hint. Each one says
  what happened, likely why, and what to do; none includes a secret value.
- Fixes found in the audit:
  - A connection error through a proxy names the target host, not the proxy. It should say "Could not connect to
    the proxy proxy.corp.local:8080" and point to Settings.
  - A 407 from the proxy is shown as a plain response. It should say the proxy refused the credentials.
  - The timeout hint mentions only the request's Settings tab; the default is now in Settings too.
  - "Too large", "too many redirects" and "file not found" have no hint.
- A test sends each error kind and checks the message and hint.

## Out of scope

- MSIX, Flatpak, Snap, arm64 Linux and Windows packages, auto-update. (Installers and optional signing moved into
  scope at approval.)
- Rebindable shortcuts, high-contrast theme, localization.
- Performance work beyond the four targets.

## Code changes

- **`tool/bench.dart`** (`make bench`): start-up and memory, written to `build/bench/startup.json`. `make perf`
  writes the frame reports to `apps/reqly_app/build/bench/`. The numbers are copied into `PROGRESS.md` by hand.
- **`.github/workflows/`** and **`packaging/`** (macOS dmg script, Inno Setup script, Linux packaging script).
- **`apps/reqly_app/integration_test/`:** the two perf tests and the phase 2–6 flows. Adds `integration_test` as a
  dev dependency.
- **`reqly_ui`:** `faint` values; a shared focus ring (`RqFocusRing`) used by the custom controls; semantics on
  `RqTreeRow`, `RqTabStrip`, `RqStatusBadge`, `RqDiffView`, `RqToaster` (live region).
- **`reqly_app`:**
  - `REQLY_BENCH` start marker in `main.dart` (prints only; no other effect).
  - `FocusTraversalGroup`s and F6 region switching in the workspace page.
  - Compare buffer byte cap; runner body retention; temp-file cleanup on tab close and at launch.
  - Linux and Windows: toolbar layout for the title bar contents; hotkey Wayland check; keychain fallbacks.
  - Proxy-aware error mapping in `reqly_core` and new hints in the response error view.

## Tests

- Contrast and labelled-tap-target guidelines on the workspace, settings, environments, runner, import, export,
  codegen and compare screens, in both themes.
- Focus order: Tab and F6 walk the regions in order; dialogs return focus.
- Text scale 2.0: no overflow on the main screens.
- Memory: the compare buffer stays under its cap; the runner drops bodies past 200 rows but keeps failed ones;
  closed tabs delete their temp files.
- Errors: each kind's message and hint, proxy refused and 407 included, no secret in any message.
- Perf tests run in profile mode and are not part of `make check` (they need a display and take minutes).

## Risks

- **Windows cannot be verified from this Mac.** Without option A or B, Windows stays "builds not checked" in
  `PROGRESS.md`, and the exit check is met for macOS and Linux only.
- **Linux in a container is arm64 under OrbStack, with Xvfb.** It shows the app builds and the flows pass, not how
  it looks on a real desktop (fonts, scaling, Wayland). That is documented, not claimed.
- **Targets may miss.** The plan allows a documented gap with numbers; a miss on cold start (for example, the
  keychain read at launch) is fixed first, because Quick Request depends on it.
- **The faint change touches every screen.** It is a token change, so it is one line per theme, but screenshots
  of both themes are reviewed before closing.

## Order of work

1. Bench script and perf integration tests; first numbers on macOS into `PROGRESS.md`.
2. Fixes for missed targets and the memory work; numbers again.
3. Accessibility: contrast token, focus ring, focus groups, labels, text scale, with tests; VoiceOver pass by hand.
4. Error message review and `docs/ERRORS.md`.
5. Phase 2–6 integration flows; Linux container build and test; Windows per the chosen option.
6. Docs, `make check`, macOS release build.

## Answers at approval

1. **Windows:** GitHub Actions, with a workflow that also builds installers.
2. **Linux:** no local container. Linux is built and tested in GitHub Actions too.
3. **Contrast:** the new `faint` values are approved.

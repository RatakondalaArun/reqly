# Reqly design

The approved UI prototype lives on a design canvas:
<https://claude.ai/artifact/NSgsQmeU6y7qYM52SUpJ89>

`prototype/` is a local copy of every screen's source (`*.dc.html`) and the canvas
layout (`canvas.json`). The files use the canvas runtime (`support.js`), so they are a
reference for markup, copy, colours and behaviour; open the canvas link to click through them.

| File | Screen |
| --- | --- |
| `Main.dc.html` | Quick Request workspace: tabs, URL bar with variable highlighting, cURL paste, command palette, save dialog, Light / Dark / Auto theme |
| `SaveFlow.dc.html` | Save request into a project and folder |
| `Import.dc.html` | cURL, Postman and OpenAPI import with compatibility report |
| `Environments.dc.html` | Environments, secret variables, precedence |
| `History.dc.html` | History with method and status filters |
| `UiKit.dc.html` | `reqly_ui` tokens and components |
| `Layout.dc.html` | Resizable, hideable sidebar; response on the right or at the bottom |
| `SidebarSearch.dc.html` | Sidebar search: field, highlighted matches, count line, empty state, history |
| `VariableEdit.dc.html` | Variable card: edit in its scope, secrets, add an undefined variable |
| `Changelog.dc.html` | Settings › About, What's new with a version picker, update toast, status bar version |
| `Splash.dc.html` | Launch screen: starting, loading, waiting for the keychain, could not start |

## Logo

A solid white R with a round counter on an indigo tile (`#5A73F5` to `#2A3CB4`, top left to bottom right).
`logo/generate.py` is the source:

- `logo/reqly-icon.svg`: the app icon on the macOS grid.
- `logo/reqly-icon-flat.svg`: full bleed, for Windows, Linux and 16 to 32 px.
- `logo/reqly-mark.svg`: the R alone.

`python3 design/logo/generate.py --assets` re-renders every app icon: the macOS AppIcon set, the Windows `.ico`
and `packaging/linux/reqly.png`. It needs `rsvg-convert`. In the app, `RqLogo` (reqly_ui) draws the same R.

## Design tokens

The source of truth in code is `packages/reqly_ui/lib/src/tokens/`. Values below match it.

### Colour

| Token | Dark | Light |
| --- | --- | --- |
| bg | `#0C0E11` | `#F3F4F6` |
| panel | `#111418` | `#FFFFFF` |
| raised | `#181C21` | `#F6F7F9` |
| line | `#22272E` | `#E3E6EA` |
| lineStrong | `#2E343C` | `#CDD2D9` |
| text | `#E6E8EB` | `#14171B` |
| muted | `#9AA2AD` | `#59616C` |
| faint | `#7D858F` | `#68707A` |
| accent | `#8EA6FF` | `#3550D8` |
| onAccent | `#0C0E11` | `#FFFFFF` |

Methods (text colour only): GET `#4ADE80` / `#15803D`, POST `#FBBF24` / `#B45309`,
PUT `#60A5FA` / `#1D4ED8`, PATCH `#C084FC` / `#7E22CE`, DELETE `#F87171` / `#B91C1C`,
HEAD `#9AA2AD` / `#4B5563`, OPTIONS `#2DD4BF` / `#0F766E`.

JSON syntax: key = accent, string `#86EFAC` / `#15803D`, number `#FCD34D` / `#B45309`,
boolean and null `#D8B4FE` / `#7E22CE`.

### Type

- UI: Inter. Title 18/600, body 13/400–500, caption 12/400, section label 11/600 uppercase.
- Code and anything typed as a request: JetBrains Mono 12.5.

### Space, radius, size

- Space: 2, 4, 6, 8, 12, 16, 20, 28.
- Radius: 4, 6, 8, 12.
- Control height: 28 (compact), 32 (default), 38 (URL bar).
- Sidebar 256 px by default, resizable from 200 to 480 px, and hideable (⌘B). Response on the right or at the
  bottom, chosen in the title bar (⇧⌘L); stacked when the request area is under 720 px. See `Layout.dc.html`.

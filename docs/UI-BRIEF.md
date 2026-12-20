# Atlas — product & UI brief (for a UI rebuild)

## What Atlas is

Atlas is a native **macOS app** (SwiftUI, macOS 14+) that finds every coding project on the Mac and shows what each one is, so a developer can jump into any project in one click. It's used by someone who works mostly on **Salesforce** projects plus **Mac apps**, with some Android, web and Python work.

It also lists every **Claude Code chat** ever run on the machine, grouped by project folder, and can resume any of them in a terminal.

Everything is local. Atlas never sends data anywhere and never reads or stores Salesforce tokens.

The rebuild is a **UI rebuild**: keep all behaviour and data below, redesign the look and layout.

---

## Tech constraints

- SwiftUI app, Swift Package (no Xcode project), built with `./build.sh`, installs to /Applications.
- macOS 14 minimum; on macOS 26 the "Liquid Glass" theme uses native `glassEffect`.
- Window: hidden title bar, traffic lights over the content (leave ~84pt free at top-left when the sidebar is hidden). Window is draggable by its background. Default 1440×900, minimum 640×560.
- Custom fonts are bundled (Space Grotesk, JetBrains Mono, Roboto Flex, Ultra, Old Standard TT, Courier Prime).
- All views read theme tokens (colours, fonts, radii, borders) from one place, so several themes can coexist. Keep that: **the redesign should be a theme system, not one hard-coded look.**

---

## Data the UI shows

### Project
| Field | Notes |
|---|---|
| name | folder or app name |
| kind | one of: Salesforce DX, Salesforce Metadata, Mac App (SwiftPM), Swift Package, Mac App (Xcode), iOS App (Xcode), Android, Gradle/Java, Flutter, React Native, Next.js, React, Electron, Vite, Node.js, Python, Go, Rust, Git Repo |
| category | All / Pinned / Salesforce / Mac Apps / Mobile / Web & Node / Python / Other (derived from kind) |
| path | shown as `~/…` |
| git branch | optional |
| last modified | shown as "5m", "3h", "2d" |
| tags | e.g. language, "Installed", framework |
| pinned | user toggle |

**Salesforce-only fields**
- Connected org: alias, username (the logged-in user), environment **PROD / Sandbox / Scratch / unknown**, instance URL, edition.
- API version.
- Counts: Apex classes, triggers, LWC, Aura, flows, objects.

**Mac-app-only fields**
- Whether the app is installed in /Applications.
- Whether the project has a `build.sh`.

### Claude Code chat
| Field | Notes |
|---|---|
| title | AI-generated or custom title, else the first prompt |
| folder | where the chat was started; chats are grouped by this |
| prompts | number of real user prompts |
| started / last active | dates |
| git branch | optional |
| cost | USD, when recorded |
| source | CLI or Claude desktop app |
| session id | UUID, used to resume |
| conversation | read-only preview: user prompts, assistant replies, tool calls collapsed to one line |

Typical volumes: ~40 projects, ~20 Salesforce orgs, ~40 chats.

---

## Screens & layout

Three columns, all responsive:

```
┌────────────┬───────────────────────────────────────┬──────────────┐
│  Sidebar   │  Header (search, sort, rescan, toggles)│  Details     │
│            ├───────────────────────────────────────┤  (inspector) │
│            │  Main content (projects or chats)      │              │
└────────────┴───────────────────────────────────────┴──────────────┘
```

**Responsive rules**
- The sidebar (236pt) auto-hides below 900pt window width. ⌘0 toggles it.
- The details panel (340pt) docks beside the content when at least ~600pt of content width remains. Otherwise it floats over the content with a dim backdrop and a close button. ⌘I toggles it.
- The card grid is adaptive (min card width ~282pt).

### 1. Sidebar
Sections, top to bottom:
1. **Claude Code** → "Chats" row with count. Opens the chats page.
2. **Library** → All Projects, Pinned, Salesforce, Mac Apps, Mobile, Web & Node, Python, Other. Each row has an icon or colour swatch and a count. Rows with 0 are hidden, except All and Pinned.
3. **Salesforce orgs** → one row per org alias with an environment label (PROD, Sandbox, ?). Production orgs are listed first. Tooltip shows the username. Clicking filters the projects to that org.
4. **Scanning** → folders being scanned (right-click to remove) and an "Add folder" button.
5. **Theme** → theme list. When a Material theme is active, also a row of seed-colour swatches plus a custom colour picker.

### 2. Header
- Sidebar toggle.
- App name.
- Search (⌘K / ⌘F), matching projects, orgs and users.
- Sort button: Recent / Name / Type. Click cycles; right-click lists all three.
- Rescan button (⌘R), with a scanning state.
- Details toggle.

### 3. Projects page (main content)
- **Stats row** (clickable, each one filters):
  - total projects
  - Salesforce orgs
  - projects pointing at production
  - Mac apps, with how many are installed
- **Category filter chips** with counts.
- **Section title** with the result count.
- **Project cards grid.** Each card shows:
  - kind (icon + label) and a pin toggle
  - an environment badge for Salesforce: PROD must be loud, Sandbox calm, Scratch distinct
  - project name (up to 2 lines) and path
  - for Salesforce: the connected username, or "not logged in · alias"
  - tags: environment, `@alias`, Apex/LWC counts, API version, language, branch, "Installed"
  - footer: time since last edit, then icon buttons for:
    - Terminal
    - Finder
    - open org in browser (opens a browser-profile picker)
    - copy org login link
    - launch app
  - a primary **Open** button. It opens the preferred editor; a split/menu offers the other installed editors.
- Card interactions:
  - Single click selects the card and shows its details.
  - Double click opens it in the editor.
  - Right-click shows the full action menu.
- **Empty states:** "Scanning your Mac…", "Nothing here", "No matches for X".

### 4. Project details (inspector)
- Big name, kind, path.
- **Metadata:** branch, last edited, tags.
- **Connected org:** alias, username, environment, instance URL, with copy buttons for the URL and the login link.
- **Salesforce stats grid.**
- **Actions:**
  - Open in each installed editor (VS Code, Antigravity, Cursor, Android Studio, Xcode; the preferred one emphasised)
  - "Claude chats (n)", which jumps to this project's chats
  - Start Claude Code here
  - Terminal, Finder, Copy path
  - Open org in browser profile, Copy login link
  - Launch app, Rebuild (`./build.sh`)
- No selection: "Pick a project" empty state.

### 5. Claude chats page (main content)
- Title "Claude chats" with a count, a "Resume in: Terminal / Ghostty" menu, and a Reload button.
- **Folder tabs:** All, plus one tab per folder (Home, Claude app workspace, each project folder), each with its count, ordered by most recent activity. Tabs wrap onto multiple lines.
- An optional filter pill "Only chats in ~/folder ×", shown when arriving from a project's details.
- **Chat rows**, newest first. Each row shows:
  - an icon: CLI (terminal) or Claude app
  - the title
  - a meta line: time ago, prompt count, branch, cost, "Claude app", and the folder when on the All tab
  - a **Resume** button
- Row interactions:
  - Single click shows the chat in the details panel.
  - Double click resumes it.
  - Right-click: Resume, Resume in each terminal, Copy resume command, Copy session id, Show transcript in Finder.
- The header search also filters chats.

### 6. Chat details (inspector)
- Title.
- Facts card: folder, started, last active, prompts, branch, cost, session id.
- Actions:
  - **Resume in Terminal**, which opens a terminal in the folder and runs `claude --resume <id>`
  - Copy resume command
  - Show transcript in Finder
- **Conversation preview** of the latest 150 messages: user bubbles on the right, assistant bubbles on the left, tool calls as small muted one-liners. Text is selectable.

### 7. Org browser-profile picker (popover)
- Lists Chrome and Brave profiles (name and email) and remembers the last one used for each org.
- If macOS blocks reading browser data, it shows an explanation and a button to open the Full Disk Access settings.

### 8. Toasts
Short confirmations at the bottom centre, e.g. "Link copied", "Resuming in Terminal", and errors such as "Session expired · run: sf org login web".

---

## Themes that exist today (keep all, restyle freely)

| Theme | Character |
|---|---|
| **Neo Brutal** (default) | cream paper, thick black borders, hard offset shadows, flat bright colours, Space Grotesk + JetBrains Mono, tilted "PROD!/SANDBOX" stickers, uppercase labels |
| **Liquid Glass** | dark, native macOS 26 glass panels, system font, Apple-style tiles, sentence case, no gradients |
| **Material (Expressive)** + **Material Dark** | Material 3 Expressive: tonal colour from a seed (7 presets plus a custom colour picker), Roboto Flex with heavy condensed display numerals, expressive shapes (cookie/clover/burst) for badges, connected button groups, pill buttons that squash when pressed, floating pill toolbar, wavy progress bar, FAB menu, flush navigation-drawer panes |
| **Vintage Cartoon** | 1930s cartoon era: sepia paper, hand-inked wobbly outlines, rubber-hose squash animations, Ultra / Old Standard / Courier fonts, rubber-stamp badges, iris transition. No film grain, flicker or scratches. |

Themes switch from the sidebar or with ⌥⌘1–5 and apply instantly to the whole window.

---

## Behaviour to preserve

- **Production safety:** anything that touches a PROD org must be visually unmistakable on cards, sidebar rows and stats.
- Salesforce cards show **who** is connected (the username), not just the alias.
- Opening an org can use a specific browser profile; copy-link is always available as an alternative.
- The project index is saved between launches and rescanned on open, so the UI must show cached results immediately with a scanning indicator.
- Keyboard: ⌘K/⌘F search, ⌘R rescan, ⌘0 sidebar, ⌘I details, ⌘O add folder, ⌥⌘1–5 themes.
- Accessibility: icon-only buttons have labels and tooltips, and text stays selectable where it's data (paths, usernames, ids).
- Narrow windows must stay usable: hide the sidebar, float the details panel, wrap chips and tabs, shorten button labels to icons.

## Out of scope / don't add
- No cloud sync, accounts or telemetry.
- Never display or store Salesforce tokens or full chat contents outside the preview.
- Don't copy any real product's branding (e.g. no Cuphead assets in the Vintage theme).

## Code map (for whoever implements it)
| File | Contents |
|---|---|
| `Sources/Atlas/Views.swift` | main window, sidebar, header, stats, cards, project details |
| `Sources/Atlas/Chats.swift` | Claude chats index, preview, resume, chats page and details |
| `Sources/Atlas/Theme.swift`, `Themes.swift` | theme tokens, shared box and button styles, theme list and picker |
| `Sources/Atlas/M3.swift`, `Dynamic.swift` | Material 3 Expressive components and seed-colour schemes |
| `Sources/Atlas/Vintage.swift` | Vintage shapes, title card, iris transition |
| `Sources/Atlas/Browsers.swift` | browser-profile picker |
| `Sources/Atlas/Scanner.swift`, `Store.swift`, `Model.swift` | detection, state, actions, data model |

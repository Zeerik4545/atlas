# Atlas

A neo-brutalist macOS app that finds every coding project on your Mac and shows what kind it is: Salesforce DX, Mac apps, Android, web, Python and more.

## Features

- **Scans** your home folder (and any folders you add) for project roots, without counting nested folders twice.
- **Salesforce projects** show the connected org alias and username, a PROD / Sandbox badge, the API version, and counts of Apex classes, triggers, LWC, Aura, flows and objects. Org details come from the `sf` CLI's local files. Atlas reads only the username, sandbox flag, instance and edition, never tokens.
- **Mac apps** show whether they're installed, and can be launched or rebuilt with `./build.sh`.
- **Filters**: by type, by org, or only projects pointed at production.
- **Actions**: open in VS Code, Antigravity or Android Studio, open the org in a chosen Chrome or Brave profile (or copy a login link), start Claude Code, open Terminal or Finder, copy the path.
- **Claude Code chats**: every Claude Code session on the Mac, in folder tabs, with a read-only preview and one-click resume in Terminal or Ghostty. Only titles and dates are cached.
- **Themes**: Neo Brutal, Liquid Glass (Apple's native macOS 26 sidebar, toolbar, search and inspector, dark) and Vintage Cartoon (1930s film look). Sidebar › Theme, or ⌥⌘1–3.
- **Responsive layout**: the sidebar auto-hides and the details panel floats over the cards in narrow windows.

## Build

Needs macOS 14+ and the Swift toolchain (Command Line Tools are enough).

```sh
./build.sh        # builds, signs ad hoc, installs to /Applications/Atlas.app and launches it
```

`.build/release/Atlas --dump` prints what the scanner detects.

Shortcuts: ⌘K / ⌘F search, ⌘R rescan, ⌘0 sidebar, ⌘I details, ⌘O add folder.

## Fonts

Bundles Space Grotesk, JetBrains Mono, Old Standard TT and Courier Prime (SIL Open Font License 1.1, see `Fonts/OFL-*.txt`) and Ultra (Apache License 2.0, see `Fonts/LICENSE-Ultra.txt`).

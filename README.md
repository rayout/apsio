# Apsio

A native macOS app launcher with a customizable grid, nested folders, and keyboard shortcuts.

[Website](https://rayout.github.io/apsio/) · [Download for Mac](https://github.com/rayout/apsio/releases/tag/v0.4.1) · [Русский](README.ru.md)

![Apsio on macOS with a custom Everyday page and a Studio folder](docs/assets/grid.jpg)

## Getting started

Apsio runs on macOS 14 Sonoma or later. Download the [universal ZIP](https://github.com/rayout/apsio/releases/download/v0.4.1/Apsio-0.4.1-universal.zip), unzip it, and move Apsio to Applications. Open it once, then click the nine dots in the menu bar whenever you need the grid.

The ZIP contains both Apple silicon and Intel binaries. This build is ad hoc signed and hasn’t been notarized by Apple. macOS may block an app downloaded from the internet. You can [build it on your Mac](#build-from-source) with Apple’s Command Line Tools.

## Arrange your apps

- Drag an app onto another to make a folder. Give it a name, color, and emoji. Drag folders into other folders to group related tools.
- Drag an icon to a tile’s edge to move it. Leave an empty cell between groups or add a new page and give it a name.
- Pin favorites to keep them in reach across pages. Move apps you seldom open to **Rarely Used**. You can still find them in search.
- Drop a local document onto an app to open it there. The receiving app decides which formats it supports.
- Choose **Export Layout** from the ••• menu to keep a backup. Imports require confirmation and can be undone.

The screenshots use a sample layout with built-in Mac apps. Your grid starts with the apps on your Mac.

## Keyboard shortcuts

| Action | Keys |
| --- | --- |
| Select and launch an app | Arrow keys, then Return |
| Search | ⌘ F or start typing |
| Jump from a search result to its place in the grid | ⌘ Return |
| Move the selected icon | ⌥ ← or ⌥ → |
| Create a folder from the selection | ⌘ N |
| Switch between Home, All Apps, Rarely Used, and New Apps | ⌘ 1 through ⌘ 4 |
| Undo or redo a layout change | ⌘ Z or ⇧ ⌘ Z |
| Refresh the app list | ⌘ R |
| Open Settings | ⌘ , |
| Go back or hide the grid | Esc |
| Quit | ⌘ Q |

Set a global shortcut under **Settings → General**. It starts off and works while Apsio is running. If another app intercepts your keystroke, use the dropdown to choose the keys. Apsio checks conflicts that macOS exposes. Commands inside other apps may still overlap.

The menu bar icon is optional. If you hide both icons and turn off the shortcut, reopen Apsio from Applications. The same window comes back. Closing the window keeps the app running.

## Appearance and privacy

Choose light, dark, or system appearance. Adjust the accent, icon size, and spacing by changing the number of rows and columns. The interface supports English, German, Russian, and Spanish.

Your layout lives in `~/Library/Application Support/Apsio/layout.json`. Preferences are stored separately in UserDefaults. The app leaves the original bundles in place and keeps Spotlight and system gestures unchanged. It has no accounts, analytics, or cloud sync.

## Build from source

Use Apple’s Command Line Tools with Swift and the macOS 15.4 SDK or newer. The build uses system frameworks only. Quit any running copy before rebuilding.

```sh
git clone https://github.com/rayout/apsio.git
cd apsio
./build.sh
open ./Apsio.app
```

The default build targets your Mac. To build for both CPU architectures, run `./build.sh --universal`. It writes a ZIP to `.build/distribution/` and prints its SHA-256 checksum.

## Tests

```sh
./test.sh
./test.sh --window
```

The first command tests the model in a temporary directory. The second also runs an isolated AppKit build in an active macOS desktop session. It tests relaunching, window visibility, layout persistence, and opening a test document. A shortcut test briefly registers two available key combinations and releases them. It sends no global keystrokes.

See the [design and test plan](SPEC.md) for implementation details.

## Contributors

[rayout](https://github.com/rayout) · [OpenAI Codex](https://github.com/codex)

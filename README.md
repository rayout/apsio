# Apsio

A native macOS app launcher with a customizable grid, nested folders, and keyboard shortcuts.

[Website](https://rayout.github.io/apsio/) · [Download for Mac](https://github.com/rayout/apsio/releases/tag/v0.5.3) · [Русский](README.ru.md)

![Apsio on macOS with a custom Everyday page and a Studio folder](docs/assets/grid.jpg)

## Getting started

Apsio runs on macOS 14 Sonoma or later. Open the [universal DMG](https://github.com/rayout/apsio/releases/download/v0.5.3/Apsio-0.5.3-universal.dmg), drag Apsio to Applications and eject the disk image. You can also download the [ZIP](https://github.com/rayout/apsio/releases/download/v0.5.3/Apsio-0.5.3-universal.zip). Open Apsio once, then click the nine dots in the menu bar whenever you need the grid.

Both downloads contain the same app for Apple silicon and Intel. This build is ad hoc signed and hasn’t been notarized by Apple. macOS may block an app downloaded from the internet. You can [build it on your Mac](#build-from-source) with Apple’s Command Line Tools.

## Arrange your apps

- Drag an app onto another to make a folder. Drag folders into other folders to group related tools.
- Right-click a folder and choose **Edit Folder…**. Pick one of 16 two-tone icons or 20 emoji, type a symbol, or use **Image** to choose or drop a local file. With **Auto**, the icons follow the Apsio accent. Choosing a swatch sets a fixed color for that folder. **Fit** keeps the entire image. **Fill** crops it to the center. **Show contents** restores the app mosaic.
- Drag an icon to a tile’s edge to move it. Leave an empty cell between groups or add a new page and give it a name.
- **Rarely Used → Suggestions** lists apps last opened at least 30, 60 or 90 days ago. Running apps, favorites, recent additions and apps with unknown usage dates stay out. Nothing moves automatically. Drop an icon on **Rarely Used** to move it to the **Manual** list. Search still finds it.
- **New Apps** shows apps added in the last 7, 14 or 30 days, newest first. Moving or updating a known app keeps its original date. Use ⌘R to rescan immediately.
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

On Macs with Apple’s Apps launcher, choose **Settings → General → Apps in the Dock → Configure**. Preview the change, then click **Replace with Apsio** to pin the current copy in the Apps slot. The Dock briefly restarts. Install Apsio in Applications first. The pin stays after quitting, even in No icons mode. Use **Restore Apps** in the same panel before uninstalling. Apsio restores the original icon at the pin’s current position and keeps other changes. Resetting the app’s preferences leaves the Dock alone.

This only changes the Dock icon. ⌘Space, trackpad gestures and ⌘1 inside Spotlight still use macOS. To open Apsio directly from the keyboard, set a separate shortcut.

The menu bar icon is optional. If you hide both icons and turn off the shortcut, reopen Apsio from Applications. The same window comes back. Closing the window keeps the app running.

## Appearance and privacy

Choose light, dark, or system appearance. Adjust the accent, icon size, and spacing by changing the number of rows and columns. The interface supports English, German, Russian, and Spanish.

In **Settings → Appearance**, turn on **Compact header** to put search and navigation on one line. Hover over a button to see its name.

In **Settings → Motion**, pick Auto, Smooth, Quick, or Off. You can control window opening, page turns, folders and sections, and the settings and editor panels separately. Turning motion off keeps your choices. Reduce Motion in macOS pauses all four effects.

### Updates

In **Settings → Updates**, choose **Check now** or enable automatic checks. By default, Apsio makes no update requests. If enabled, Apsio checks the [latest stable GitHub release](https://github.com/rayout/apsio/releases/latest) once a day while running. The check sends no layout, app list, or user ID. GitHub receives the connection's IP address.

A small dot by Settings marks a new version. Viewing Updates clears the dot for that version. Use **View on GitHub** to read the release notes and download the DMG or ZIP. Quit Apsio and replace your copy to install it. Apsio never downloads or installs a release in the background.

### Responsiveness

Apsio keeps your layout ready while the window is hidden. After a minute, reopening the launcher starts a background check for newly installed and removed apps. You can keep typing or rearranging icons while it runs. Press ⌘R for an immediate refresh.

The launcher reuses grid cells and trims image caches after 15 seconds out of view. If macOS signals memory pressure, Apsio can also release a hidden grid and restore it on the next launch. A folder editor with unfinished changes stays in memory.

### Local data

Apsio accepts PNG, JPEG, HEIC, TIFF, WebP and GIF images up to 32 MB and 100 megapixels. It uses the first frame and keeps a thumbnail up to 192 pixels across. The source can be moved or deleted. Exported layouts include these thumbnails, so check the images before sharing a backup. The original filenames, paths and photo metadata stay out of the export.

Your layout lives in `~/Library/Application Support/Apsio/layout.json`. A separate `app-dates.json` keeps a bundle identifier, an added date when available and the last successful launch through Apsio. Suggestions also use the last-used date macOS reports. Apsio checks whether a candidate is running without monitoring windows. Dates stay on this Mac and are excluded from layout exports. Preferences are stored separately in UserDefaults. The app leaves the original bundles in place and keeps Spotlight and system gestures unchanged. It has no accounts, analytics, or cloud sync.

## Build from source

Use Apple’s Command Line Tools with Swift and the macOS 15.4 SDK or newer. The build uses system frameworks only. Quit any running copy before rebuilding.

```sh
git clone https://github.com/rayout/apsio.git
cd apsio
./build.sh
open ./Apsio.app
```

The default build targets your Mac. To build for both CPU architectures, run `./build.sh --universal`. It writes a ZIP to `.build/distribution/` and prints its SHA-256 checksum.

### Disk image

Run `./build.sh --dmg` on macOS to create `Apsio-0.5.3-universal.dmg` in the project folder and a ZIP of the same bundle in `.build/distribution/`. Packaging needs Python 3 with pip and installs the pinned packaging tools into `.build/dmg-python` on first use. Open the image, drag Apsio to Applications and eject the volume. This local build is ad hoc signed. A DMG alone does not provide Developer ID signing or Apple notarization.

## Tests

```sh
./test.sh
./test.sh --window
```

The first command tests the model in a temporary directory. The second also runs an isolated AppKit build in an active macOS desktop session. It tests relaunching, window visibility, layout persistence, and opening a test document. A shortcut test briefly registers two available key combinations and releases them. It sends no global keystrokes.

Run `./benchmark.sh` to measure search and layout operations on synthetic catalogs of 250 and 1,000 apps. Use `./benchmark.sh --window` in a desktop session to also measure a real window with built-in apps and motion turned off. It uses a temporary layout and reports the process footprint in MiB. The first display time includes catalog discovery and the initial layer commit, excluding process startup. The final pressure check calls Apsio’s own cleanup handler without inducing system memory pressure.

Run `./test.sh --icons` to exercise the editor in one isolated window and capture its appearance in `.build/Icons*.png`.

Run `./test.sh --smart` for the two smart sections or `./test.sh --updates` for update checks. Both use local fixtures without network access or app launches.

See the [design and test plan](SPEC.md) for implementation details.

## Contributors

[rayout](https://github.com/rayout) · [OpenAI Codex](https://github.com/codex)

# Apsio 0.4.1

Apsio is for people who remember where they put an app. Its main view is a grid of Mac applications. Opening an app takes a click or Return. The window hides on success. A missing app leaves the grid open with a message and a way to refresh.

## Behavior

- Home and Rarely Used preserve manual order. New apps appear at the end of Home. All Apps is alphabetical. New Apps uses the date a bundle was added within the last 30 days, with its creation date as a fallback.
- Search includes the contents of folders and Rarely Used. Exact names come first, followed by prefix and substring matches. Command-Return reveals the selected item in context.
- Folders can nest. Dragging to an icon’s center starts folder creation. Dropping beside it inserts an item. Disbanding a folder preserves the order of its contents.
- Each installed copy has one position. Favorites refer to those apps. Empty cells and page names persist. Page boundaries adapt to grid size.
- Group moves count as one edit. Undo and redo retain up to 30 changes in the current session. Locking the layout prevents manual edits and imports.
- The window starts at 912 × 638 points. The default grid has eight columns and four rows. The user can set 5–10 columns, 3–6 rows, icons from 52 to 80 points, and optional labels.
- Light, dark, and system appearance apply to the grid, folder editor, and settings. The seven accents include lime (#C9F745 in dark mode and #4B690D on light surfaces).
- The menu bar icon is on by default. The other modes show both the Dock and menu bar icons or hide both. Opening the same bundle always brings back one window.
- Shortcut registration and launch at login are opt-in. The app does not change system gestures or Spotlight, install apps, monitor windows, track usage, or sync data.

## Architecture

| Responsibility | Implementation |
| --- | --- |
| App lifecycle | SwiftUI and AppKit in `Sources/App`. Application owns the window, menus, and keyboard routing. SystemActions uses NSWorkspace and SMAppService. |
| Shortcut conflicts | Check system assignments with CopySymbolicHotKeys and attempt exclusive Carbon registration. Keep the current binding until the new one succeeds. Local commands in other apps may be invisible to these APIs. |
| Discovery | `Sources/Core/Catalog.swift` scans /Applications, ~/Applications, /System/Applications, and /System/Library/CoreServices/Applications up to five levels deep. It skips nested bundle contents and background services. |
| Layout | Layout and Session manage the folder tree, pages, search, and selection. Bundle paths distinguish copies. A unique matching bundle identifier can restore a moved app’s position. |
| Storage | Store validates version, tree membership, and uniqueness before atomic JSON writes. An unreadable existing file stays intact. Exports use app identifiers in place of absolute paths. Imports validate tree structure and have a 16 MB limit. |
| Preferences | UserDefaults stores appearance and shortcut settings separately from the layout. English, German, Russian, and Spanish strings live in `Resources/*.lproj`. User-entered names stay intact when changing languages. |

## Test plan

1. Build on a clean checkout. Launch Apsio from Finder. Open one selected app and verify the grid hides. Reopen it and check that search starts empty.
2. Run `./test.sh` for model invariants, invalid input, moves, persistence, duplicate bundles, and storage errors.
3. Run `./test.sh --window` in an active desktop session. Check the images in `.build/`. The test bundle uses a temporary layout and built-in apps only.
4. Switch languages and themes. Verify settings, the grid, the folder editor, menu commands, and error messages. Restart and confirm that names, order, and Rarely Used survive.
5. Turn off the shortcut, hide both icons, and close the window. Reopen the same bundle and verify one window, settings access, and quit. Also test a cold launch.
6. Test a conflicting shortcut and a free one. Check that the existing binding survives a failed change. Verify login behavior separately in a test account.
7. Test a file drop, export and import through the macOS panels, a missing app, and recovery after a failed save. Check the universal ZIP on both processor families before claiming runtime support on both.

To generate the English website screenshots, run `./build.sh --window-tests`, then `open -n -W .build/WindowTests.app --args --site-screens`. The images are written to `.build/Site-*.png`. The static site in `docs/` uses relative URLs and needs no JavaScript build step.

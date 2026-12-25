# Apsio 0.7.0

Apsio is for people who remember where they put an app. Its main view is a grid of Mac applications. Opening an app takes a click or Return. The window hides on success. A missing app leaves the grid open with a message and a way to refresh.

## Behavior

- Home and the Manual list preserve user order. Fresh layouts start with an empty Manual list. Existing layouts retain every placement. New apps appear at the end of Home. All Apps is alphabetical.
- Rarely Used offers non-destructive suggestions based on the later of the last successful Apsio launch and the macOS last-used timestamp. The oldest eligible apps appear first. Exclude unknown dates, running apps, favorites, manual folders and recent additions. Thresholds are 30, 60 and 90 days.
- New Apps uses a 7, 14 or 30 day window. The first scan uses the directory-added date with creation date as a fallback. Later scans identify new bundles by first discovery. Same-ID moves and updates preserve dates. System apps and manually hidden items are excluded.
- Search includes applications, folders, Rarely Used and links on visible pages. For queries of two or more characters, try the same physical keys in Russian and English. Rank literal names and prefixes first, then corrected names and prefixes, then other substrings. List each target once. Only show the alternative spelling when it explains the selection. Keep the query and system input source unchanged. Command-Return reveals the selected item in context.
- Recents shares the Favorites strip on Home and shows up to four distinct successful Apsio launches, newest first. Exclude missing apps, pinned apps and the Manual list including nested folders. Keep the exact copy when duplicate bundles exist. Settings → Grid can hide Recents. This switch is independent of New Apps and launch frequency. Use the existing local dates cache without subscribing to external app launches.
- Folders can nest. Dragging to an icon’s center starts folder creation. Dropping beside it inserts an item. Disbanding a folder preserves the order of its contents.
- A folder shows an automatic mosaic, a single symbol, a bundled illustration, or a local picture. Switching tabs preserves the current choice. The preview, nested folder, grid, search and drag representations use the same style. Save commits one edit. Cancel and invalid files preserve the original.
- Each installed copy has one position. Favorites refer to those apps. Empty cells and page names persist. Page boundaries adapt to grid size.
- Group moves count as one edit. Undo and redo retain up to 30 changes in the current session. Locking the layout prevents manual edits and imports.
- The window starts at 912 × 638 points. The default grid has eight columns and four rows. The user can set 5–10 columns, 3–6 rows, icons from 52 to 80 points, and optional labels.
- Light, dark, and system appearance apply to the grid, folder editor, and settings. The seven accents include lime (#C9F745 in dark mode and #4B690D on light surfaces).
- The optional compact header combines navigation and search in one row. It frees 58 points for the grid and preserves the configured row and column counts.
- Motion defaults to Auto. Smooth and Quick adjust the duration of four independent effects. Off and the macOS Reduce Motion setting take precedence over individual switches. Typing in search always updates results immediately.
- Update checking is opt-in. The app checks at most once per 24 hours while running, or on demand. An unread stable release adds a dot to Settings until the user views Updates. The release page opens on GitHub only after a click. No installer, background downloads, notifications, or modal prompts.
- The menu bar icon is on by default. The other modes show both the Dock and menu bar icons or hide both. A macOS reopen request shows the existing window when it is hidden, minimized or behind another app. Reopening the focused launcher orders out its window and preserves any editor draft. A global shortcut and a left click on the menu bar icon use the same toggle. Explicit Show and Settings commands always reveal the window. A second copy forwards a reopen request to an already launched instance before reading the layout.
- Both headers accept a click anywhere on the back arrow, the gap or the current folder name. A nested folder retains a separate shortcut to Home. On opening a text editor, the first input takes focus after the menu closes. Website editors focus the address.
- Shortcut registration and launch at login are opt-in. The app does not change system gestures or Spotlight, install apps, monitor windows, or sync data.

The optional Apps replacement affects the pinned Dock tile only. It leaves the Spotlight application browser, its ⌘1 filter, system gestures and ⌘Space intact. The user previews and confirms either direction in General. A pin stays after quitting regardless of activation policy. Closing the preview, quitting, and resetting preferences never edit the Dock.

## Home

The grid is usable immediately with no additional tab or content. Add exposes groups, website shortcuts and built-in widgets for the current page. Command-N still creates a folder. Dragging a grid icon onto a group creates a reference and keeps the original. Command-Return on a website search result opens the page containing it. Hiding Home additions removes their links from search and leaves both the manual grid and optional boards intact.

- A page with additions scrolls vertically. The grid retains its normal capacity, so adding a widget never pushes an icon onto another page. Page keys and horizontal swipes continue to turn pages. Arrows move between group shortcuts and the grid, preserving the column where possible. A single widget uses an 84-point strip. Two to four widgets use 136-point cards.
- Disks is opt-in per Home page or board. Read the startup disk and browsable local volumes under `/Volumes` off the main thread. Show free space, total capacity and a free-space bar. Automatic selection prefers external storage. A manual selection waits when it is unavailable. Revalidate the mount before opening Finder or requesting ejection. Ejection requires a removable external volume and explicit confirmation. No forced unmount, file indexing, network probing or background polling.
- Changes to Home and the grid share chronological undo and redo. Optional boards keep their own history. Hide and show keep saved content intact. Default blank pages have no visual footprint. A damaged Home file leaves the grid usable and offers a retry without overwriting the original.

### Launch frequency

Manual order is the default. The user can opt into a 7, 14 or 30 day rolling period from Home or Grid settings. Count only successful app opens requested through Apsio while enabled, including document opens. Each app bundle has an independent history. Websites, failed requests and system last-used dates never increment this count. A previous single last-opened date cannot supply past frequency.

At presentation, after a launch and on changes to the period or catalog, count timestamps later than the cutoff and no later than now. One day means 86,400 seconds. Sort top-level apps by descending count, retaining manual order for ties. Fill the existing app slots in that order. Folder slots, empty spaces and manual placement on disk stay unchanged. Search and All Apps retain their usual ordering. Manual mode stops recording new events and reveals the saved positions immediately.

## Boards

A board puts a few useful links and apps next to a clock, a week strip, a note or a disk. People who only use the launcher keep the existing four tabs. Show boards starts off. Enabling it in Grid opens a fifth tab with a clean first page. Turning it off removes the tab, menu entry, search results and in-memory board data. Existing boards remain on disk.

- Click a group’s plus button to add a site or app. A browser drop creates a draft for review. A website opens in the default handler only on activation. Apps are references to installed bundles, with a fallback after an unambiguous move. An unavailable app keeps its shortcut and offers refresh.
- Groups stay expanded. Create, rename, reorder, and confirm deletion of groups and pages. Move shortcuts by dragging within a page or via the context menu across pages. Keep at least one group per page and one page per book. Layout lock protects boards too. Board undo and redo keep the last 16 edits separately from grid history.
- Command-5 opens the tab. Page Up, Page Down, horizontal swipes, page indicators and the title menu switch pages. Scroll vertically for additional rows. Arrow keys move between shortcuts. Command-N opens the site editor. Command-Return saves a note or reveals a website from search. A page may be pinned as the initial view.
- Each page has an ordered subset of four built-in cards. Clock and Calendar open their corresponding macOS apps. The note holds up to 500 characters, persists when hidden and stays out of search. Disks can be added from the widget menu. Cards follow the selected appearance, language and accent. Clock and week refresh by the minute without calendar read access. Apple's public WidgetKit API does not expose a host for third-party widgets. The widget menu includes offline instructions for Notification Center (Fn-N) and a link to Apple's Mac and iPhone widget guide.
- Accept HTTP and HTTPS links without credentials. Default to HTTPS for addresses without a scheme. Name and domain enter the search index. A site starts with a monogram. A local image can be imported and resized using the folder artwork path. A separate button explicitly requests the site's icon over HTTPS. Only the origin's `/favicon.ico` is fetched. The ephemeral session rejects redirects and uses no cookies, credentials or shared cache. Accept up to 512 KiB and 2048 × 2048 pixels and render a PNG up to 192 px. Keep the link usable after an error.

## Architecture

| Responsibility | Implementation |
| --- | --- |
| App lifecycle | SwiftUI and AppKit in `Sources/App`. Application owns the window, menus, and keyboard routing. SystemActions uses NSWorkspace and SMAppService. |
| Dock | DockLauncher reads the current user's persistent-apps key on demand, matches the system Apps tile by path and bundle ID and retains only that tile for undo. A confirmed change checks the latest array, writes one replacement, verifies it and asks the current session’s Dock to restart. Restore requires the same tile ID and Apsio target. Managed, ambiguous and transient cases stop without changing the Dock. |
| Shortcut conflicts | Check system assignments with CopySymbolicHotKeys and attempt exclusive Carbon registration. Keep the current binding until the new one succeeds. Local commands in other apps may be invisible to these APIs. |
| Discovery | `Sources/Core/Catalog.swift` scans /Applications, ~/Applications, /System/Applications, and /System/Library/CoreServices/Applications up to five levels deep. It skips nested bundle contents and background services. |
| App dates | AppDates caches added and last successful launch dates per bundle ID in a separate local JSON file. Its optional rolling history is pruned to the last 30 days when updated. Spotlight metadata stays in memory. The cache and computed lists never enter layout history or exports. |
| Layout | Layout and Session manage the folder tree, pages, search, and selection. Bundle paths distinguish copies. A unique matching bundle identifier can restore a moved app’s position. |
| Home and boards | `Boards.swift` validates versioned books with stable UUIDs and atomic writes to `home.json` and `boards.json` in the support directory. The two files load independently. The 8 MB cap bounds storage. A failed read leaves the file untouched. Board content stays out of grid exports and layout imports. `BoardSession.swift` handles drafts, navigation and history. `SiteIcon.swift` handles explicit icon requests. Board views and menus live in `Sources/App`. |
| Folder artwork | `FolderStyle` keeps the legacy symbol and color fields and adds optional artwork. The 16 presets use stable keys and Core Graphics paths drawn by FolderMark. The cache key includes the resolved accent. Auto uses the current app accent without storing its value in the layout. A folder-specific color takes precedence. Photos and emoji keep their own colors. ImageIO reads the first frame off the main thread, applies orientation and renders an sRGB PNG up to 192 px. The resulting pixels and fit preference are embedded in the layout. No original paths, bookmarks or camera metadata are stored. |
| Storage | Store validates version, tree membership, and uniqueness before atomic JSON writes. An unreadable existing file stays intact. Exports use app identifiers in place of absolute paths. Imports validate tree structure and have a 16 MB limit. |
| Updates | `Sources/Core/Updates.swift` requests `rayout/apsio/releases/latest` over HTTPS in an ephemeral session. It rejects redirects, drafts, prereleases, malformed tags and any mismatch with the official tag URL. Numeric comparison happens locally. Attempt time, last success, release tag and last seen version live in UserDefaults. |
| Preferences | UserDefaults stores appearance and shortcut settings separately from the layout. English, German, Russian, and Spanish strings live in `Resources/*.lproj`. User-entered names stay intact when changing languages. |

## Performance

- Discovery reads metadata with at most four concurrent workers. Reopening after 60 seconds starts a background refresh. Concurrent requests share the same scan. Results are applied on the main actor using the latest language and layout. An explicit load invalidates an older scan.
- Sessions index available items, parent links, app IDs and folder order in memory. The first search builds case- and diacritic-folded keys. Language, catalog and layout changes invalidate the corresponding data. Search results preserve exact, prefix and substring priority.
- The grid reuses cells across pages. A separate keyboard cursor updates selection and hints. After 15 seconds hidden, image caches are cleared. On a memory warning, a hidden, non-modal window without an active drag can release its view hierarchy. The same window, session and shortcut survive.

## Test plan

1. Build on a clean checkout. Launch Apsio from Finder. Open one selected app and verify the grid hides. Reopen it and check that search starts empty.
2. Run `./test.sh` for model invariants, invalid input, moves, persistence, duplicate bundles, and storage errors.
3. Run `./test.sh --window` in an active desktop session. Check the images in `.build/`. The test bundle uses a temporary layout and built-in apps only.
4. Switch languages and themes. Verify settings, the grid, the folder editor, menu commands, and error messages. Restart and confirm that names, order, and Rarely Used survive.
5. Turn off the shortcut, hide both icons, and close the window. Reopen the same bundle and verify one window, settings access, and quit. Also test a cold launch.
6. Test a conflicting shortcut and a free one. Check that the existing binding survives a failed change. Verify login behavior separately in a test account.
7. Test a file drop, export and import through the macOS panels, a missing app, and recovery after a failed save. Check the universal ZIP on both processor families before claiming runtime support on both.
8. Toggle the compact header on Home, in a folder, and during search. Verify drop targets and keyboard access. Check both paging directions, fast reversals, opening the window during a fade, disabling individual effects, and preference restoration after a restart. Check macOS Reduce Motion in a test account.
9. Run `./test.sh --updates` for scheduling, malformed responses, offline behavior, version comparisons, and read state. In the window test, a synthetic release exercises the badge without contacting GitHub. Verify the real endpoint with Check now in a local build.

10. Run `./test.sh --smart`. Check stale dates on a running or favorite app, successful and failed launches, date preservation on update, and the independence of Manual and Suggestions. Check exact sliding cutoffs, stable ties, legacy data, failed launches, persistence and restoring the manual grid.
11. Build with `./build.sh --dmg`, verify the image, mount it read-only and copy the app to a temporary directory. Verify the architectures, signature, Applications symlink and displayed version. A separate clean Mac is required to evaluate first launch of a quarantined download.

12. Run `./test.sh --dock` for isolated preference tests. The window test uses a mock Dock domain and never restarts the real Dock. In a separate macOS test account with Apps pinned, confirm the preview, click the replacement with Apsio open and closed, verify ordinary Spotlight, move the pin, and restore Apps. Check that other icons stay put.

13. Run `./test.sh --icons` in a desktop session. Check the generated `.build/Icons*.png` previews, the 16 icons in all seven accents, fixed folder colors, Auto, emoji, picture fitting, a cancelled system dialog, an AppKit drop, an invalid file, deleted originals, portable backups, undo and redo. Manually try a Finder drop, a file picker cancellation and a rotated HEIC.

14. Run `./benchmark.sh --window` in a desktop session. Compare release-optimized builds on the same Mac. Record the first and subsequent searches, page and arrow timings, the first layer commit and physical footprint after repeated interaction, hiding and resuming. The isolated window tests also exercise the pressure handler with a visible window, a hidden window and a draft open.

15. Run `./test.sh --boards` for Home and board persistence, validation, search, unavailable apps, error isolation, cancellation, history and disabled state. Run `./test.sh --board-window` for clicks, keyboard navigation, URL and shortcut drops, widget actions, theme and language changes, and a cold restart. Use the snapshots under `.build/Boards*.png` for visual checks. These tests use private fixtures and capture open requests in memory. An optional `--board-favicons` argument to the board window fixture permits live HTTPS icon requests to Apple Developer and GitHub.

16. Run `./test.sh --home-window`. Use a fresh layout without Boards. In both headers, check the arrow, gap, folder name and trailing padding for a return to the parent with the folder selected. Open Add on Home, edit a note, drag an app to a group, activate a website, navigate into the last grid row and switch pages. Locate a link from search. Change the rolling period using the native menu. Hide Home additions and return to Manual. Compare the layout byte for byte with the original. Check `.build/Home*.png` for standard and compact headers, both themes, single widgets and multiple cards.

17. Run `./test.sh --reopen` in the desktop session. Send macOS open requests to the same test bundle with a foreground window, a minimized window, hidden icons and no shortcut. Verify that only one launcher window exists, an editor draft survives, and bringing the app forward from the background shows it. Check the same behavior when launching a second copy from a different path. Separately test a device configured with Open Application if available.

18. Run `./test.sh --editor-focus`. Create a group from the Add menu and type without clicking. Repeat with a website address, app search, note, folder, Home page, board page and board group. Confirm the editor receives the keystroke, the launcher search stays empty and Esc leaves the original layout intact.

19. Run `./test.sh --features` and `./test.sh --features-window`. Check both keyboard directions, literal-match priority, the selected hint, Return and Command-Return. Open a recent app, disable Recents, reload preferences and compare the manual grid. Confirm that a specific volume stays selected across language and theme changes. Test cancel, eject and disconnect using the window fixture. Inspect `.build/Feature*.png`. The fixture intercepts Finder and ejection requests.

The Home window test also generates the localized `.build/HomeSite*.jpg` captures. For the localized website gallery and both 40-second films, follow the [capture and export guide](Tools/Film/README.md). To generate the other English screenshots, run `./build.sh --window-tests`, then `open -n -W .build/WindowTests.app --args --site-screens`. The images are written to `.build/Site-*.png`. The static site in `docs/` uses relative URLs and needs no JavaScript build step.

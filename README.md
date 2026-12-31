# Apsio

A native macOS app launcher with a customizable grid, nested folders, keyboard shortcuts and an optional four-finger trackpad gesture.

[Website](https://rayout.github.io/apsio/) · [Download for Mac](https://github.com/rayout/apsio/releases/tag/v0.9.0) · [Русский](README.ru.md)

![Apsio on macOS with a custom Everyday page and a Studio folder](docs/assets/grid.jpg)

## Getting started

Apsio runs on Apple silicon and Intel Macs with macOS 14 Sonoma or later. Both downloads contain the same app.

1. If Apsio is running, bring its window to the front and press **⌘Q**.
2. Open the [DMG](https://github.com/rayout/apsio/releases/download/v0.9.0/Apsio-0.9.0-universal.dmg) or extract the [ZIP](https://github.com/rayout/apsio/releases/download/v0.9.0/Apsio-0.9.0-universal.zip). Drag **Apsio** to **Applications**. If you used the DMG, eject it.
3. Double-click **Apsio** in **Applications**. Click the nine dots in the menu bar to show or hide the grid.

### If macOS can’t verify Apsio

This build is ad hoc signed and hasn’t been notarized by Apple. Follow these steps only if you trust your copy and downloaded it from the [official Apsio release](https://github.com/rayout/apsio/releases/tag/v0.9.0). **If macOS reports damage or malware, stop and leave the app closed.**

1. Try to open Apsio from **Applications**, then dismiss the verification alert.
2. Go to **System Settings → Privacy & Security**. Scroll to **Security** and find **Apsio**.
3. Choose **Open Anyway** for Apsio. If you see **Open** first, click it. Confirm in macOS when prompted.

The button is available for about an hour after a blocked attempt. If it has expired, try opening Apsio again. See [Apple’s guide](https://support.apple.com/en-us/guide/mac-help/mh40616/mac) or [build Apsio from source](#build-from-source).

## Arrange your apps

- Drag an app onto another to make a folder. Drag folders into other folders to group related tools.
- Right-click a folder and choose **Edit Folder…**. Pick one of 16 two-tone icons or 20 emoji, type a symbol, or use **Image** to choose or drop a local file. With **Auto**, the icons follow the Apsio accent. Choosing a swatch sets a fixed color for that folder. **Fit** keeps the entire image. **Fill** crops it to the center. **Show contents** restores the app mosaic.
- Drag an icon to a tile’s edge to move it. Leave an empty cell between groups or add a new page and give it a name.
- **Rarely Used → Suggestions** lists apps last opened at least 30, 60 or 90 days ago. Running apps, favorites, recent additions and apps with unknown usage dates stay out. Nothing moves automatically. Drop an icon on **Rarely Used** to move it to the **Manual** list. Search still finds it.
- **New Apps** shows apps added in the last 7, 14 or 30 days, newest first. Moving or updating a known app keeps its original date. Use ⌘R to rescan immediately.
- Drag one or more local documents, summon Apsio with your shortcut and release on an app in the grid, a group, Favorites or Recents. The receiving app decides which formats it supports. Folders, executables and app bundles are excluded.
- Choose **Export Layout** from the ••• menu to keep a backup. Imports require confirmation and can be undone.

The screenshots use a sample layout with built-in Mac apps. Your grid starts with the apps on your Mac.

## Customize Home

For a mouse button, enable a global shortcut in **Apsio → Settings → General**. Assign that same **Keyboard Shortcut** in Logi Options+. On a gesture button, change only the click action to keep all four directions. The shortcut works while Apsio is running. Enable launch at login if you want it available after restarting your Mac.

One press brings up the launcher, another hides it and keeps your draft. If Apsio is minimized or behind another app, the first press brings it forward. To start Apsio from a cold launch, **Open Application → Applications → Apsio.app** also works. Point the action at the installed copy.

The grid hides when you switch to another app and as soon as Apsio sends a launch request. If the launch fails, Apsio restores the search and shows the error. Settings, open dialogs and unfinished editors stay open when you switch away.

Click anywhere on the back arrow or the folder title to go up one level. When you open an editor, you can start typing immediately. Press Esc to cancel.

Use the side buttons on your mouse to go back and forward through nested folders. Apsio restores the page and selection. Back on Home leaves the window open. Opening another folder starts a new path. Mouse utilities can also send **⌘[** and **⌘]**.

### Folders, labels and quick return

Open **Settings → Appearance → Behavior**. The first two options preserve the familiar layout until you change them.

- **Smart labels** keeps folder names visible. Point at an app or select it with the keyboard to see its name. Search and layout editing show labels immediately. You can also show every label or hide them all.
- **Folders over the grid** opens a folder of up to nine slots without dividers in a small panel. Click outside it, use the title or press Esc to return. The expand button switches to the full grid.
- **Liquid Glass** uses system glass on macOS 26 and later, with a material fallback on earlier systems. Reduce Transparency takes priority.
- Hold **⌥** briefly to reveal editing controls. Select an icon to move it with the arrows. Release ⌥ to hide the controls. You can disable this in Behavior.
- **Quick return** keeps the page and folder for 10 seconds after dismissal. Choose Off, 10, 30 or 60 seconds. A successful launch, an active search or a restart starts a fresh visit.

### Grid widgets and profiles

Choose **Home → + → Grid widgets** to place a calendar (2×2), a short note (2×1) or startup disk free space (1×1). Hold ⌥ and drag the four-arrow handle. Right-click for page moves and removal. In dense layouts the calendar shows a date that opens the month. Turning widgets off frees their slots and keeps their contents.

In **Settings → Grid → Profiles**, create a copy of the active layout or start with a clean grid. Switch from **••• → Profiles**. Each profile has its own folders, aliases, favorites, widgets, groups and boards. App usage and preferences are shared. Switching clears undo history. Only inactive custom profiles can be moved to the Trash.

To pair a profile with a Focus, enable its **Shortcuts link**, then copy the link. On macOS versions offering Focus automations in Shortcuts, create a trigger for entering that Focus and use **Open URLs** with the link. To switch back, repeat for leaving the Focus with the other profile's link. Turning off the link revokes it. Apsio does not read Focus settings. Keep links private because anyone with one can request that local layout.

### Search and Recents

Start typing to select the first match. At the end of the query, **→** selects the next match and **←** goes back. From the first match, **←** moves the caret into the text. Press **Return** to open the selected result.

Among equally good matches, apps you use more often come first. If you open Calendar more often than Calculator, type **ca** and press **Return** to open Calendar. Exact names and aliases still take priority. This works even with manual Home order. Apsio reads usage counts from macOS when available and remembers successful opens in memory during the session.

Click the search field to edit the query. **←** and **→** then move the caret, even at the end of the text. Use **↑** or **↓** to return to the results, or **Esc** to clear the search.

If you left the keyboard in Russian, try typing **ыфа** to find Safari. In the other direction, **pfv** finds Заметки (Notes). From the second character, Apsio also checks the same keys on the other layout. It keeps your text and keyboard settings intact. A badge shows the matching spelling. Press **Return** to open the result or **⌘Return** to locate it.

Drag an app from the grid, a folder, Recents or Suggestions onto **Favorites**. The entire left side of the bar accepts drops. If Favorites is enabled but empty, look for the star above the grid while dragging. You can also drop an installed app from Finder onto the visible bar.

Pinning leaves each original icon in place. Select several apps with ⌘-click, drag them together and use ⌘Z to undo the whole drop. Dropping a favorite again keeps it pinned.

Drag a pinned icon left or right to reorder it. Drop it on the grid to remove the pin. Its original location stays the same. Press Esc to cancel a drag or ⌘Z to undo it. If the bar is full, open **+N → Organize Favorites…** to reorder the entire list.

On Home, **Favorites** and **Recents** share one bar. In Standard or Compact, click **+ Add App** on the left, search and press Return to pin the first match without launching it. Once you have a favorite, use **+** beside the icons. In Minimal, click the star beside the icons. The main **Add → Add to Favorites** menu and the context menu on an app work too.

**Recents** shows up to four distinct apps opened successfully through Apsio, newest first. In Standard and Compact, built-in Mac apps fill unused spots under **Suggestions**. They never count as launches until you open them. Both lists on the right exclude favorites and apps in Rarely Used. Disable **Settings → Grid → Show recent apps** to hide both lists and keep your favorites, grid and saved history.

Right-click an app and choose **Quick actions → Search aliases…** to add up to 12 alternative names separated by commas. Try `browser` for Safari or `console` for DropTerm. Your names also work with wrong-keyboard-layout correction.

The context menu can open a Terminal session, a blank Mail draft, the Finder home directory or a private window in Safari, Chrome, Edge, Brave and Firefox. The browser command requires Accessibility permission and a recognized, enabled File menu item. Apsio uses the matching browser menu only when you choose that command. Other commands need no Accessibility permission.

### Dividers

Right-click an icon and choose **Add Divider…** to put a short heading above its row. On Home you can also use **+ → Add Divider…**. In a folder, use **…**. Pick a row by the name of its first app, then enter a title such as “Games”. Click the heading to rename it, move it to a free row or delete it. Press ⌘Z to undo.

Dividers stay with rows. They use no icon slots and leave page boundaries intact. Search and automatic sorting on Home hide them temporarily. Your layout export includes them.

### Groups and widgets

Choose **Home → Add → Widgets** for a clock, a monthly calendar, a note, **Folders** or **Disks**. Pick **New Group** for a row of shortcuts under a heading. Drag an app from the grid onto a group or right-click it and choose **Add to Group**. Its original icon stays in place. Choose **Add Website** or drop a link onto a group.

Turn on **Add → Widgets → Compact widgets** to fit the current page’s widgets in one row. Click the date to browse the month or **↗** to open Apple Calendar directly. Right-click a widget to change the size or hide it. Other pages keep their own settings.

**Calendar** highlights today and uses the first weekday set in macOS. Use the arrows to change months and the target between them to return to today. The month title, **↗** and the date on the clock open Apple Calendar. The time opens Clock.

![Apsio’s December calendar with colored dots and four sample events for Monday, December 28.](docs/assets/calendar-en.png)

**Calendar events** are optional and off by default. Click **Show events…** in the date popover or open **Settings → General → Calendar events**. Turn on the switch to request access. Select a day to see its schedule on the right, or use the arrow keys to move by day or week. Up to three dots show different calendar colors. All-day events come first.

macOS requires **Full Access** to read events. Apsio reads only while the popover is open. It uses titles, times, all-day status and calendar colors for the visible dates. Apsio never edits, exports, stores on disk or sends those events. Turn the switch off to stop reading. To revoke the system permission, open **System Settings → Privacy & Security → Calendars**.

**Folders** opens Downloads, Desktop and Documents in Finder. Use **…** on the widget to replace any shortcut or restore the defaults. Custom paths stay on this Mac and are excluded from layout exports.

**Disks** shows free space and total capacity on Home or a board. Automatic mode prefers an external drive, then the startup disk. Click the name to choose a specific volume for this page. The card waits for that volume if it disconnects. Click the capacity to open it in Finder. Eligible external drives have an eject button with a confirmation prompt. Apsio never forces an eject.

Home fits small groups and the grid in the same window. Up to three shortcuts sit beside their group name. The grid keeps its rows, columns and app order.

Scroll to turn pages. On a tall page, scroll to the edge first, then scroll again to turn the page. A horizontal swipe or a wheel turn over the header or footer switches pages directly. **Add → Hide Widgets and Groups** hides these additions across Home and removes their websites from search. Show them again from the same menu. These controls work with the Boards tab turned off.

[Home with widgets and a group](docs/assets/home.jpg) · [Home order settings](docs/assets/order.jpg)

### Sort by launch frequency

Choose a period in **Settings → Grid → Home order** or **Home → ••• → By launch frequency**. Manual order is the default.

- While enabled, Apsio counts successful app opens through the launcher, including search, shortcuts and opening documents. Failed launches, websites and launches outside Apsio don’t count.
- Home uses the previous 7, 14 or 30 days each time it opens. The manual order breaks ties. If labels are on, the count appears below the app name.
- Only top-level app slots on Home change. Folders, empty spaces, favorites and groups stay put. Switch to **Manual** to see your saved positions, rearrange apps and stop saving new launch times for Home.

## Optional boards

Turn on **Settings → Grid → Show boards** and press **⌘5**. The first page has a clock, a monthly calendar and a blank note. Use **Add → Widgets** to choose which cards appear on each page. The cards use local time and text. Press **Fn + N** for Notification Center or click the clock in the menu bar, then choose **Edit Widgets**. Apple provides [Mac and iPhone widgets](https://support.apple.com/guide/mac-help/mchl52be5da5/mac) on the desktop and in Notification Center. Apsio cannot host third-party WidgetKit widgets.

- Choose **Add → New Board** and give the page a name. Click the page name to switch pages or choose **Open This Board First**. Swipe horizontally, use Page Up / Page Down or click the dots to turn pages.
- Use **New Group** for a visible row of shortcuts. Add apps from the picker or an app’s context menu. Drag shortcuts inside a group or to another group. Use the context menu to move one to a different page. Apps keep their places in the main grid.
- Drop a web link on a group or press **⌘N** on a board. Review the address before saving. To use a custom icon, choose an image or drop it in the editor. Apsio keeps a thumbnail, so you can move or delete the original. Search matches site names and domains. Return opens the result in your default browser and ⌘Return reveals the shortcut on its board.
- Turning boards off hides their tab, shortcuts and search results. Turning them on again restores the contents.

[A sample board](docs/Boards.png) · [Mac and iPhone widget instructions](docs/BoardWidgets.png)

## Keyboard shortcuts

| Action | Keys |
| --- | --- |
| Select and launch an app | Arrow keys, then Return |
| Search | ⌘ F or start typing |
| Browse matches from the end of the query | → or ←, ↑ or ↓ by row |
| Jump from a search result to its place in the grid | ⌘ Return |
| Move the selected icon | ⌥ ← or ⌥ → |
| Create a folder from the selection | ⌘ N |
| Switch between Home, All Apps, Rarely Used, and New Apps | ⌘ 1 through ⌘ 4 |
| Open Boards when enabled | ⌘ 5 |
| Add a website while on a board | ⌘ N |
| Save the board note | ⌘ Return |
| Undo or redo a layout change | ⌘ Z or ⇧ ⌘ Z |
| Refresh the app list | ⌘ R |
| Open Settings | ⌘ , |
| Go back or forward through folders | ⌘[ or ⌘] |
| Go back or hide the grid | Esc |
| Quit | ⌘ Q |

Set a global shortcut under **Settings → General**. It starts off and works while Apsio is running. If another app intercepts your keystroke, use the dropdown to choose the keys. Apsio checks conflicts that macOS exposes. Commands inside other apps may still overlap.

On Macs with Apple’s Apps launcher, choose **Settings → General → Apps in the Dock → Configure**. Preview the change, then click **Replace with Apsio** to pin the current copy in the Apps slot. The Dock briefly restarts. Install Apsio in Applications first. The pin stays after quitting, even in No icons mode. Use **Restore Apps** in the same panel before uninstalling. Apsio restores the original icon at the pin’s current position and keeps other changes. Resetting the app’s preferences leaves the Dock alone.

This only changes the Dock icon. ⌘Space, trackpad gestures and ⌘1 inside Spotlight still use macOS. To open Apsio directly from the keyboard, set a separate shortcut.

The menu bar icon is optional. If you hide both icons and turn off the shortcut, reopen Apsio from Applications. The same window comes back. Closing the window keeps the app running.

## Trackpad gestures (beta)

Go to **Settings → General → Trackpad gestures → Configure** and enable **Pinch to open Apsio**. On macOS 27.x starting with 27.2, Apsio temporarily turns off the system **Apps** pinch once the trackpad is ready. Turning off the feature, quitting Apsio or losing the trackpad restores the previous setting. If Apps was already off, it stays off. If you turn it back on yourself, Apsio respects your choice. After an unexpected exit, reopen Apsio to recover the setting.

If the panel asks for manual setup, go to **Trackpad Settings → More Gestures** and disable the **Apps** or **Launchpad** pinch to avoid opening both launchers. Some macOS versions link it to **Show Desktop**. Any changes you make manually are yours to undo.

Bring your thumb and three fingers together. Try it in this panel to see confirmation without leaving Settings. Close the panel and pinch to open the grid. Pinch again to hide it. Choose **Spread** for the opposite closing motion while Apsio is focused. With that option, macOS may also show the desktop if its spread gesture is enabled. Two-finger zoom and ⌘Space remain available.

The feature starts off. A small bundled helper runs only while enabled and Apsio is running. It recognizes four-contact movement locally and sends only direction, progress, end and connection status to the launcher. It never writes touch data to disk or transmits it over the network. The helper uses Apple's private MultitouchSupport framework, so support can vary with hardware and macOS updates. If you connect a trackpad later, try **Try again** or toggle the option off and on. Your other shortcuts still work.

## Appearance and privacy

Choose light, dark, or system appearance. Adjust the accent, icon size, and spacing by changing the number of rows and columns. The interface supports English, German, Russian, and Spanish.

In **Settings → Appearance → Window layout**, choose one of four previews.

- **Standard** puts labeled sections below search.
- **Compact** fits search and section icons on one line. It shares visibility settings with Standard.
- **Minimal** puts sections in a menu under the current section's name. The slim shortcut strip shows only favorites and actual launches. Hover over a group to edit it.
- **Apps only** opens on the app grid and remembers your chosen startup board for other layouts. Type or press ⌘F to search. Press Esc to return to the grid. The **•••** menu keeps sections, editing commands and Settings within reach, even with both system icons hidden. Press ⌘, to open Settings directly.

Use **Customize elements** to show or hide Favorites, Recents, app names, footer hints, Home groups, Home widgets and widget backgrounds. Minimal and Apps only each remember their own choices. Hiding an element preserves its contents and your app order. Switching back restores the previous view.

In **Settings → Motion**, pick Auto, Smooth, Quick, or Off. You can control window opening, page turns, folders and sections, and the settings and editor panels separately. Turning motion off keeps your choices. Reduce Motion in macOS pauses all four effects.

With **Page transitions** on, icons, groups and widgets slide together when you scroll, use Page Up or Page Down, or click a page dot. The header and favorites stay in place. Turn this switch off for instant page changes.

### Updates

In **Settings → Updates**, choose **Check now** or enable automatic checks. By default, Apsio makes no update requests. If enabled, Apsio checks the [latest stable GitHub release](https://github.com/rayout/apsio/releases/latest) once a day while running. The check sends no layout, app list, or user ID. GitHub receives the connection's IP address.

A dot on Settings marks a new version. Hover over the gear for a quick preview or click it to open **What’s new**. The card shows up to three highlights in your chosen app language. Opening Updates clears the dot for that version.

When an update is available, Apsio requests one small summary file from the official GitHub repository. It includes all four translations, so switching languages works offline. If the summary is missing, **View on GitHub** still opens the official release with the full notes, DMG and ZIP. Quit Apsio and replace your copy to install it. Apsio never downloads or installs the app in the background.

### Responsiveness

Apsio keeps your layout ready while the window is hidden. After a minute, reopening the launcher starts a background check for newly installed and removed apps. You can keep typing or rearranging icons while it runs. Press ⌘R for an immediate refresh.

When you launch an app or drop a document on its icon, Apsio hides as soon as it sends the request to macOS. You can reopen Apsio and start another search immediately. If the request fails, your original search comes back with an error. A late reply leaves a newer search or draft alone.

After the first scan, Apsio can show your grid using a local catalog while checking for changes in the background. `~/Library/Caches/local.projectresume.launcher/catalog-v1.json` contains app paths, bundle IDs, names and format information. You can remove this file safely. If it is missing or invalid, Apsio scans the app folders again.

The launcher reuses grid cells and trims image caches after 15 seconds out of view. If macOS signals memory pressure, Apsio can also release a hidden grid and restore it on the next launch. A folder editor with unfinished changes stays in memory.

### Local data

Apsio accepts PNG, JPEG, HEIC, TIFF, WebP and GIF images up to 32 MB and 100 megapixels. It uses the first frame and keeps a thumbnail up to 192 pixels across. The source can be moved or deleted. Exported layouts include these thumbnails, so check the images before sharing a backup. The original filenames, paths and photo metadata stay out of the export.

Your layout lives in `~/Library/Application Support/Apsio/layout.json`. A separate `app-dates.json` keeps the bundle ID, date added when available, last successful launch through Apsio and the local path of that copy. This lets Recents distinguish copies of the same app. Opting into launch frequency adds individual launch times to this cache. Entries older than 30 days are removed when the cache is updated. Suggestions also use the last-used date macOS reports. Apsio checks whether a candidate is running without monitoring windows. Dates stay on this Mac and are excluded from layout exports. Preferences are stored separately in UserDefaults. Apsio leaves the original bundles in place. Spotlight search, ⌘Space and Show Desktop remain available. Only the optional trackpad feature can temporarily disable the system Apps pinch. It has no accounts, analytics, or cloud sync.

Home additions use `home.json` and optional boards use `boards.json` next to the grid file. Layout exports include aliases and widget positions. Note text, site addresses, site icons and profile links stay local. The main layout stays in its original location. Additional layouts use `Profiles/<UUID>/` and the local registry is `profiles.json`. To preserve every profile and its notes, keep the full Apsio Application Support directory private. Anyone with access to them can read the notes and addresses. You can attach a local image to a site. Other site icons start as letters. **Get Site Icon** explicitly requests `/favicon.ico` from the HTTPS origin only, without the page path, query, cookies or redirects. The site sees your IP address. Saved icons work offline.

## Build from source

Use Apple’s Command Line Tools with Swift and the macOS 15.4 SDK or newer. The build uses system frameworks only. Quit any running copy before rebuilding.

```sh
git clone https://github.com/rayout/apsio.git
cd apsio
./build.sh
open ./Apsio.app
```

The default build targets your Mac. To build for both CPU architectures, run `./build.sh --universal`. It writes a ZIP to `.build/distribution/` and prints its SHA-256 checksum.

### Keeping a local signing identity

Builds use ad hoc signing by default. To keep the same signing identity across rebuilds, choose a dedicated code signing identity in your login keychain. Use `security find-identity -p codesigning` to find the certificate’s 40-character fingerprint. Save just that fingerprint on one line in `~/Library/Application Support/ApsioBuild/signing-identity.sha1`. The private key stays in Keychain.

Once that directory exists, the build stops if it cannot use the pinned identity. The app and trackpad helper share the certificate and keep distinct bundle identifiers. Window tests use a separate ad hoc identity. Changing certificates or installing an ad hoc release over a locally signed app can cause macOS to request permissions again. A local certificate does not provide Apple notarization.

### Disk image

Run `./build.sh --dmg` on macOS to create `Apsio-0.9.0-universal.dmg` in the project folder and a ZIP of the same bundle in `.build/distribution/`. Packaging needs Python 3 with pip and installs the pinned packaging tools into `.build/dmg-python` on first use. Open the image, drag Apsio to Applications and eject the volume. The public download uses ad hoc signing. Local builds use your pinned identity if configured. A DMG alone does not provide Developer ID signing or Apple notarization.

## Tests

Run `./test.sh --workspace` for grid placement, aliases, profile persistence, link revocation and action routing. Run `./test.sh --workspace-window` for a background AppKit fixture with its own URL scheme, preferences and documents. It captures the app's own views in `.build/Workspace*.png`.

Run `./test.sh --status-menu-window` on an idle Mac to check menu actions with both icons hidden. With existing Accessibility access the test uses a separate client. Otherwise it checks the action inside the test app without requesting permission.

Run `./test.sh --search-window` to check type-to-search, arrow navigation and text editing in a background window with sample applications.

Run `./test.sh --favorites-window` for pinning, reordering, unpinning, cancellation, mouse and keyboard folder navigation, divider editing, compact and full-size widgets, month controls, quick launches and focus changes. It opens a temporary test app to check macOS activation with an isolated layout.

Run `./test.sh --calendar-window` for the two calendar modes, permission choices, day selection, updates, error recovery and revocation. This test uses synthetic events and never requests access to personal calendars.

Run `./test.sh --trackpad` for synthetic four-finger gestures. Run `./test.sh --trackpad-window` for the settings, live feedback and show/hide behavior in an isolated window. Its helper consumes generated frames and does not open a real trackpad.

```sh
./test.sh
./test.sh --window
```

The first command tests the model in a temporary directory. The second also runs an isolated AppKit build in an active macOS desktop session. It tests relaunching, window visibility, layout persistence, and opening a test document. A shortcut test briefly registers two available key combinations and releases them. It sends no global keystrokes.

Use `./test.sh --features` for keyboard layout matching, Recents, disk selection and ejection safeguards. Run `./test.sh --features-window` for the isolated UI checks. These use sample drives and intercept Finder and eject requests. The window captures are in `.build/Feature*.png`.

Run `./benchmark.sh` to measure search and layout operations on synthetic catalogs of 250 and 1,000 apps. Use `./benchmark.sh --window` in a desktop session to also measure a real window with built-in apps and motion turned off. It uses a temporary layout and reports the process footprint in MiB. The first display time includes catalog discovery and the initial layer commit, excluding process startup. The final pressure check calls Apsio’s own cleanup handler without inducing system memory pressure.

Run `./benchmark.sh --open` for 24 warm opens each on a plain Home page, one with a group, and one with a group and widget. Times cover resetting the view, ordering the window behind other windows, layout and the layer commit. They exclude hardware input, foreground activation and display latency.

Run `./test.sh --startup` for delayed launch replies, history writes, catalog validation and search index reuse. Run `./benchmark.sh --startup` to compare preparing the grid from a scan or a saved catalog and measure the first search keystroke after a date change. It also measures how long Apsio spends handling a simulated successful launch. These timings exclude the target app, window drawing and hardware input.

Run `./test.sh --reopen` to check macOS open requests to one or two copies, rapid toggles and the first search keystroke. Run `./test.sh --editor-focus` to verify that the first keystroke reaches each editor without a click. Run `./test.sh --home-window` to check the folder title in both headers, menus, dragging into a group, search, wheel and trackpad input, scrolling with the keyboard and the launch frequency picker. Captures go to `.build/Home*.png`.

Run `./test.sh --boards` for Home and board model tests and `./test.sh --board-window` for isolated clicks, keyboard navigation, drops and a cold restart. The latter saves window captures as `.build/Boards*.png`. Both checks work offline and intercept open requests. Add `--board-favicons` after `--board-window` to explicitly test icon downloads from Apple Developer and GitHub.

Run `./test.sh --icons` to exercise the editor in one isolated window and capture its appearance in `.build/Icons*.png`.

Run `./test.sh --smart` for launch frequency and the two smart sections or `./test.sh --updates` for update checks. Both use local fixtures without network access or app launches.

Run `./test.sh --updates-window` for the update card in four languages, using an isolated window and local release data. Captures go to `.build/ReleaseCard-*.png`. Before publishing a release, add its [localized highlights](SPEC.md#release-highlights) and run `./test.sh --updates`.

See the [design and test plan](SPEC.md) for implementation details.

## More by rayout

[StageLeft](https://rayout.github.io/stageleft/?lang=en) previews an app’s windows in the Dock. Press Command and the grave key to switch between them.

## Contributors

[rayout](https://github.com/rayout) · [OpenAI Codex](https://github.com/codex)

## License

Apsio’s source code and documentation are available under the [MIT License](LICENSE). Third-party app icons and trademarks shown in screenshots and videos belong to their respective owners.

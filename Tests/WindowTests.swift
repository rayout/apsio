import AppKit
import Carbon.HIToolbox
import os

// Keep generated wheel events local to the fixture. The app receives the same
// NSEvent properties as for a mouse, without posting anything to the system.
private final class FixtureWheel: NSEvent, @unchecked Sendable {
    weak var owner: NSWindow?
    var number = 0
    var point = CGPoint.zero
    var time: TimeInterval = 0
    var movement = CGPoint.zero
    var gesturePhase: NSEvent.Phase = []
    var inertia: NSEvent.Phase = []
    var precise = false
    override var window: NSWindow? { owner }
    override var windowNumber: Int { number }
    override var locationInWindow: CGPoint { point }
    override var type: NSEvent.EventType { .scrollWheel }
    override var modifierFlags: NSEvent.ModifierFlags { [] }
    override var timestamp: TimeInterval { time }
    override var hasPreciseScrollingDeltas: Bool { precise }
    override var deltaX: CGFloat { movement.x }
    override var deltaY: CGFloat { movement.y }
    override var scrollingDeltaX: CGFloat { movement.x }
    override var scrollingDeltaY: CGFloat { movement.y }
    override var phase: NSEvent.Phase { gesturePhase }
    override var momentumPhase: NSEvent.Phase { inertia }
}

// Compiled only into .build/WindowTests.app. All events are local to this instance's own window.
@MainActor
enum WindowTests {
    private static let arguments = CommandLine.arguments
    private static let runID = arguments.compactMap { UUID(uuidString: $0) }.first ?? UUID()
    private static let restoring = arguments.contains("--restore")
    private static let suite = "local.projectresume.tests." + runID.uuidString
    static let defaults: UserDefaults = {
        let result = UserDefaults(suiteName: suite)!
        if !restoring { result.set("ru", forKey: "interfaceLanguage") }
        if arguments.contains("--hidden-check") || arguments.contains("--status-menu-window") ||
           arguments.contains("--view-window") || arguments.contains("--workspace-window") {
            var prefs = Preferences(from: result)
            prefs.desktop.icons = .invisible
            prefs.save(to: result)
        }
        return result
    }()
    static let store = Store(directory: FileManager.default.temporaryDirectory
        .appendingPathComponent("apsio-window-\(runID.uuidString)"))
    nonisolated static let focusTarget = Installed(
        url: Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("ApsioFocusTarget.app"),
        bundle: "local.projectresume.tests.focus-target", name: "ApsioFocusTarget")
    // Capture only built-in macOS apps. Other installed apps remain private.
    nonisolated static let catalog = Catalog.scan(roots: [Catalog.roots[0], Catalog.roots[3]]).map { app in
        var sample = app
        sample.added = nil
        let ages = ["Digital Color Meter": 100, "Grapher": 70, "Screenshot": 36]
        sample.lastUsed = ages[app.englishName].map { Date().addingTimeInterval(-Double($0) * 86_400) }
        return sample
    } + (CommandLine.arguments.contains("--favorites-window") ? [focusTarget] : [])
    // The test executable has no connection to the user's Dock or its restart handler.
    static var dockRefreshes = 0
    static let dock: DockLauncher = {
        let pin: DockLauncher.Tile = ["GUID": 42, "tile-type": "file-tile", "tile-data": [
            "bundle-identifier": DockLauncher.appsID,
            "file-data": ["_CFURLString": DockLauncher.appsURL.absoluteString, "_CFURLStringType": 15]
        ] as DockLauncher.Tile]
        defaults.set([pin], forKey: "persistent-apps")
        return DockLauncher(appURL: Bundle.main.bundleURL, defaults: defaults, domain: suite) {
            dockRefreshes += 1
            return true
        }
    }()

    static var releaseChecks = 0
    private static var summaryChecks = 0
    private static let buildVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as! String
    private static var fixtureVersion = buildVersion

    static func makeUpdateChecker() -> UpdateChecker {
        let preview = arguments.contains("--updates-window")
        return UpdateChecker(defaults: defaults, installed: preview ? "0.7.5" : buildVersion, fetch: {
            releaseChecks += 1
            return Release(preview ? "v" + fixtureVersion : "v99.0.0")!
        }, fetchNotes: { release in
            summaryChecks += 1
            guard preview, release.version == buildVersion else { throw URLError(.fileDoesNotExist) }
            let project = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
            return try Data(contentsOf: project.appendingPathComponent("ReleaseNotes/\(release.version).json"))
        })
    }

    // Both the fake Spotlight preference and the ownership record use the test suite.
    // No distributed notifications or system settings are touched in this build.
    static var appsGestureChanges = 0
    static let appsGesture = AppsGesture(defaults: defaults, domain: suite) { appsGestureChanges += 1 }
    static var requests: [URL] = []
    static var quickBars: [Phrase: CGRect] = [:]
    static var quickButtons: [String: CGRect] = [:]
    static var pageLocations: [Int: [CGRect]] = [:]
    static var pageMotionSwitch = CGRect.zero
    static var modeFrames: [LauncherMode: CGRect] = [:]
    static var interactionButton = CGRect.null, profileAdd = CGRect.null, expandFolderFrame = CGRect.null
    static var layoutTools = CGRect.null
    static var interactionSwitches: [Phrase: CGRect] = [:]
    static var widgetBounds: [UUID: CGRect] = [:]
    static var widgetGrips: [UUID: CGRect] = [:]
    static var elementButton = CGRect.zero
    static var elementSwitches: [Phrase: CGRect] = [:]
    static var moreFrame = CGRect.zero, sectionsFrame = CGRect.zero
    static var folderButtons: [Int: CGRect] = [:]
    static var calendarFrame: CGRect?
    static var calendarStart: Date?
    static var monthButtons: [Int: CGRect] = [:]
    static var compactDate: CGRect?
    static var addMenuFrame: CGRect?
    // Ordering the whole launcher out may leave an inactive SwiftUI graph.
    // Use AppKit's actual presentation state, independent of onDisappear.
    static var monthPresented: Bool { popoverView?.window?.isVisible == true }
    static var compactCalendarLink: CGRect?
    static var addAppFrames: [UUID: CGRect] = [:]
    static var boardItemFrames: [UUID: CGRect] = [:]
    static var clockDateFrame: CGRect?
    static var pinFrame: CGRect?
    static var padRow = CGRect.zero, padSwitch = CGRect.zero, padMode = CGRect.zero
    static var opened = false
    static var deliveredFiles: [URL] = []
    private static var deferOpen = false
    private static var launchReply: (@MainActor (Bool) -> Void)?

    // Neither the Finder nor the user's physical disks are targets in the test bundle.
    nonisolated static let sampleDisks = OSAllocatedUnfairLock(initialState: [
        DiskVolume(id: "startup", url: URL(fileURLWithPath: "/"), mountToken: 1, name: "Macintosh HD",
                   available: 319_000_000_000, total: 1_000_000_000_000, external: false, removable: false),
        DiskVolume(id: "external", url: URL(fileURLWithPath: "/Volumes/Studio SSD"), mountToken: 2, name: "Studio SSD",
                   available: 740_000_000_000, total: 2_000_000_000_000, external: true, removable: true)
    ])
    static let diskService = DiskService(list: { sampleDisks.withLock { $0 } }, unmount: { url in
        sampleDisks.withLock { $0.removeAll { $0.url == url } }
    })
    static var revealedDisks: [URL] = []
    static func revealDisk(_ url: URL) -> Bool { revealedDisks.append(url); return true }

    static func open(_ item: Installed, completion: @escaping @MainActor (Bool) -> Void) {
        requests.append(item.url)
        if deferOpen { launchReply = completion; return }
        if (arguments.contains("--launch-calculator") && item.url.path == "/System/Applications/Calculator.app") ||
           (arguments.contains("--favorites-window") && item.url == focusTarget.url) {
            SystemActions.open(item) { success in opened = success; completion(success) }
        } else {
            completion(true)
        }
    }

    static func check(_ message: String, _ condition: Bool) throws {
        guard condition else { throw Issue(message) }
        print("✓ \(message)")
    }

    // Probe two uncommon keys synchronously without synthesizing system-wide keystrokes.
    private static func checkRegistration() throws {
        let owner = Shortcut(), candidate = Shortcut()
        defer { owner.disable(); candidate.disable() }
        let choices = [(kVK_F19, "F19"), (kVK_F20, "F20"), (kVK_ANSI_K, "K"), (kVK_ANSI_Y, "Y")]
        var free = [KeyBinding]()
        for (code, name) in choices where free.count < 2 {
            let key = KeyBinding(code: UInt32(code), flags: 15, name: name)
            if candidate.apply(key, activate: false) == nil { free.append(key) }
        }
        guard free.count == 2 else { throw Issue("Для проверки Carbon нужны два свободных тестовых сочетания") }
        let first = free[0], other = free[1]
        let entry: [String: Any] = [kHISymbolicHotKeyCode as String: first.code,
                                    kHISymbolicHotKeyModifiers as String: first.carbonFlags,
                                    kHISymbolicHotKeyEnabled as String: true]
        var disabled = entry
        disabled[kHISymbolicHotKeyEnabled as String] = false
        try check("Включённые команды macOS отличимы от выключенных", Shortcut.systemUses(first, entries: [entry]) &&
                  !Shortcut.systemUses(first, entries: [disabled]) && !Shortcut.systemUses(other, entries: [entry]))
        try check("Проверка через Carbon сразу освобождает клавишу",
                  candidate.apply(first, activate: false) == nil && candidate.activeKey == nil &&
                  owner.apply(first, activate: true) == nil)
        try check("Занятая клавиша распознана через Carbon", candidate.apply(first, activate: false) == .shortcutBusy)
        try check("Своё сочетание не считается занятым", owner.apply(first, activate: true) == nil)
        try check("Неудачная замена сохраняет старую регистрацию",
                  candidate.apply(other, activate: true) == nil && candidate.apply(first, activate: true) == .shortcutBusy &&
                  candidate.activeKey == other && owner.apply(other, activate: false) == .shortcutBusy)
        owner.disable()
        try check("После освобождения можно заменить клавишу",
                  candidate.apply(first, activate: true) == nil && owner.apply(other, activate: false) == nil)
    }

    static func settle() async { try? await Task.sleep(nanoseconds: 300_000_000) }

    // Activation and the SwiftUI field editor are delivered on separate AppKit turns.
    // Wait for the actual state instead of assuming it happened in a fixed 300 ms.
    static func waitForWindow(_ condition: () -> Bool) async {
        for _ in 0..<45 {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 40_000_000)
        }
    }

    static func snapshot(_ window: NSWindow, _ name: String) throws {
        guard let view = window.contentView?.superview,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else { throw Issue("Не удалось получить содержимое окна") }
        view.layoutSubtreeIfNeeded()
        view.cacheDisplay(in: view.bounds, to: rep)
        if name.hasPrefix("HomeSite") {
            guard let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.90]) else {
                throw Issue("Сбой JPEG")
            }
            try jpg.write(to: Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("\(name).jpg"))
            return
        }
        guard let png = rep.representation(using: .png, properties: [:]) else { throw Issue("Сбой PNG") }
        try png.write(to: Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("\(name).png"))
    }

    // Capture the real launcher in an isolated session. None of the shortcuts below open
    // external apps or make web requests. These frames feed the film and website gallery.
    private static func homeFilm(_ session: Session, _ window: LauncherWindow, russian: Bool) async throws {
        let prefix = russian ? "Tour-ru-" : "Tour-en-"
        func frame(_ name: String, ms: Int = 190) async throws {
            try await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
            try snapshot(window, prefix + name)
        }
        func app(_ name: String) throws -> Installed {
            guard let match = catalog.first(where: { $0.englishName == name }) else { throw Issue("Missing \(name)") }
            return match
        }
        session.preferences.motion.speed = .off
        session.preferences.theme = .dark
        session.preferences.desktop.columns = 8
        session.preferences.desktop.rows = 4
        session.preferences.iconSize = 76
        session.hide = {}
        session.openWebsite = { _ in false }
        let row = try ["Safari", "Messages", "Preview", "Mail", "Calendar", "Notes", "Maps", "App Store",
                       "Reminders", "Freeform", "Music", "Photos", "QuickTime Player", "Calculator",
                       "Terminal", "System Settings"].map(app)
        for item in row.reversed() { session.move(item.id, into: Layout.home, at: .first) }
        session.begin(.namePage(0))
        session.draft = russian ? "На каждый день" : "Everyday"
        session.submit()
        session.go(Layout.home)
        let manual = session.grid
        try await frame("grid")
        for widget in [BoardWidget.clock, .week, .note] { session.toggleWidget(widget) }
        session.editBoard(.group)
        session.boardDraft?.name = russian ? "Студия" : "Studio"
        session.saveBoardEditor()
        guard let group = session.homePage?.groups.first?.id else { throw Issue("Missing demo group") }
        for name in ["Photos", "Freeform", "Music", "QuickTime Player"] {
            session.addHomeShortcut(try app(name), group: group)
        }
        session.clearSelection()
        try await frame("start")
        try await click(753, 190, in: window)
        let note = russian ? "Выбрать обложку" : "Choose cover art"
        guard session.boardDraft?.action == .note else { throw Issue("Missing note editor") }
        try await frame("note0")
        for i in 1...note.count {
            session.boardDraft?.name = String(note.prefix(i))
            try await frame("note\(i)", ms: 56)
        }
        session.saveBoardEditor()
        try await frame("noted")
        let preview = try app("Preview")
        try await filmDrag(window, app: preview.id, group: group, prefix: prefix)
        try check("A group keeps the original app in the grid",
                  session.homePage?.shortcuts.count == 5 && session.grid == manual && session.homePage?.note == note)
        session.clearSelection()
        try await frame("group")
        session.editBoard(.website, group: group)
        try await frame("site0")
        session.boardDraft?.address = "https://unsplash.com/"
        try await frame("site1")
        try await click(469, 322, in: window)
        try await frame("title0")
        for i in 1...8 {
            session.boardDraft?.name = String("Unsplash".prefix(i))
            try await frame("title\(i)", ms: 56)
        }
        session.saveBoardEditor()
        try await frame("added")
        session.clearSelection()
        try await frame("home")
        session.focusRequest += 1
        await settle()
        for i in 1...8 {
            session.query = String("unsplash".prefix(i))
            try await frame("query\(i)", ms: 108)
        }
        guard let result = session.grid.first, session.website(result)?.site.name == "Unsplash" else {
            throw Issue("Missing website search result")
        }
        session.locate(result)
        try await frame("located")
        try check("Search locates the website on Home", session.atHome && session.boardCursor != nil)
        session.go(Layout.home)
        window.makeFirstResponder(nil)

        // Count only synthetic successful launches using the fixture's in-memory opener.
        session.preferences.popularityDays = 7
        for (name, count) in [("Notes", 12), ("Safari", 9), ("Mail", 6), ("Calendar", 4), ("Messages", 2)] {
            let item = try app(name)
            for _ in 0..<count { session.activate(item.id) }
        }
        try check("Sample launch counts stay inside the fixture",
                  requests.count == 33 && session.launchCount(row[5].id) == 12 && session.grid.first == row[5].id)
        session.preferences.popularityDays = 0
        session.pane = .gridOptions
        session.toggleSettings()
        try await frame("manual")
        session.preferences.popularityDays = 7
        try await frame("order")
        session.toggleSettings()
        try await frame("frequent")
        session.preferences.theme = .light
        try await frame("morning", ms: 340)
        session.preferences.theme = .dark
        session.preferences.hideHomeExtras = true
        try await frame("ranked")
        session.preferences.popularityDays = 0
        session.preferences.hideHomeExtras = false
        session.preferences.theme = .light
        try await frame("light", ms: 320)
        try check("Manual positions and widgets survived the example", session.grid == manual &&
                  session.homePage?.shortcuts.count == 6 && session.homePage?.widgets.count == 3)
        session.preferences.compactHeader = true
        session.toggleWidget(.clock)
        session.toggleWidget(.week)
        session.editBoard(.note)
        session.boardDraft?.name = russian ? "Допиши финал первой главы" : "Finish the last scene of chapter one"
        session.saveBoardEditor()
        session.editBoard(.group, target: group)
        session.boardDraft?.name = russian ? "Рукопись" : "Manuscript"
        session.saveBoardEditor()
        for item in session.homePage?.shortcuts ?? [] { session.removeShortcut(item.id) }
        for name in ["TextEdit", "Dictionary", "Books", "Freeform"] {
            session.addHomeShortcut(try app(name), group: group)
        }
        session.editBoard(.website, group: group)
        session.boardDraft?.address = "https://wikipedia.org/"
        session.boardDraft?.name = russian ? "Википедия" : "Wikipedia"
        session.saveBoardEditor()
        session.clearSelection()
        try await frame("writing")
    }

    // Sample one drag at 60 fps in launcher coordinates. The renderer follows the same
    // recorded path, including the native target highlight and drag preview.
    private static func filmDrag(_ window: LauncherWindow, app: String, group: UUID, prefix: String) async throws {
        guard let rect = window.pointer.frames[.center(app)], let target = window.pointer.frames[.homeGroup(group)],
              let view = window.contentView else { throw Issue("Missing drag targets") }
        var path = ""
        func send(_ type: NSEvent.EventType, _ p: CGPoint) throws {
            let location = CGPoint(x: p.x, y: view.bounds.height - p.y)
            guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1) else { throw Issue("Missing drag event") }
            window.sendEvent(event)
        }
        let start = CGPoint(x: rect.midX + 4, y: rect.midY - 5)
        let end = CGPoint(x: target.midX + 43, y: target.midY + 9)
        try send(.leftMouseDown, start)
        for i in 0...48 {
            let t = Double(i) / 48
            let v = t * t * (3 - 2 * t)
            let p = CGPoint(x: start.x + (end.x - start.x) * v - 21 * sin(.pi * v),
                            y: start.y + (end.y - start.y) * v - 29 * sin(.pi * v))
            try send(.leftMouseDragged, p)
            try await Task.sleep(nanoseconds: 28_000_000)
            try snapshot(window, prefix + "drag\(i)")
            path += "\(p.x * 2) \(p.y * 2)\n"
        }
        try send(.leftMouseUp, end)
        let file = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(prefix + "drag.txt")
        try path.write(to: file, atomically: true, encoding: .utf8)
    }

    // Render only system apps from an isolated layout for the public site.
    private static func siteScreens(_ session: Session, _ window: LauncherWindow) async throws {
        let russian = arguments.contains("--film") && arguments.contains("--ru")
        session.preferences.language = russian ? .ru : .en
        session.preferences.desktop.accent = .lime
        if arguments.contains("--film") {
            try await homeFilm(session, window, russian: russian)
            return
        }
        session.preferences.desktop.columns = 6
        session.preferences.desktop.rows = 3
        session.preferences.iconSize = 80
        func apps(_ names: [String]) -> [String] {
            names.compactMap { name in catalog.first { $0.englishName == name }?.id }
        }
        let main = apps(["Safari", "Messages", "Mail", "Calendar", "Notes", "Photos", "Music", "Maps",
                         "Reminders", "Freeform", "Calculator", "App Store", "Terminal", "System Settings",
                         "Finder", "Home", "Contacts", "FaceTime"])
        let tools = apps(["Screenshot", "Digital Color Meter", "Grapher", "Preview", "Photo Booth", "QuickTime Player"])
        session.begin(.create(parent: Layout.home, items: tools))
        session.selectIcon(.preset(.artDesign))
        session.draft = "Studio"
        session.submit()
        guard let studio = session.selection else { throw Issue("Missing Studio folder") }
        for id in (Array(main.prefix(8)) + [studio] + Array(main.dropFirst(8))).reversed() {
            session.move(id, into: Layout.home, at: .first)
        }
        session.begin(.namePage(0))
        session.draft = "Everyday"
        session.submit()
        session.go(Layout.home)
        try check("English gallery uses a temporary layout", session.strings.language == .en &&
                  session.grid.contains(studio) && session.pageTitle(0) == "Everyday")
        func capture(_ name: String) async throws {
            await settle()
            try snapshot(window, "Site-" + name)
        }
        try await capture("grid")
        session.begin(.rename(studio))
        try await capture("folder")
        session.cancel()
        session.query = "photo"
        try await capture("search")
        session.query = ""
        session.pane = .design
        session.toggleSettings()
        session.preferences.theme = .light
        try await capture("appearance")
        session.toggleSettings()
        try await capture("light")
    }

    // Send clicks only to the fixture's own 912 × 638 pt window, in top-left coordinates.
    static func click(_ x: CGFloat, _ y: CGFloat, in window: NSWindow) async throws {
        guard let view = window.contentView, view.bounds.size == NSSize(width: 912, height: 638) else {
            throw Issue("Для проверки редактора требуется стандартный размер окна")
        }
        let point = CGPoint(x: x, y: view.bounds.height - y)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let input = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil,
                                                 eventNumber: 1, clickCount: 1, pressure: 1)
            else { throw Issue("Не удалось создать событие") }
            window.sendEvent(input)
        }
        await settle()
    }

    private static func folderIcons(_ session: Session, _ window: NSWindow) async throws {
        session.preferences.motion.speed = .off
        session.preferences.theme = .dark
        session.preferences.desktop.accent = .lime
        session.preferences.desktop.columns = 6
        session.preferences.desktop.rows = 3
        session.preferences.iconSize = 78
        session.preferences.language = .ru
        let home = Layout.home
        func sample(_ names: [String]) -> [String] {
            names.compactMap { name in catalog.first { $0.englishName == name }?.id }
        }
        let groups: [(FolderIcon, String, [String])] = [
            (.artWork, "Работа", ["Mail", "Calendar", "Notes"]),
            (.artCode, "Разработка", ["Terminal", "Script Editor"]),
            (.artMusic, "Музыка", ["Music", "Voice Memos"]),
            (.artChat, "Общение", ["Messages", "FaceTime"]),
            (.artVideo, "Видео", ["QuickTime Player", "Photo Booth"])
        ]
        for (icon, name, apps) in groups.reversed() {
            session.begin(.create(parent: home, items: sample(apps)))
            session.draft = name
            session.selectIcon(.preset(icon))
            session.submit()
            guard let id = session.selection else { throw Issue("Не создана папка") }
            session.move(id, into: home, at: .first)
        }
        try check("Все 16 знаков различаются в семи акцентах", FolderIcon.allCases.count == 16 &&
                  FolderIcon.allCases.allSatisfy { icon in
                      let images = Accent.allCases.compactMap { FolderImages.preset(icon, accent: $0)?.tiffRepresentation }
                      return Set(images).count == 7
                  })
        session.begin(.create(parent: home, items: sample(["Preview", "Photos"])))
        session.draft = "Студия"
        await settle()
        try snapshot(window, "IconsCreate")
        try await click(373, 358, in: window) // design
        try check("Выбор иллюстрации в окне меняет только черновик",
                  session.decoration.artwork == .preset(.artDesign) && !session.layout.titles.values.contains("Студия"))
        try snapshot(window, "IconsGallery")
        try await click(495, 248, in: window) // lilac
        try check("Личный цвет остаётся в черновике", session.decoration.color == .lilac)
        try snapshot(window, "IconsFixed")
        try await click(414, 248, in: window) // auto
        try check("Авто возвращает общий акцент", session.decoration.color == nil)
        try await click(627, 478, in: window) // create
        guard let studio = session.selection else { throw Issue("Нет созданной папки") }
        session.move(studio, into: home, at: .first)
        await settle()
        let initialGrid = session.grid
        try check("Папки видны в первом ряду", session.page == 0 &&
                  initialGrid.prefix(6).map(session.label) == ["Студия"] + groups.map { $0.1 })
        try snapshot(window, "IconsGrid")
        let initial = session.layout
        session.preferences.desktop.accent = .sky
        await settle()
        try snapshot(window, "IconsGridSky")
        try check("Смена общего акцента не переписывает раскладку", session.layout == initial && session.grid == initialGrid && session.layout.styles?[studio]?.color == nil)
        session.preferences.desktop.accent = .lime
        session.begin(.rename(studio))
        await settle()
        try await click(456, 297, in: window) // emoji tab
        try check("Смена вкладки сохраняет выбранную иконку", session.decoration.artwork == .preset(.artDesign))
        try await click(648, 347, in: window) // planet emoji
        try check("Эмодзи заменяет рисунок", session.decoration.symbol == "🪐" && session.decoration.artwork == nil)
        try snapshot(window, "IconsEmoji")
        try await click(535, 479, in: window) // cancel
        try check("Отмена сохраняет оформление и содержимое", session.layout == initial && session.editing == nil)
        session.begin(.rename(studio))
        await settle()
        try await click(602, 298, in: window) // picture tab
        try snapshot(window, "IconsPictureEmpty")
        let url = store.directory.appendingPathComponent("neutral-artwork.png")
        let fixture = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("ProjectResume.iconset/icon_512x512.png")
        try Data(contentsOf: fixture).write(to: url, options: .atomic)
        let drop = ImageDrop()
        defer { drop.draggingPasteboard.releaseGlobally() }
        try drop.send(url, to: window)
        for _ in 0..<6 where session.decoration.artwork == .preset(.artDesign) && session.notice == nil { await settle() }
        await session.importingPicture?.value
        guard case .picture(let image) = session.decoration.artwork else {
            throw Issue("Не прочитан тестовый PNG \(String(describing: session.notice?.key))")
        }
        try FileManager.default.removeItem(at: url)
        try check("Перенос через AppKit сохраняет миниатюру после удаления исходника", FolderImages.image(image) != nil && session.notice == nil)
        await settle()
        try await click(566, 373, in: window) // replace image
        for _ in 0..<6 where window.attachedSheet == nil { await settle() }
        guard let panel = window.attachedSheet as? NSOpenPanel else { throw Issue("Не открылась панель выбора файла") }
        panel.cancel(nil)
        await settle()
        try check("Отмена в системном окне не меняет иконку", window.attachedSheet == nil &&
                  session.decoration.artwork == .picture(image) && session.notice == nil)
        let invalid = store.directory.appendingPathComponent("broken.png")
        try Data("invalid".utf8).write(to: invalid)
        session.importPicture(invalid)
        await session.importingPicture?.value
        try check("Невалидный файл сохраняет текущую иконку", session.notice?.key == .invalidPicture &&
                  session.decoration.artwork == .picture(image) && session.layout == initial)
        await settle()
        try snapshot(window, "IconsInvalid")
        session.selectIcon(.picture(image))
        await settle()
        try await click(443, 373, in: window) // fill
        guard case .picture(let filled) = session.decoration.artwork, filled.fill else { throw Issue("Не выбрано заполнение") }
        try await click(363, 373, in: window) // fit
        guard case .picture(let fitted) = session.decoration.artwork, !fitted.fill else { throw Issue("Не выбрана миниатюра целиком") }
        try snapshot(window, "IconsPicture")
        try await click(628, 479, in: window) // save
        let updated = session.layout
        try check("Картинка никак не меняет порядок или названия", updated.contents == initial.contents &&
                  updated.titles == initial.titles && updated.styles?[studio]?.artwork != initial.styles?[studio]?.artwork)
        let copy = try updated.backup()
        try check("Копия без пути к оригиналу", !String(decoding: copy, as: UTF8.self).contains(url.lastPathComponent))
        let restored = try Layout.restoring(copy, apps: session.sorted)
        let reloaded = try store.load(session.sorted)
        try check("Загрузка с диска и восстановление из копии сохраняют значок",
                  reloaded == updated && restored.styles?[studio] == updated.styles?[studio])
        session.history(redo: false)
        try check("Отмена изменения", session.layout == initial)
        session.history(redo: true)
        try check("Повтор изменения", session.layout == updated)
        session.preferences.theme = .light
        session.preferences.language = .de
        session.begin(.rename(studio))
        await settle()
        try snapshot(window, "IconsLight")
        try await click(303, 479, in: window) // show contents
        try check("Возврат к мозаике без изменения файла", session.decoration.isAutomatic && session.layout == updated)
        try await click(315, 298, in: window) // collection tab
        try await click(538, 415, in: window) // 3D model
        try check("Немецкая локализация сохраняет выбор", session.decoration.artwork == .preset(.artModeling))
        try snapshot(window, "IconsLightGallery")
        session.cancel()
        try check("Имя папки остаётся пользовательским", session.label(studio) == "Студия")
        session.preferences.language = .ru
        session.preferences.theme = .dark
        await settle()
        for icon in FolderIcon.allCases.reversed() {
            session.begin(.create(parent: home, items: []))
            session.draft = icon == .artModeling ? "3D" : session.t(icon.title)
            session.selectIcon(.preset(icon))
            session.submit()
        }
        session.go(home)
        session.preferences.desktop.columns = 8
        session.preferences.desktop.rows = 4
        await settle()
        try snapshot(window, "IconsCollection")
    }

    static func cleanUpManualRun() {
        guard arguments.contains("--manual-settings") else { return }
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: store.directory)
    }

    // Only the test target accepts these synthetic events. All examples use system apps and public URLs.
    private static func boardWindow(_ delegate: AppDelegate, key: (Int, String, Bool) -> Void) async throws {
        let session = delegate.session!
        let window = delegate.window!
        var websites: [URL] = []
        session.openWebsite = { websites.append($0); return true }
        let record = store.directory.appendingPathComponent("grid-before-boards")
        if restoring {
            let start = session.currentBoard
            try check("После холодного запуска открыта назначенная доска",
                      session.onBoard && session.boardCount == 2 && start?.name == "Студия" &&
                      start?.groups.count == 2 && start?.note.contains("прототип") == true)
            try check("Ярлыки восстановлены без запуска приложений", start?.shortcuts.count == 10 && requests.isEmpty && websites.isEmpty)
            if let extra = session.boardState?.book.pages.last?.shortcuts.first, case .site(let site) = extra.target {
                try check("После перезапуска у сайта осталась картинка без исходного файла", site.picture != nil)
            } else { throw Issue("Пропал сайт с локальной картинкой") }
            let saved = try Data(contentsOf: store.boardsFile)
            session.preferences.showBoards = false
            await settle()
            try check("После отключения нет вкладки и её клавиши",
                      session.atHome && session.boardState == nil &&
                      NSApp.mainMenu?.items.flatMap { $0.submenu?.items ?? [] }.contains { $0.keyEquivalent == "5" } == false)
            session.preferences.showBoards = true
            let after = try Data(contentsOf: store.boardsFile)
            try check("Доска вернулась без изменений", after == saved && session.currentBoard == start)
            let before = try Data(contentsOf: record)
            let grid = try Data(contentsOf: store.file)
            try check("Работа с досками не изменила обычную сетку", grid == before)
            try FileManager.default.removeItem(at: store.directory)
            defaults.removePersistentDomain(forName: suite)
            print("Boards restored OK")
            return
        }

        try Data(contentsOf: store.file).write(to: record)
        session.preferences.motion.speed = .off
        session.preferences.desktop.accent = .lime
        session.pane = .gridOptions
        session.toggleSettings()
        await settle()
        try snapshot(window, "BoardsSettings")
        try await click(654, 472, in: window)
        try check("Переключатель в сетке включает доски", session.preferences.showBoards && session.showingSettings)
        try await click(640, 547, in: window)
        try check("После включения доски видны сразу", session.onBoard && session.currentBoard?.shortcuts.isEmpty == true)
        try snapshot(window, "BoardsEmpty")
        session.editBoard(.widgetHelp)
        await settle()
        try snapshot(window, "BoardsWidgetHelp")
        key(kVK_Return, "\r", false)
        try check("Памятка Apple доступна без сети и не меняет доску", !session.modal && websites.isEmpty &&
                  !FileManager.default.fileExists(atPath: store.boardsFile.path))
        key(kVK_ANSI_1, "1", true)
        try check("⌘1 возвращает сетку", session.atHome)
        await settle()
        try await click(502, 96, in: window)
        try check("Вкладка открывается мышью", session.onBoard)
        guard let emptyGroup = session.currentBoard?.groups.first,
              let addApp = addAppFrames[emptyGroup.id] else { throw Issue("Нет кнопки пустой группы") }
        try await click(addApp.midX, addApp.midY, in: window)
        try check("Кнопка пустой группы открывает выбор приложения", session.boardDraft?.action == .application)
        key(kVK_Escape, "", false)
        key(kVK_ANSI_1, "1", true)
        key(kVK_ANSI_5, "5", true)
        try check("⌘5 открывает доски", session.onBoard)
        await settle()
        key(kVK_ANSI_N, "n", true)
        await settle()
        try check("⌘N на доске создаёт ссылку", session.boardDraft?.action == .website && session.editing == nil)
        session.boardDraft?.address = "file:///tmp/document"
        key(kVK_Return, "\r", false)
        try check("Недопустимый адрес не запускается", session.boardDraft?.problem == .boardInvalidURL && websites.isEmpty)
        key(kVK_Escape, "", false)
        try check("Esc закрывает только редактор", session.boardDraft == nil && session.onBoard)
        await settle()
        let url = URL(string: "https://developer.apple.com/documentation/")!
        session.query = url.absoluteString
        await settle()
        key(kVK_ANSI_N, "n", true)
        try check("⌘N превращает адрес из поиска на доске в черновик", session.boardDraft?.address == url.absoluteString &&
                  session.onBoard && session.editing == nil && websites.isEmpty)
        key(kVK_Escape, "", false)
        await settle()
        let drop = ImageDrop()
        defer { drop.draggingPasteboard.releaseGlobally() }
        drop.draggingLocation = NSPoint(x: addApp.midX, y: window.contentView!.bounds.height - addApp.midY + 36)
        try drop.send(url, to: window)
        await settle()
        try check("Перенос URL из браузера открывает черновик", session.boardDraft?.address == url.absoluteString && websites.isEmpty)
        session.boardDraft?.name = "Apple Developer"
        await settle()
        try snapshot(window, "BoardsLink")
        let liveIcons = arguments.contains("--board-favicons")
        if liveIcons {
            try await click(392, 359, in: window)
            for _ in 0..<32 where session.boardDraft?.loading == true { await settle() }
            try check("Кнопка получает значок с developer.apple.com", session.boardDraft?.picture != nil)
            try snapshot(window, "BoardsLinkIcon")
        }
        key(kVK_Return, "\r", false)
        try check("Return сохраняет ярлык", session.currentBoard?.shortcuts.count == 1 && session.boardDraft == nil)
        guard let first = session.currentBoard else { throw Issue("Доска не создана") }
        let group = first.groups[0].id
        session.editBoard(.page, target: first.id)
        session.boardDraft?.name = "Студия"
        session.saveBoardEditor()
        session.editBoard(.group, target: group)
        session.boardDraft?.name = "Работа"
        session.saveBoardEditor()
        await settle()
        try await click(755, 178, in: window)
        try check("Клик по заметке открывает редактор", session.boardDraft?.action == .note)
        session.boardDraft?.name = "Проверить прототип в светлой теме"
        await settle()
        try snapshot(window, "BoardsNote")
        key(kVK_Return, "\r", true)
        try check("Заметку можно сохранить клавишами ⌘Return", session.currentBoard?.note.contains("прототип") == true)
        func add(_ name: String, _ group: UUID) throws {
            guard let app = catalog.first(where: { $0.englishName == name }) else { throw Issue(name) }
            session.addToBoard(app, page: first.id, group: group)
        }
        session.editBoard(.application, group: group)
        session.boardDraft?.name = "Safari"
        await settle()
        try snapshot(window, "BoardsSingleApp")
        try await click(435, 235, in: window)
        try check("Клик по результату добавляет Safari", session.boardDraft == nil && session.currentBoard?.shortcuts.count == 2)
        try add("Calendar", group)
        try add("Notes", group)
        session.editBoard(.website, group: group)
        session.boardDraft?.name = "GitHub"
        session.boardDraft?.address = "https://github.com/rayout/apsio"
        if liveIcons {
            session.boardDraft?.loadIcon()
            for _ in 0..<32 where session.boardDraft?.loading == true { await settle() }
            try check("Получен значок с github.com", session.boardDraft?.picture != nil)
        }
        session.saveBoardEditor()
        try add("Terminal", group)
        session.editBoard(.group)
        session.boardDraft?.name = "Творчество"
        session.saveBoardEditor()
        guard let art = session.currentBoard?.groups.last?.id else { throw Issue("Группа не создана") }
        try add("Photos", art)
        try add("Music", art)
        try add("Freeform", art)
        session.editBoard(.website, group: art)
        session.boardDraft?.name = "Unsplash"
        session.boardDraft?.address = "https://unsplash.com/"
        session.saveBoardEditor()
        session.editBoard(.application, group: art)
        await settle()
        try snapshot(window, "BoardsApps")
        key(kVK_Escape, "", false)
        session.toggleStartBoard()
        session.editBoard(.page)
        session.boardDraft?.name = "Личное"
        session.saveBoardEditor()
        try check("Создание второй доски переключает страницу", session.boardNumber == 1)
        session.editBoard(.website)
        session.boardDraft?.name = "Apsio"
        session.boardDraft?.address = "https://rayout.github.io/apsio/"
        await settle()
        let iconFile = store.directory.appendingPathComponent("apsio-neutral.png")
        let fixture = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("ProjectResume.iconset/icon_512x512.png")
        try Data(contentsOf: fixture).write(to: iconFile)
        let pictureDrop = ImageDrop()
        defer { pictureDrop.draggingPasteboard.releaseGlobally() }
        pictureDrop.draggingLocation = NSPoint(x: 280, y: 638 - 303)
        try pictureDrop.send(iconFile, to: window)
        await settle()
        for _ in 0..<6 where session.boardDraft?.loading == true { await settle() }
        try FileManager.default.removeItem(at: iconFile)
        try check("Собственная картинка сайта перетащена и сохранена в черновике", session.boardDraft?.picture != nil)
        try snapshot(window, "BoardsLinkPicture")
        key(kVK_Return, "\r", false)
        try check("Ссылка с локальным значком не отправляет запросов", session.boardDraft == nil && websites.isEmpty)
        key(kVK_PageUp, "", false)
        try check("Page Up возвращает на первую доску", session.boardNumber == 0)
        await settle()
        try snapshot(window, "BoardsDark")
        key(kVK_RightArrow, "", false)
        key(kVK_DownArrow, "", false)
        try check("Стрелки переходят к началу второй группы", session.boardCursor == session.currentBoard?.groups.last?.items.first?.id)
        key(kVK_UpArrow, "", false)
        key(kVK_Return, "\r", false)
        try check("Ссылка получает один вызов, окно скрывается", websites == [url] && requests.isEmpty && !window.isVisible)
        delegate.show()
        await settle()
        try check("Повторный показ открывает стартовую доску", session.onBoard && window.isVisible && session.currentBoard?.id == first.id)
        session.query = "developer.apple"
        await settle()
        try snapshot(window, "BoardsSearch")
        key(kVK_Return, "\r", true)
        try check("⌘Return из поиска находит сайт на доске", session.onBoard && session.boardCursor == session.currentBoard?.shortcuts.first?.id)
        session.query = "developer.apple"
        await settle()
        try await click(85, 170, in: window)
        try check("Клик по результату поиска открывает сайт один раз", websites == [url, url] && !window.isVisible)
        delegate.show()
        await settle()
        guard let items = session.currentBoard?.shortcuts, items.count > 2,
              let website = boardItemFrames[items[0].id], let safari = boardItemFrames[items[1].id],
              let month = calendarFrame, let date = clockDateFrame else { throw Issue("Нет координат ярлыков доски") }
        try await click(website.midX, website.midY, in: window)
        try check("Мышь открывает ровно один сайт", websites == [url, url, url] && requests.isEmpty && !window.isVisible)
        delegate.show()
        await settle()
        for (x, y, bundle) in [(safari.midX, safari.midY, "com.apple.Safari"),
                               (date.midX, date.midY - 32, "com.apple.clock"),
                               (month.midX, month.midY, "com.apple.iCal")] {
            let count = requests.count
            let expected = catalog.first { $0.bundle == bundle }?.url
            try await click(x, y, in: window)
            try check("Клик адресован только \(bundle)", requests.count == count + 1 && requests.last == expected &&
                      websites.count == 3 && !window.isVisible)
            delegate.show()
            await settle()
        }
        try await click(861, 609, in: window)
        try check("Правая стрелка листает на вторую доску", session.boardNumber == 1)
        try await click(772, 609, in: window)
        try check("Левая стрелка возвращает первую доску", session.boardNumber == 0)
        if let source = session.currentBoard?.shortcuts.first?.id {
            let change = ImageDrop()
            defer { change.draggingPasteboard.releaseGlobally() }
            guard let lastGroup = session.currentBoard?.groups.last, let firstInGroup = lastGroup.items.first,
                  let secondRow = boardItemFrames[firstInGroup.id] else { throw Issue("Нет второй группы") }
            change.draggingLocation = NSPoint(x: 602, y: window.contentView!.bounds.height - secondRow.midY)
            try change.send(Data(source.uuidString.utf8), kind: .init("local.projectresume.board-shortcut"), to: window)
            await settle()
            try check("Перетаскивание ярлыка на свободное место во второй группе",
                      session.currentBoard?.groups.last?.items.last?.id == source)
            key(kVK_ANSI_Z, "z", true)
            await settle()
            try check("⌘Z возвращает ярлык в первую группу", session.currentBoard?.shortcuts.first?.id == source)
            let reorder = ImageDrop()
            defer { reorder.draggingPasteboard.releaseGlobally() }
            guard let anchor = boardItemFrames[items[2].id] else { throw Issue("Нет цели перестановки") }
            reorder.draggingLocation = NSPoint(x: anchor.midX, y: window.contentView!.bounds.height - anchor.midY)
            try reorder.send(Data(source.uuidString.utf8), kind: .init("local.projectresume.board-shortcut"), to: window)
            await settle()
            try check("Перенос на значок вставляет ярлык перед ним", session.currentBoard?.shortcuts[1].id == source)
            key(kVK_ANSI_Z, "z", true)
            await settle()
        }
        session.preferences.compactHeader = true
        session.preferences.theme = .light
        session.preferences.language = .en
        session.boardCursor = nil
        await settle()
        try snapshot(window, "BoardsLight")
        session.preferences.compactHeader = false
        session.preferences.language = .de
        session.go(Layout.home)
        await settle()
        try snapshot(window, "BoardsGermanHome")
        session.go(Session.boards)
        session.pane = .gridOptions
        session.toggleSettings()
        await settle()
        try snapshot(window, "BoardsGermanSettings")
        session.toggleSettings()
        session.preferences.language = .ru
        session.preferences.theme = .dark
        session.preferences.motion.speed = .quick
        session.showPage(1)
        await settle()
        session.showPage(0)
        await settle()
        try check("Анимация сохраняет выбор страницы", session.currentBoard?.id == first.id && session.boardCount == 2)
        _ = defaults.synchronize()
        print("Boards window OK")
    }

    // Inspect native menus only inside the fixture. Cancel tracking before returning to the test.
    static func menuTitles(_ x: CGFloat, _ y: CGFloat, in window: NSWindow, selecting choice: String? = nil) async throws -> [String] {
        let center = NotificationCenter.default
        var titles: [String] = []
        let token = center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let menu = note.object as? NSMenu else { return }
                let timer = Timer(timeInterval: 0.06, repeats: false) { _ in
                    MainActor.assumeIsolated {
                        titles = menu.items.map(\.title)
                        if let choice, let index = titles.firstIndex(of: choice) {
                            menu.performActionForItem(at: index)
                        }
                        menu.cancelTracking()
                    }
                }
                RunLoop.main.add(timer, forMode: .common)
                RunLoop.main.add(timer, forMode: .eventTracking)
            }
        }
        defer { center.removeObserver(token) }
        try await click(x, y, in: window)
        return titles
    }

    private static func checkEditorFocus(_ delegate: AppDelegate, key: (Int, String, Bool) -> Void) async throws {
        let session = delegate.session!
        let window = delegate.window!
        let grid = try Data(contentsOf: store.file)
        func typeWithoutClick(_ title: String, _ text: () -> String?) async throws {
            await waitForWindow { window.firstResponder is NSTextView && session.modal }
            guard window.firstResponder is NSTextView, session.modal else { throw Issue("Не получен фокус · " + title) }
            key(kVK_ANSI_X, "x", false)
            await waitForWindow { text() == "x" }
            try check("Без щелчка · " + title, text() == "x" && session.query.isEmpty)
            key(kVK_Escape, "", false)
            await settle()
            try check("Esc закрыл редактор · " + title, !session.modal)
        }
        session.preferences.compactHeader = false
        await settle()
        // Open the real menu with animations enabled, then type into the newly mounted field.
        let group = session.t(.boardNewGroup)
        let menu = try await menuTitles(757, 39, in: window, selecting: group)
        try check("Выбор группы в меню открывает редактор", menu.contains(group) && session.boardDraft?.action == .group)
        try snapshot(window, "FocusGroup")
        try await typeWithoutClick("название группы") { session.boardDraft?.name }
        let site = session.t(.boardAddSite)
        _ = try await menuTitles(757, 39, in: window, selecting: site)
        try snapshot(window, "FocusWebsite")
        try await typeWithoutClick("адрес сайта") { session.boardDraft?.address }
        session.preferences.compactHeader = true
        session.editBoard(.application)
        try await typeWithoutClick("поиск приложения") { session.boardDraft?.name }
        session.toggleWidget(.note)
        session.editBoard(.note)
        try await typeWithoutClick("заметка") { session.boardDraft?.name }
        key(kVK_ANSI_N, "n", true)
        try await typeWithoutClick("название папки") { session.draft }
        session.begin(.namePage(0))
        try await typeWithoutClick("название страницы") { session.draft }
        session.preferences.showBoards = true
        await settle()
        session.editBoard(.page)
        try await typeWithoutClick("название доски") { session.boardDraft?.name }
        session.editBoard(.group)
        try await typeWithoutClick("название группы на доске") { session.boardDraft?.name }
        try check("Проверка ввода сохранила сетку без запусков", grid == (try? Data(contentsOf: store.file)) && requests.isEmpty)
    }

    private static func checkFolderBack(_ session: Session, _ window: LauncherWindow) async throws {
        guard let folder = session.grid.first(where: { session.layout.titles[$0] != nil }) else {
            throw Issue("Для проверки области возврата нужна тестовая папка")
        }
        let layout = try Data(contentsOf: store.file)
        for compact in [true, false] {
            session.preferences.compactHeader = compact
            for hit in ["стрелка", "промежуток", "название", "отступ"] {
                session.activate(folder)
                await settle()
                guard let frame = window.pointer.frames[.group(Layout.home)] else {
                    throw Issue("Не найдена кнопка выхода из папки")
                }
                if hit == "стрелка" { try snapshot(window, compact ? "BackCompact" : "BackFull") }
                let x: CGFloat
                switch hit {
                case "стрелка": x = frame.minX + 16
                case "промежуток": x = frame.minX + 36
                case "название": x = frame.maxX - 40
                default: x = frame.maxX - 4
                }
                try await click(x, hit == "название" ? frame.minY + 4 : frame.midY, in: window)
                try check("Назад · \(compact ? "компактная" : "двухстрочная") · \(hit)",
                          frame.height >= 38 && frame.width > 84 && session.atHome && session.selection == folder)
            }
        }
        session.clearSelection()
        try check("Щелчки по названию не меняют раскладку", layout == (try? Data(contentsOf: store.file)) && requests.isEmpty)
    }

    private static func wheel(_ window: LauncherWindow, _ delta: CGFloat, x: CGFloat = 0,
                              phase: NSEvent.Phase = [], momentum: NSEvent.Phase = [],
                              at point: CGPoint = CGPoint(x: 440, y: 380)) {
        let event = FixtureWheel()
        event.owner = window
        event.number = window.windowNumber
        event.point = CGPoint(x: point.x, y: window.contentView!.bounds.height - point.y)
        event.time = ProcessInfo.processInfo.systemUptime
        event.movement = CGPoint(x: x, y: delta)
        event.gesturePhase = phase
        event.inertia = momentum
        event.precise = !phase.isEmpty || !momentum.isEmpty
        window.sendEvent(event)
    }

    private static func checkPageMotion(_ window: LauncherWindow, pageDown: () -> Void) async throws {
        let session = window.session!
        NSApp.setActivationPolicy(.prohibited)
        window.ignoresMouseEvents = true
        window.alphaValue = 0
        window.orderBack(nil)
        session.preferences.compactHeader = true
        session.preferences.desktop.rows = 3
        session.preferences.desktop.columns = 5
        session.preferences.motion.speed = .smooth
        guard var book = session.homeState?.book, let app = catalog.first, session.pageCount >= 3 else {
            throw Issue("Недостаточно страниц для теста")
        }
        var home = BoardPage(widgets: [.note])
        home.note = "Страница с виджетом"
        home.groups = [BoardGroup(name: "Студия", items: [BoardItem(target: .app(BoardApp(app)))])]
        book.pages = [home]
        session.applyHome(book)
        await settle()
        try checkWheelPhases()
        let grid = session.grid
        guard let cell = grid.first, let origin = window.pointer.frames[.center(cell)],
              let bounds = pageLocations[0]?.last, let group = home.groups.first?.id else {
            throw Issue("Нет начальной сетки")
        }
        let groupFrame = window.pointer.frames[.homeGroup(group)]
        let search = window.pointer.searchFrame
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        try check("Начальная страница с виджетом и группой", session.page == 0 && groupFrame != nil &&
                  window.pointer.scrollAreas[home.id]?.canScrollDown == false)
        func verifyTurn(_ from: Int, _ to: Int, animated: Bool, file: String) async throws {
            guard let first = session.grid.first else { throw Issue("Нет значков на странице") }
            await waitForWindow { pageLocations[to]?.isEmpty == false }
            let moving = animated && !reduced
            let blocked = window.pointer.frames[.center(first)] == nil
            try? await Task.sleep(nanoseconds: 75_000_000)
            try snapshot(window, file)
            await waitForWindow { window.pointer.frames[.center(first)] != nil }
            let offsets = (pageLocations[to] ?? []).map { ($0.minX - bounds.minX) / bounds.width }
            let sign: CGFloat = to > from ? 1 : -1
            print("Page \(from) → \(to)", offsets.map { Int($0 * 100) }, "blocked", blocked)
            try check("Страница \(from) → \(to) · направление и режим",
                      session.page == to && blocked == moving &&
                      (offsets.contains { $0 * sign > 0.05 } == moving) &&
                      abs(offsets.last ?? 1) < 0.01)
            try check("Страница \(to) · совпадают цели значков, шапка на месте",
                      window.pointer.searchFrame == search && session.grid.allSatisfy {
                          window.pointer.frames[.center($0)] != nil
                      } && (window.pointer.frames[.homeGroup(group)] != nil) == (to == 0))
            pageLocations.removeAll()
        }
        pageLocations.removeAll()
        wheel(window, -1)
        try await verifyTurn(0, 1, animated: true, file: "TurnWidgets")
        wheel(window, 0, x: -40, phase: .began)
        wheel(window, 0, x: -85, momentum: .changed)
        try await verifyTurn(1, 2, animated: true, file: "TurnPlain")
        wheel(window, 0, x: 43, phase: .began)
        try await verifyTurn(2, 1, animated: true, file: "TurnBack")
        wheel(window, 46, phase: .began)
        try await verifyTurn(1, 0, animated: true, file: "TurnHome")
        try check("Группа и значки вернулись в исходные позиции",
                  window.pointer.frames[.center(cell)] == origin && window.pointer.frames[.homeGroup(group)] == groupFrame)
        for _ in 0..<3 {
            wheel(window, -36, phase: .began)
            try? await Task.sleep(nanoseconds: 50_000_000)
            wheel(window, 36, phase: .began)
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        await settle()
        try check("Разворот свайпа оставил одну рабочую страницу", session.page == 0 &&
                  window.pointer.frames[.center(cell)] == origin && window.pointer.scrollAreas.count == 1)
        pageLocations.removeAll()
        pageDown()
        try await verifyTurn(0, 1, animated: true, file: "TurnKey")
        guard let dot = window.pointer.frames[.page(0)] else { throw Issue("Нет кнопки первой страницы") }
        try await click(dot.midX, dot.midY, in: window)
        try check("Точка возвращает к виджетам с правильной стороны",
                  session.page == 0 && window.pointer.frames[.center(cell)] == origin &&
                  (pageLocations[0]?.contains { $0.minX < bounds.minX - 1 } == true) == !reduced)
        var tall = BoardPage(widgets: [.clock, .note])
        tall.groups = (0..<5).map { BoardGroup(name: "Группа \($0)", items: [BoardItem(target: .app(BoardApp(app)))]) }
        book.pages = [tall, home]
        session.applyHome(book)
        await settle()
        try check("Длинная страница начинается сверху", window.pointer.scrollAreas[tall.id]?.canScrollDown == true)
        pageLocations.removeAll()
        wheel(window, -80)
        await waitForWindow { window.pointer.scrollAreas[tall.id]?.canScrollDown == false }
        try check("Прокрутка внутри длинной страницы сохраняет номер и не запускает слайд",
                  session.page == 0 && window.pointer.scrollAreas[tall.id]?.canScrollUp == true &&
                  window.pointer.scrollAreas[tall.id]?.canScrollDown == false && pageLocations[1] == nil)
        wheel(window, -1)
        await settle()
        try check("На границе листаются две страницы с виджетами",
                  session.page == 1 && window.pointer.scrollAreas[tall.id] == nil &&
                  window.pointer.scrollAreas[home.id]?.canScrollUp == false &&
                  (pageLocations[1]?.contains { $0.minX > bounds.minX + 1 } == true) == !reduced)
        pageLocations.removeAll()
        session.reset()
        await settle()
        try check("Повторный показ возвращает к началу без обратной анимации", session.page == 0 &&
                  window.pointer.scrollAreas[tall.id]?.canScrollUp == false &&
                  pageLocations[0]?.allSatisfy { abs($0.minX - bounds.minX) < 1 } == true)
        book.pages = [home]
        session.applyHome(book)
        session.pane = .motion
        session.toggleSettings()
        await settle()
        try snapshot(window, "TurnSettings")
        if !reduced {
            try check("Найден переключатель перелистывания", !pageMotionSwitch.isEmpty)
            try await click(pageMotionSwitch.midX, pageMotionSwitch.midY, in: window)
            try check("Переключатель отключил только страницы и сохранился",
                      !Preferences(from: defaults).motion[.pages] && session.preferences.motion[.folders] &&
                      session.preferences.motion[.panels] && session.preferences.motion[.window])
        }
        session.toggleSettings()
        await settle()
        pageLocations.removeAll()
        wheel(window, -1)
        try await verifyTurn(0, 1, animated: false, file: "TurnDisabled")
        session.preferences.motion[.pages] = true
        session.preferences.motion.speed = .off
        wheel(window, 32, phase: .began)
        try await verifyTurn(1, 0, animated: false, file: "TurnOff")
        try check("Переходы не меняют раскладку и ничего не запускают", session.grid == grid && requests.isEmpty)
        session.preferences.motion.speed = .automatic
        await settle()
        pageDown()
        guard let item = session.grid.compactMap({ session.apps[$0] }).first else { throw Issue("Нет приложения") }
        await waitForWindow { window.pointer.frames[.center(item.id)] != nil }
        guard let frame = window.pointer.frames[.center(item.id)] else { throw Issue("Нет цели для клика") }
        try await click(frame.midX, frame.midY, in: window)
        try check("После анимации клик попадает ровно в выбранное приложение", requests == [item.url])
    }

    private static func checkWheelPhases() throws {
        let frame = CGRect(x: 32, y: 120, width: 848, height: 464)
        let id = UUID()
        let top = PageScrollArea(id: id, viewport: frame, content: frame.insetBy(dx: 0, dy: -100).offsetBy(dx: 0, dy: 100))
        let bottom = PageScrollArea(id: id, viewport: frame, content: frame.insetBy(dx: 0, dy: -100).offsetBy(dx: 0, dy: -100))
        var router = PageScroll()
        func send(_ y: CGFloat, _ time: TimeInterval, _ area: PageScrollArea,
                  phase: NSEvent.Phase = [], momentum: NSEvent.Phase = []) -> PageScroll.Action {
            router.route(x: 0, y: y, precise: true, phase: phase, momentum: momentum, time: time,
                         location: CGPoint(x: 250, y: 410), area: area)
        }
        try check("Плавное колесо без фаз передаёт прокрутку странице у края",
                  send(-10, 0, top) == .content && send(-12, 0.02, bottom) == .ignore &&
                  send(-14, 0.06, bottom) == .turn(1) && send(-45, 0.09, bottom) == .ignore)
        try check("Инерция свайпа внутри списка не перелистывает страницу у края",
                  send(-26, 1, top, phase: .began) == .content &&
                  send(-33, 1.1, bottom, phase: .changed) == .content &&
                  send(0, 1.2, bottom, phase: .ended) == .content &&
                  send(-50, 1.3, bottom, momentum: .changed) == .content)
        try check("Новый свайп с нижней границы листает вперёд, с верхней — назад",
                  send(-25, 2, bottom, phase: .began) == .turn(1) &&
                  send(32, 3, top, phase: .began) == .turn(-1))
        try check("Разделённые паузой касания не складываются", send(-16, 5, bottom) == .ignore &&
                  send(-18, 6, bottom) == .ignore)
    }

    private static func checkCompactGroup(_ session: Session, _ window: LauncherWindow) async throws {
        guard let app = catalog.first(where: { $0.englishName == "Safari" }) else { throw Issue("Safari") }
        let before = try Data(contentsOf: store.file)
        let grid = session.grid
        session.preferences.compactHeader = true
        session.editBoard(.group)
        session.boardDraft?.name = "Тест"
        session.saveBoardEditor()
        session.addHomeShortcut(app)
        session.clearSelection()
        await settle()
        try snapshot(window, "HomeCompactGroup")
        guard let page = session.homePage, let area = window.pointer.scrollAreas[page.id] else {
            throw Issue("Нет области прокрутки Главной")
        }
        try check("Одна группа и все 32 приложения видны без вертикальной прокрутки",
                  !area.canScrollDown && !area.canScrollUp && grid.count == 32 &&
                  grid.allSatisfy { (window.pointer.frames[.center($0)]?.height ?? 0) > 85 })
        wheel(window, -1)
        await settle()
        try check("Колесо из группы на вторую страницу", session.page == 1 && !session.hasHomeContent)
        wheel(window, -1)
        await settle()
        try check("Колесо со второй страницы на третью", session.page == 2)
        wheel(window, 1)
        await settle()
        wheel(window, 1)
        await settle()
        try check("Обратно с третьей страницы на первую без ручного переключения",
                  session.page == 0 && session.grid == grid && session.homePage == page)
        wheel(window, -8, phase: .began)
        try check("Короткое касание трекпада не листает", session.page == 0)
        wheel(window, -20, phase: .changed)
        await settle()
        wheel(window, -56, phase: .changed)
        wheel(window, 0, phase: .ended)
        wheel(window, -75, momentum: .began)
        wheel(window, -18, momentum: .changed)
        wheel(window, 0, momentum: .ended)
        try check("Один свайп с инерцией переключает страницу ровно один раз", session.page == 1)
        wheel(window, 1)
        await settle()
        session.preferences.compactHeader = false
        await settle()
        try snapshot(window, "HomeRegularGroup")
        try check("С обычной шапкой видны обе границы страницы",
                  session.page == 0 && window.pointer.scrollAreas[page.id]?.canScrollDown == false &&
                  grid.allSatisfy { (window.pointer.frames[.center($0)]?.height ?? 0) > 72 })
        session.history(redo: false)
        session.history(redo: false)
        await settle()
        try check("Группа и перелистывание не меняют сетку и не запускают приложения",
                  requests.isEmpty && !session.hasHomeContent && session.grid == grid &&
                  before == (try? Data(contentsOf: store.file)))

        guard let original = session.homeState?.book else { throw Issue("Нет Главной") }
        var sample = original
        var tall = BoardPage(widgets: [.clock, .week, .note])
        tall.groups = [BoardGroup(name: "Студия", items: catalog.prefix(5).map { BoardItem(target: .app(BoardApp($0))) })]
        var last = BoardPage(widgets: [.clock, .week, .note])
        last.groups = [BoardGroup(name: "Ссылки", items: catalog.suffix(4).map { BoardItem(target: .app(BoardApp($0))) })]
        sample.pages = [page, tall, last]
        session.applyHome(sample)
        session.showPage(2)
        await settle()
        try snapshot(window, "HomePartial")
        if session.grid.count <= session.columns {
            try check("Последняя неполная страница не прокручивается через пустые места",
                      window.pointer.scrollAreas[last.id]?.canScrollDown == false &&
                      session.grid.allSatisfy { (window.pointer.frames[.center($0)]?.height ?? 0) > 85 })
        }
        wheel(window, 1)
        await settle()
        try check("Возврат к длинной странице открывает её сверху",
                  session.page == 1 && window.pointer.scrollAreas[tall.id]?.canScrollUp == false)
        wheel(window, 1)
        await settle()
        try check("Колесо с верхней границы длинной второй страницы возвращает на первую", session.page == 0)
        session.applyHome(original)
        await settle()
    }

    private static func checkHome(_ delegate: AppDelegate, key: (Int, String, Bool) -> Void,
                                  drag: (String, Destination, CGFloat) throws -> Void) async throws {
        let session = delegate.session!
        let window = delegate.window!
        let grid = session.grid
        let saved = try Data(contentsOf: store.file)
        var websites = [URL]()
        session.openWebsite = { websites.append($0); return true }
        session.preferences.motion.speed = .off
        session.preferences.desktop.accent = .lime
        guard let photos = catalog.first(where: { $0.englishName == "Photos" }) else { throw Issue("Photos") }
        guard let mail = catalog.first(where: { $0.englishName == "Mail" }) else { throw Issue("Mail") }
        try check("Главная сразу доступна без досок", session.atHome && !session.preferences.showBoards && !session.hasHomeContent)
        if !window.isKeyWindow {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            await waitForWindow { window.isKeyWindow }
        }
        try checkWheelPhases()
        try await checkCompactGroup(session, window)
        try await checkFolderBack(session, window)
        key(kVK_ANSI_N, "n", true)
        try check("⌘N сохранил действие новой папки", session.editing != nil && session.boardDraft == nil)
        key(kVK_Escape, "", false)
        await settle()
        let add = try await menuTitles(757, 39, in: window)
        try check("На Главной можно добавить группу, виджет, ссылку или избранное",
                  [Phrase.boardNewGroup, .boardWidgets, .boardAddSite, .favorite].allSatisfy { add.contains(session.t($0)) })
        session.toggleWidget(.clock)
        await settle()
        try snapshot(window, "HomeClock")
        session.toggleWidget(.week)
        session.toggleWidget(.note)
        await settle()
        try await click(756, 180 + (quickBars[.recents]?.height ?? 0), in: window)
        try check("Виджет на Главной открыл заметку", session.boardDraft?.action == .note && session.atHome)
        session.boardDraft?.name = "Выбрать обложку для альбома"
        key(kVK_Return, "\r", true)
        try check("Заметка сохранена на Главной", session.homePage?.note == "Выбрать обложку для альбома")
        session.editBoard(.group)
        session.boardDraft?.name = "Студия"
        key(kVK_Return, "\r", false)
        guard let group = session.homePage?.groups.first?.id else { throw Issue("Нет группы") }
        await settle()
        try snapshot(window, "HomeEmptyGroup")
        try check("Пустая группа доступна как цель перетаскивания", window.pointer.frames[.homeGroup(group)] != nil)
        try drag(photos.id, .homeGroup(group), 0.5)
        await settle()
        try check("Перенос из сетки сохраняет исходный значок", session.homePage?.shortcuts.count == 1 && session.grid == grid)
        session.editBoard(.website, group: group)
        session.boardDraft?.address = "https://unsplash.com/"
        session.boardDraft?.name = "Unsplash"
        session.saveBoardEditor()
        let url = URL(string: "https://unsplash.com/")!
        for name in ["Freeform", "Preview", "QuickTime Player"] {
            guard let app = catalog.first(where: { $0.englishName == name }) else { throw Issue(name) }
            session.addHomeShortcut(app, group: group)
        }
        session.clearSelection()
        await settle()
        try snapshot(window, "HomeWidgets")
        try check("Часть сетки видна под группой и не перехватывает панель",
                  window.pointer.frames[.center(mail.id)] != nil &&
                  window.pointer.frames[.center(mail.id)]!.minY > window.pointer.frames[.homeGroup(group)]!.maxY)
        guard let homeID = session.homePage?.id else { throw Issue("Нет страницы с виджетами") }
        try check("Длинная страница начинается сверху", window.pointer.scrollAreas[homeID]?.canScrollDown == true &&
                  window.pointer.scrollAreas[homeID]?.canScrollUp == false)
        wheel(window, -1)
        await waitForWindow { window.pointer.scrollAreas[homeID]?.canScrollUp == true }
        try check("Колесо сначала прокручивает содержимое", session.page == 0 &&
                  window.pointer.scrollAreas[homeID]?.canScrollUp == true)
        let presentation = session.presentation
        session.hide()
        delegate.show()
        await waitForWindow { window.pointer.scrollAreas[homeID]?.canScrollUp == false }
        try check("Повторный показ возвращает прокрученную Главную к началу без перестройки сетки",
                  session.page == 0 && session.presentation == presentation &&
                  window.pointer.scrollAreas[homeID]?.canScrollUp == false &&
                  window.pointer.scrollAreas[homeID]?.canScrollDown == true)
        wheel(window, -60)
        await waitForWindow { window.pointer.scrollAreas[homeID]?.canScrollDown == false }
        await settle()
        try snapshot(window, "HomeBottom")
        try check("В конце страницы полностью видны все четыре ряда", session.page == 0 &&
                  window.pointer.scrollAreas[homeID]?.canScrollDown == false &&
                  grid.allSatisfy { (window.pointer.frames[.center($0)]?.height ?? 0) > 100 })
        wheel(window, -1)
        await settle()
        try check("Следующее движение у нижнего края листает вперёд", session.page == 1)
        wheel(window, 1)
        await settle()
        wheel(window, -1, at: CGPoint(x: 500, y: 610))
        await settle()
        try check("Над нижней панелью колесо сразу переключает страницу", session.page == 1)
        wheel(window, 1)
        await settle()
        wheel(window, -4, x: -40, phase: .began)
        wheel(window, 0, phase: .ended)
        await settle()
        try check("Горизонтальный свайп не застревает в списке", session.page == 1)
        wheel(window, 1)
        await settle()
        key(kVK_RightArrow, "", false)
        key(kVK_RightArrow, "", false)
        key(kVK_Return, "\r", false)
        try check("Return на домашней ссылке открывает один адрес", websites == [url] && requests.isEmpty && !window.isVisible)
        delegate.show()
        await settle()
        key(kVK_RightArrow, "", false)
        key(kVK_DownArrow, "", false)
        for _ in 1..<session.rows { key(kVK_DownArrow, "", false) }
        await settle()
        try snapshot(window, "HomeScrolled")
        guard let focused = session.selection else { throw Issue("Не выбран значок сетки") }
        try check("При навигации видна последняя строка сетки", focused == grid[session.columns * (session.rows - 1)] &&
                  (window.pointer.frames[.center(focused)]?.height ?? 0) > 60)
        key(kVK_PageDown, "", false)
        await settle()
        try check("Вторая страница без лишних виджетов", session.page == 1 && !session.hasHomeContent &&
                  window.pointer.frames[.homeGroup(group)] == nil)
        session.toggleWidget(.week)
        await settle()
        try snapshot(window, "HomeWeek")
        session.toggleWidget(.week)
        session.toggleWidget(.note)
        session.editBoard(.note)
        session.boardDraft?.name = "Утвердить макеты лендинга, сверить тексты для мобильной версии и отправить обложку в печать."
        session.saveBoardEditor()
        await settle()
        try snapshot(window, "HomeNote")
        key(kVK_PageUp, "", false)
        await settle()
        try check("Первая страница вернула полный набор", session.page == 0 && session.homePage?.widgets.count == 3)
        session.query = "unsplash"
        await settle()
        try snapshot(window, "HomeSearch")
        key(kVK_Return, "\r", true)
        await settle()
        try check("Из поиска можно попасть прямо в группу на Главной", session.atHome && session.boardCursor != nil)
        session.preferences.popularityDays = 7
        session.activate(mail.id)
        delegate.show()
        await settle()
        try check("После одного запуска приложение первое и не вытесняет группы", session.grid.first == mail.id &&
                  session.homePage?.shortcuts.count == 5 && session.launchCount(mail.id) == 1 && requests == [mail.url])
        session.preferences.language = .en
        session.preferences.theme = .light
        session.preferences.compactHeader = true
        await settle()
        try snapshot(window, "HomeWidgetsLight")
        try check("Перевод интерфейса сохраняет данные группы и заметки", session.groupTitle(session.homePage!.groups[0]) == "Студия" &&
                  session.homePage?.note == "Выбрать обложку для альбома")
        session.preferences.compactHeader = false
        session.preferences.language = .ru
        session.preferences.theme = .dark
        session.pane = .gridOptions
        session.toggleSettings()
        await settle()
        try snapshot(window, "HomeOrder")
        let periods = try await menuTitles(630, 400, in: window,
                                           selecting: session.t(.popularityOption, "14"))
        try check("Порядок на Главной предлагает ручной режим и три периода",
                  periods.contains(session.t(.popularityManual)) && [7, 14, 30].allSatisfy {
                      periods.contains(session.t(.popularityOption, String($0)))
                  })
        try check("Выбор периода в меню меняет окно без сброса частоты",
                  session.preferences.popularityDays == 14 && session.launchCount(mail.id) == 1)
        session.toggleSettings()
        session.preferences.hideHomeExtras = true
        await settle()
        try snapshot(window, "HomePopular")
        session.preferences.popularityDays = 0
        await settle()
        try check("Обычная Главная восстанавливается без перезаписи сетки",
                  !session.hasHomeContent && session.grid == grid && saved == (try? Data(contentsOf: store.file)))

        // The website uses a localized sample, never the active user's own apps or text.
        session.preferences.hideHomeExtras = false
        session.preferences.theme = .light
        await settle()
        try snapshot(window, "HomeSiteRU")
        session.preferences.language = .en
        session.editBoard(.group, target: group)
        session.boardDraft?.name = "Studio"
        session.saveBoardEditor()
        session.editBoard(.note)
        session.boardDraft?.name = "Pick the album artwork"
        session.saveBoardEditor()
        session.clearSelection()
        await settle()
        try check("Для сайта готова английская тестовая Главная", session.homePage?.note == "Pick the album artwork" &&
                  session.homePage?.groups.first?.name == "Studio" && session.homePage?.shortcuts.count == 5)
        try snapshot(window, "HomeSiteEN")
        session.preferences.popularityDays = 7
        session.toggleSettings()
        await settle()
        try snapshot(window, "HomeSiteOrderEN")
    }

    // Send the same open-application request as an “Open application” key, to the fixture only.
    private static func checkReopen(_ delegate: AppDelegate) async throws {
        let session = delegate.session!
        let window = delegate.window!
        let before = try Data(contentsOf: store.file)
        guard Bundle.main.bundleIdentifier == "local.projectresume.launcher.windowtests" else {
            throw Issue("Для проверки нужна изолированная сборка")
        }
        func request(visible: Bool, copy: URL? = nil, settleAfter: Bool = true) async throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            process.arguments = copy.map { ["-n", "-W", $0.path, "--args", "--relay-check"] } ?? [Bundle.main.bundlePath]
            try process.run()
            for _ in 0..<45 {
                try await Task.sleep(nanoseconds: 50_000_000)
                if !process.isRunning && window.isVisible == visible && (!visible || window.isKeyWindow) { break }
            }
            if settleAfter { await settle() }
            let via = copy == nil ? "Повторный open" : "Вторая копия"
            try check(visible ? via + " показывает одно окно" : via + " прячет окно и оставляет процесс",
                      !process.isRunning && process.terminationStatus == 0 &&
                      window.isVisible == visible && (!visible || window.isKeyWindow) &&
                      NSApp.windows.filter { $0 is LauncherWindow }.count == 1 && window === delegate.window)
        }
        await waitForWindow { window.isKeyWindow && NSApp.isActive }
        try check("Холодный запуск открыл Apsio с фокусом клавиатуры",
                  window.isVisible && window.isKeyWindow && NSApp.isActive)
        // Deactivate alone can leave a menu-bar app active with no key window.
        NSApp.hide(nil)
        await waitForWindow { NSApp.isHidden && !NSApp.isActive }
        NSApp.unhideWithoutActivation()
        await waitForWindow { window.isVisible && !NSApp.isHidden }
        try check("Окно перед повторным вызовом видно на заднем плане",
                  window.isVisible && !window.isKeyWindow && !NSApp.isActive)
        try await request(visible: true)
        try check("Фоновое окно возвращается на передний план", window.isKeyWindow && NSApp.isActive)
        try await request(visible: false)
        try await request(visible: true)
        NSApp.hide(nil)
        await settle()
        try check("Приложение скрыто через macOS", NSApp.isHidden)
        try await request(visible: true, settleAfter: false)
        try check("Скрытое через macOS приложение снова видно", !NSApp.isHidden && window.isVisible)
        try await request(visible: false)
        try await request(visible: true)
        NSApp.hide(nil)
        await waitForWindow { NSApp.isHidden && !NSApp.isActive }
        delegate.toggleLauncher()
        await waitForWindow { window.isKeyWindow && NSApp.isActive }
        try check("Вызов через обработчик клавиши возвращает окно с фокусом",
                  !NSApp.isHidden && window.isVisible && window.isKeyWindow && NSApp.isActive)
        session.begin(.create(parent: Layout.home, items: []))
        session.draft = "Черновик"
        try await request(visible: false)
        try await request(visible: true)
        try check("Черновик пережил повторный запуск", session.editing != nil && session.draft == "Черновик")
        session.cancel()
        session.preferences.desktop.icons = .dockAndMenu
        await settle()
        try await request(visible: false)
        try await request(visible: true)
        window.miniaturize(nil)
        await settle()
        try await request(visible: true)
        try check("Свёрнутое окно разворачивается", !window.isMiniaturized)
        session.preferences.desktop.icons = .invisible
        await settle()
        window.performClose(nil)
        await settle()
        try await request(visible: true)
        try await request(visible: false)
        try await request(visible: true)
        let alternate = store.directory.appendingPathComponent("OtherLocation.app", isDirectory: true)
        try FileManager.default.copyItem(at: Bundle.main.bundleURL, to: alternate)
        try await request(visible: false, copy: alternate)
        try await request(visible: true, copy: alternate)
        let copies = NSRunningApplication.runningApplications(withBundleIdentifier: "local.projectresume.launcher.windowtests")
        try check("Два пути оставляют только исходный процесс", copies.count == 1 &&
                  copies.first?.processIdentifier == ProcessInfo.processInfo.processIdentifier)
        try await checkRapidToggle(delegate)
        try check("Раскладка сохранена и других запусков нет", requests.isEmpty && before == (try? Data(contentsOf: store.file)))
    }

    // Exercise the real window and its delegate. Hold the system reply instead
    // of opening an application or a document outside the fixture.
    private static func checkPendingLaunch(_ delegate: AppDelegate) async throws {
        let session = delegate.session!
        let window = delegate.window!
        let original = try Data(contentsOf: store.file)
        guard let safari = catalog.first(where: { $0.englishName == "Safari" }) else { throw Issue("Missing fixture") }
        deferOpen = true
        defer { deferOpen = false; launchReply = nil }
        session.query = "Safari"
        session.activate(session.selection)
        try check("Окно скрывается сразу, пока система ещё запускает приложение",
                  !window.isVisible && session.busy && requests == [safari.url] && launchReply != nil)
        delegate.toggleLauncher()
        await waitForWindow { window.isKeyWindow }
        session.createFolder()
        session.draft = "Черновик"
        launchReply?(true)
        await settle()
        try check("Повторный вызов и ввод в редакторе переживают запоздалый ответ",
                  !session.busy && window.isKeyWindow && window.isVisible && session.modal && session.draft == "Черновик")
        session.cancel()
        launchReply = nil
        session.query = "Safari"
        session.activate(session.selection)
        try check("Следующий запуск принят", !window.isVisible && launchReply != nil && requests.count == 2)
        launchReply?(false)
        await waitForWindow { window.isKeyWindow }
        try check("При отказе системы вернулось одно активное окно с запросом и ошибкой",
                  window.isVisible && window.isKeyWindow && session.query == "Safari" && session.selection == safari.id &&
                  session.notice?.key == .launchFailed && NSApp.windows.filter { $0 is LauncherWindow }.count == 1)
        launchReply = nil
        let file = store.directory.appendingPathComponent("Demo.txt")
        session.openDocuments = { urls, item, reply in
            if item.id == safari.id && urls == [file] { launchReply = reply }
        }
        try check("Передача документа скрыла окно до ответа",
                  session.documents([file], to: safari.id) && !window.isVisible && launchReply != nil)
        delegate.toggleLauncher()
        await waitForWindow { window.isKeyWindow }
        session.query = "Notes"
        launchReply?(true)
        await settle()
        try check("Ответ на передачу документа сохраняет новый поиск и раскладку",
                  window.isVisible && window.isKeyWindow && session.query == "Notes" &&
                  session.notice == nil && (try? Data(contentsOf: store.file)) == original)
    }

    private static func checkRapidToggle(_ delegate: AppDelegate) async throws {
        let window = delegate.window!
        let session = delegate.session!
        // Keep only an edge of the fixture onscreen during rapid toggles.
        window.hasShadow = false
        if let screen = window.screen {
            window.setFrameOrigin(.init(x: screen.frame.maxX - 2, y: screen.frame.minY + 1))
        }
        session.preferences.motion.speed = .automatic
        await waitForWindow { NSApp.isActive && window.isKeyWindow }
        guard window.isVisible && window.isKeyWindow && NSApp.isActive else {
            throw Issue("Для проверки частых вызовов нужно активное тестовое окно")
        }
        var shows = 0, hides = 0
        for delay in [70, 32, 12] {
            for _ in 0..<12 {
                let wasVisible = window.isVisible
                delegate.toggleLauncher()
                guard window.isVisible != wasVisible, window.alphaValue == 1 else {
                    throw Issue("Пропущено переключение или окно стало прозрачным после \(shows + hides) вызовов")
                }
                if window.isVisible {
                    shows += 1
                    window.contentView?.layoutSubtreeIfNeeded()
                    window.displayIfNeeded()
                    CATransaction.flush()
                } else { hides += 1 }
                try await Task.sleep(for: .milliseconds(delay))
            }
        }
        await waitForWindow { NSApp.isActive && window.isKeyWindow }
        try check("36 вызовов подряд, по 18 показов и скрытий, одно активное окно",
                  shows == 18 && hides == 18 && window.isVisible && window.isKeyWindow &&
                  NSApp.windows.filter { $0 is LauncherWindow }.count == 1)
        delegate.toggleLauncher()
        try check("Скрытие прерывает незавершённое появление",
                  !window.isVisible && window.contentView?.layer?.animation(forKey: "Apsio.appearance") == nil)
        session.preferences.motion[.window] = false
        delegate.toggleLauncher()
        await waitForWindow { NSApp.isActive && window.isKeyWindow }
        try check("При отключённом эффекте окно сразу видно и оно активно",
                  window.isVisible && window.isKeyWindow && window.alphaValue == 1 &&
                  window.contentView?.layer?.animation(forKey: "Apsio.appearance") == nil)
    }

    private static func checkFavoriteDrops(_ delegate: AppDelegate, escape: () -> Void) async throws {
        let session = delegate.session!
        let window = delegate.window!
        let pointer = window.pointer
        let original = session.layout
        session.preferences.motion.speed = .off
        session.preferences.desktop.accent = .lime
        func point(_ frame: CGRect?, fraction: CGFloat = 0.5, line: Int = #line) throws -> CGPoint {
            guard let frame, !frame.isEmpty else {
                print("Favorites panel geometry", session.showsQuickStrip, session.atHome, session.searching,
                      session.grid.count, session.page, pointer.frames.count, pointer.shortcutFrames.count,
                      pointer.frames[.favorites] as Any, quickBars.count, window.isVisible)
                throw Issue("Не найдена цель переноса в строке \(line)")
            }
            return CGPoint(x: frame.minX + fraction * frame.width, y: frame.midY)
        }
        func mouse(_ type: NSEvent.EventType, _ p: CGPoint) {
            let location = NSPoint(x: p.x, y: window.contentView!.bounds.height - p.y)
            window.sendEvent(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
        }
        func drag(_ start: CGRect?, to p: CGPoint, expecting hit: Bool = true,
                  capture: String? = nil, line: Int = #line) async throws {
            mouse(.leftMouseDown, try point(start, line: line))
            mouse(.leftMouseDragged, p)
            if let capture {
                await settle()
                try snapshot(window, capture)
            }
            try check("Подсветка цели соответствует допустимости переноса", (session.hovering == .favorites) == hit)
            mouse(.leftMouseUp, p)
            await settle()
            try check("Завершение переноса очистило подсветку и превью",
                      !pointer.tracking && pointer.preview == nil && session.hovering == nil && !session.offeringFavorites)
        }
        func movePin(_ id: String, to p: CGPoint, expecting target: Destination?,
                     capture: String? = nil, cancel: Bool = false, line: Int = #line) async throws {
            mouse(.leftMouseDown, try point(pointer.shortcutFrames[id], line: line))
            mouse(.leftMouseDragged, p)
            await settle()
            try check("Перенос закреплённого значка показывает верную цель (\(line))",
                      session.movingFavorite == id && session.hovering == target && pointer.preview != nil)
            if let capture { try snapshot(window, capture) }
            if cancel { escape() }
            mouse(.leftMouseUp, p)
            await settle()
            try check("Перенос в избранном завершился без запуска программы",
                      !pointer.tracking && pointer.preview == nil && session.hovering == nil &&
                      session.movingFavorite == nil && !session.offeringFavorites && requests.isEmpty)
        }
        guard let safari = catalog.first(where: { $0.englishName == "Safari" }),
              let notes = catalog.first(where: { $0.englishName == "Notes" }),
              let calendar = catalog.first(where: { $0.englishName == "Calendar" }) else { throw Issue("Missing fixture") }
        delegate.show()
        await settle()
        await waitForWindow { quickBars[.recents] != nil && quickBars[.favorites] != nil && pointer.frames[.favorites] != nil }
        let left = try point(quickBars[.favorites], fraction: 0.92)
        let right = try point(quickBars[.recents])
        try check("Цель занимает только левую часть полосы", pointer.frames[.favorites] == quickBars[.favorites] &&
                  pointer.frames[.favorites]?.contains(left) == true && pointer.frames[.favorites]?.contains(right) == false)
        try await drag(pointer.frames[.center(safari.id)], to: left, capture: "FavoriteDrag")
        try check("Пустая область закрепляет без запуска и перестановки",
                  session.favoriteIDs == [safari.id] && original.contents == session.layout.contents && requests.isEmpty)
        try await drag(pointer.frames[.center(safari.id)], to: left, expecting: false)
        try await drag(pointer.frames[.center(notes.id)], to: right, expecting: false)
        try check("Повтор и сброс в недавние ничего не меняют", session.favoriteIDs == [safari.id])
        try await drag(pointer.shortcutFrames[notes.id], to: try point(pinFrame))
        try check("Подсказку можно закрепить через плюс без открытия",
                  requests.isEmpty && session.favoriteIDs == [safari.id, notes.id] && !session.starterIDs.contains(notes.id))
        mouse(.leftMouseDown, try point(pointer.frames[.center(calendar.id)]))
        mouse(.leftMouseDragged, left)
        escape()
        mouse(.leftMouseUp, left)
        try check("Escape отменяет перенос", !pointer.tracking && !session.offeringFavorites &&
                  session.favoriteIDs == [safari.id, notes.id] && requests.isEmpty)
        session.history(redo: false)
        session.history(redo: false)
        session.preferences.showRecents = false
        await settle()
        let start = pointer.frames[.center(notes.id)]
        let search = try point(pointer.frames[.favorites])
        try check("Без полосы доступна временная цель вверху", quickBars.isEmpty && search.y < 70)
        try await drag(start, to: search, capture: "FavoriteHiddenStrip")
        guard let compact = pointer.frames[.favorites] else { throw Issue("Нет области для второго закрепления") }
        try check("Первое закрепление открывает компактную область без пустого хвоста",
                  session.favoriteIDs == [notes.id] && compact.width > 100 && compact.width < 400 &&
                  compact == quickBars[.favorites] && compact.minY > search.y)
        let drop = ImageDrop()
        drop.includeTiles = true
        drop.draggingLocation = NSPoint(x: compact.maxX - 7, y: window.contentView!.bounds.height - compact.midY)
        try drop.send(calendar.url, to: window)
        await waitForWindow { session.favoriteIDs.contains(calendar.id) }
        try check("Системный перенос URL программы принимается без запуска",
                  session.favoriteIDs == [notes.id, calendar.id] && requests.isEmpty)
        session.preferences.compactHeader = true
        session.query = "Safari"
        await settle()
        try await drag(pointer.frames[.center(safari.id)], to: try point(pointer.frames[.favorites]), capture: "FavoriteSearch")
        try check("Поиск остаётся после закрепления через компактную шапку",
                  session.query == "Safari" && session.selection == safari.id && session.favoriteIDs.last == safari.id)
        session.query = ""
        session.preferences.showRecents = true
        await settle()
        let saved = try store.readLayout()
        try check("Все закрепления сохраняются отдельно от сетки",
                  saved.favorites == session.favoriteIDs && saved.contents == original.contents && requests.isEmpty)
        try await movePin(notes.id, to: try point(pointer.shortcutFrames[safari.id]),
                          expecting: .moveFavorite(anchor: safari.id, after: true), capture: "PinInsert")
        try check("Первый значок стал последним и сохранился",
                  try store.readLayout().favorites == [calendar.id, safari.id, notes.id])
        try await movePin(notes.id, to: try point(pointer.shortcutFrames[calendar.id]),
                          expecting: .moveFavorite(anchor: calendar.id, after: false))
        try check("Последний значок вернулся на первое место", session.favoriteIDs == saved.favorites)
        try await movePin(notes.id, to: try point(quickBars[.recents]), expecting: nil)
        try await movePin(notes.id, to: CGPoint(x: -10, y: 180), expecting: nil)
        let tile = try point(pointer.frames[.center(safari.id)])
        try await movePin(notes.id, to: tile, expecting: .removeFavorite, cancel: true)
        try check("Сброс мимо сетки и Escape оставляют избранное на месте", session.favoriteIDs == saved.favorites)
        try await movePin(notes.id, to: tile, expecting: .removeFavorite, capture: "PinRemove")
        let unpinned = try store.readLayout()
        try check("Сброс на другую программу убирает только закрепление",
                  unpinned.favorites == [calendar.id, safari.id] && unpinned.contents == original.contents)
        session.history(redo: false)
        await settle()
        try check("Одна отмена возвращает именно прежний порядок", session.favoriteIDs == saved.favorites)
        // The surrounding strip must not swallow a document meant for a pinned app.
        let document = store.directory.appendingPathComponent("Example.txt")
        try Data("Example".utf8).write(to: document)
        let openDocuments = session.openDocuments
        var delivered = false
        session.openDocuments = { urls, item, reply in
            delivered = item.id == notes.id && urls == [document]
            reply(false) // Keep the fixture open without asking a real app to read the file.
        }
        let iconPoint = try point(quickButtons[notes.id])
        let fileDrop = ImageDrop()
        fileDrop.includeTiles = true
        fileDrop.draggingLocation = NSPoint(x: iconPoint.x, y: window.contentView!.bounds.height - iconPoint.y)
        try fileDrop.send(document, to: window)
        await waitForWindow { delivered }
        session.openDocuments = openDocuments
        try check("Документ попадает только в закреплённую программу и не меняет избранное",
                  delivered && session.favoriteIDs == saved.favorites && requests.isEmpty)
        session.notice = nil
        guard let recent = session.starterIDs.first, let icon = pointer.shortcutFrames[recent] else {
            throw Issue("Нет подсказок в панели")
        }
        try await click(icon.midX, icon.midY, in: window)
        try check("Щелчок по подсказке запускает только её и скрывает окно",
                  requests == [session.apps[recent]!.url] && !window.isVisible)
        delegate.show()
        await settle()
        // A re-shown window can keep the same geometry without a new
        // onGeometryChange callback. Exercise the live drag hit map directly.
        try await drag(pointer.shortcutFrames[recent], to: try point(pointer.frames[.favorites], fraction: 0.06))
        try check("Перенос из недавних на звезду исключает повтор и не запускает программу",
                  session.favoriteIDs.last == recent && !session.lastOpenedIDs.contains(recent) && requests.count == 1)
        try await checkFocusLoss(delegate)
        try await checkWidgetLinks(delegate)
    }

    private static func checkFolderButtons(_ session: Session, _ window: LauncherWindow) async throws {
        // Convert a window-local AppKit event, never post to the global event stream.
        func mouse(_ button: Int) throws {
            for type in [NSEvent.EventType.otherMouseDown, .otherMouseUp] {
                guard let base = NSEvent.mouseEvent(with: type, location: CGPoint(x: 350, y: 170),
                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1), let raw = base.cgEvent
                else { throw Issue("Не создать событие боковой кнопки") }
                raw.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button))
                raw.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window.windowNumber))
                raw.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(window.windowNumber))
                guard let event = NSEvent(cgEvent: raw), event.window === window,
                      event.buttonNumber == button, event.type == type else {
                    throw Issue("Событие мыши не относится к тестовому окну")
                }
                window.sendEvent(event)
            }
        }
        func shortcut(_ code: Int, _ characters: String) throws {
            guard let input = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: characters, charactersIgnoringModifiers: characters, isARepeat: false,
                keyCode: UInt16(code)) else { throw Issue("Нет клавиатурного события") }
            NSApp.sendEvent(input)
        }

        let before = session.layout
        let launches = requests.count
        session.begin(.create(parent: Layout.home, items: []))
        session.draft = "Outer"
        session.submit()
        guard let outer = session.selection else { throw Issue("Нет внешней папки") }
        session.activate(outer)
        session.begin(.create(parent: outer, items: []))
        session.draft = "Inner"
        session.submit()
        guard let inner = session.selection else { throw Issue("Нет внутренней папки") }
        await settle()
        guard let tile = window.pointer.frames[.center(inner)] else { throw Issue("Нет значка вложенной папки") }
        try await click(tile.midX, tile.midY, in: window)
        try check("Клик открыл вложенную папку", session.group == inner)
        try mouse(3)
        try check("Нажатие и отпускание Back вернули ровно на один уровень", session.group == outer && session.selection == inner)
        try mouse(3)
        try mouse(3)
        try check("Повтор Back в корне не закрыл окно", session.atHome && window.isVisible && session.selection == outer)
        try mouse(4)
        try check("Forward вернул на уровень с выделенным значком", session.group == outer && session.selection == inner)
        try mouse(4)
        try check("Второе нажатие Forward открыло вложенную папку", session.group == inner)
        try shortcut(kVK_ANSI_LeftBracket, "[")
        try check("Браузерное ⌘[ идёт назад", session.group == outer)
        try shortcut(kVK_ANSI_RightBracket, "]")
        try check("Браузерное ⌘] идёт вперёд", session.group == inner)
        session.createFolder()
        session.draft = "Unsaved"
        try mouse(3)
        try check("Back не закрывает редактор", session.group == inner && session.draft == "Unsaved" && session.editing != nil)
        session.cancel()
        session.query = "Safari"
        try mouse(3)
        try check("Боковая кнопка не меняет строку поиска", session.query == "Safari" && session.group == inner)
        session.query = ""
        session.go(Layout.home)
        session.history(redo: false)
        session.history(redo: false)
        await settle()
        try check("Переходы ничего не запустили и не заняли шаги отмены",
                  window.isVisible && session.atHome && requests.count == launches && session.layout == before)
    }

    private static func checkMonthButtons(_ session: Session, _ window: LauncherWindow) async throws {
        let calendar = Calendar.current
        guard let current = calendarStart, let previous = monthButtons[-1], let today = monthButtons[0],
              let next = monthButtons[1], let frame = calendarFrame else { throw Issue("Нет кнопок месяца") }
        let count = requests.count
        let original = session.grid
        let page = session.homePage
        let first = calendar.dateInterval(of: .month, for: Date())!.start
        try check("Открыт полный текущий месяц", first == current && frame.height > 100)
        try await click(previous.midX, previous.midY, in: window)
        try check("Левая стрелка листает ровно на месяц назад", calendarStart == calendar.date(byAdding: .month, value: -1, to: current))
        try await click(next.midX, next.midY, in: window)
        try await click(next.midX, next.midY, in: window)
        try check("Правая стрелка работает и через границу года",
                  calendarStart == calendar.date(byAdding: .month, value: 1, to: current))
        try snapshot(window, "MonthNext")
        try await click(today.midX, today.midY, in: window)
        try check("Кнопка Сегодня вернулась к текущему месяцу без запуска и сдвига сетки",
                  calendarStart == current && calendarFrame == frame && session.homePage == page &&
                  session.grid == original && window.isVisible && requests.count == count)
    }

    private static func checkWidgetLinks(_ delegate: AppDelegate) async throws {
        let session = delegate.session!
        let window = delegate.window!
        func show() async throws {
            delegate.show()
            await waitForWindow { window.isKeyWindow && NSApp.isActive }
            await settle()
            try check("Вернулись на главную", window.isKeyWindow && session.atHome)
        }
        session.preferences.hideHomeExtras = false
        session.query = ""
        session.go(Layout.home)
        if session.homeState == nil { session.loadHome() }
        let widgets: [BoardWidget] = [.clock, .week, .folders, .disks]
        for widget in widgets where session.surfacePage?.widgets.contains(widget) == false { session.toggleWidget(widget) }
        guard let page = session.surfacePage, page.widgets == widgets,
              let clock = catalog.first(where: { $0.bundle == "com.apple.clock" }),
              let calendar = catalog.first(where: { $0.bundle == "com.apple.iCal" }) else {
            throw Issue("Не найден виджет, Календарь или Часы")
        }
        let target = store.directory.appendingPathComponent("Example Folder", isDirectory: true)
        let invalid = store.directory.appendingPathComponent("Example.app", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: invalid, withIntermediateDirectories: true)
        let link = store.directory.appendingPathComponent("Shortcut")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: invalid)
        try check("Значок папки не запускает приложения, их ссылки или документы",
                  FolderWidget.directory(invalid) == nil && FolderWidget.directory(link) == nil &&
                  FolderWidget.directory(store.directory.appendingPathComponent("Example.txt")) == nil &&
                  FolderWidget.directory(target.appendingPathComponent("Absent")) == nil)
        session.chooseFolder(target, at: 2, on: page.id)
        var folders: [URL] = []
        let previous = session.openFolder
        defer { session.openFolder = previous }
        session.openFolder = { folders.append($0); return true }
        await settle()
        try await checkFolderButtons(session, window)
        try await checkMonthButtons(session, window)
        try snapshot(window, "QuickWidgets")
        guard let folder = folderButtons[2], let month = calendarFrame, let date = clockDateFrame,
              let pin = session.favoriteIDs.first, let pinFrame = window.pointer.shortcutFrames[pin] else {
            throw Issue("Нет геометрии кнопок виджетов и избранного")
        }
        let count = requests.count
        try await click(folder.midX, folder.midY, in: window)
        await waitForWindow { !window.isVisible }
        try check("Клик отправил в Finder только выбранную папку и скрыл окно",
                  folders == [target.resolvingSymlinksInPath()] && requests.count == count && !window.isVisible)
        try await show()
        try await click(month.midX, month.midY, in: window)
        try check("Сетка месяца открывает только Календарь", requests.count == count + 1 &&
                  requests.last == calendar.url && !window.isVisible)
        try await show()
        try await click(date.midX, date.midY, in: window)
        try check("Дата на часах открывает только Календарь", requests.count == count + 2 &&
                  requests.last == calendar.url && !window.isVisible)
        try await show()
        try await click(date.midX, date.midY - 32, in: window)
        try check("Цифры на часах по-прежнему открывают Часы", requests.count == count + 3 &&
                  requests.last == clock.url && !window.isVisible)
        try await show()
        try await click(pinFrame.midX, pinFrame.midY, in: window)
        try check("Один клик по закреплению открывает его один раз",
                  requests.count == count + 4 && requests.last == session.apps[pin]?.url &&
                  folders.count == 1 && !window.isVisible)
        try await show()
        try await checkCompactHome(session, window, page: page, calendar: calendar)
    }

    private static func checkCompactHome(_ session: Session, _ window: LauncherWindow,
                                         page: BoardPage, calendar: Installed) async throws {
        let count = requests.count
        let original = session.layout
        session.preferences.compactHeader = true
        session.preferences.desktop.rows = 3
        session.preferences.desktop.columns = 8
        session.toggleWidget(.clock)
        session.setCompactWidgets(true, on: page.id)
        await settle()
        let grid = session.grid
        guard let first = grid.first, let tile = window.pointer.frames[.center(first)],
              let date = compactDate, let link = compactCalendarLink, let add = addMenuFrame,
              let area = window.pointer.scrollAreas[page.id] else { throw Issue("Нет компактного ряда") }
        try check("На главной видны программы, дата, три папки и диск без прокрутки",
                  session.homePage?.widgets == [.week, .folders, .disks] && !area.canScrollDown &&
                  !area.canScrollUp && tile.minY < 185 && folderButtons.count == 3 &&
                  grid.allSatisfy { window.pointer.frames[.center($0)] != nil })
        try check("Месяц и запуск Календаря разделены", date.maxX <= link.minX && link.maxY < tile.minY)
        try snapshot(window, "CompactHome")
        try await click(date.midX, date.midY, in: window)
        await waitForWindow { monthPresented }
        try check("Дата раскрывает весь месяц без сдвига значков и открытия приложений",
                  monthPresented && window.isVisible && (calendarFrame?.height ?? 0) > 140 &&
                  window.pointer.frames[.center(first)] == tile && requests.count == count)
        session.resetViewport.send()
        await waitForWindow { !monthPresented && window.isKeyWindow }
        try check("При сбросе главной месяц закрывается и возвращается фокус", !monthPresented && window.isKeyWindow)
        let command = session.t(.addDivider)
        let menu = try await menuTitles(add.midX, add.midY, in: window, selecting: command)
        await waitForWindow { window.firstResponder is NSTextView && session.modal }
        try check("Из меню + открывается редактор разделителя с фокусом в названии",
                  menu.contains(command) && session.editing == .divider(group: Layout.home, row: 0) &&
                  window.firstResponder is NSTextView)
        try snapshot(window, "DividerEditor")
        session.draft = "Работа"
        session.submit()
        if session.dividerRows.count > 1 {
            session.editDivider(above: 1)
            session.draft = "Игры"
            session.submit()
        }
        await settle()
        guard let after = window.pointer.frames[.center(first)] else { throw Issue("Первая ячейка исчезла") }
        let gap = CGPoint(x: after.midX, y: after.minY - GridRows.caption / 2)
        try check("Текст не отнимает ячейку, по нему не срабатывает перетаскивание значка",
                  session.grid == grid && after.minY == tile.minY + GridRows.caption &&
                  !window.pointer.frames.values.contains { $0.contains(gap) } &&
                  window.pointer.scrollAreas[page.id]?.canScrollDown == false)
        try snapshot(window, "Dividers")
        try await click(gap.x, gap.y, in: window)
        try check("Щелчок по разделителю открывает его редактор и не запускает приложение",
                  session.draft == "Работа" && session.editing == .divider(group: Layout.home, row: 0) &&
                  requests.count == count && window.isVisible)
        session.removeDivider(0)
        if session.pageDividers[1] != nil { session.removeDivider(1) }
        await settle()
        try check("Удаление подписей полностью восстановило геометрию сетки", !session.modal &&
                  session.layout == original && window.pointer.frames[.center(first)] == tile)
        try await click(link.midX, link.midY, in: window)
        try check("Стрелка компактной даты открывает только Календарь",
                  requests.count == count + 1 && requests.last == calendar.url && !window.isVisible)
    }

    private static func checkFocusLoss(_ delegate: AppDelegate) async throws {
        let session = delegate.session!
        let window = delegate.window!
        let target = focusTarget
        func peer() -> NSRunningApplication? {
            NSRunningApplication.runningApplications(withBundleIdentifier: target.bundle)
                .first { $0.bundleURL?.path == target.url.path && !$0.isTerminated }
        }
        guard peer() == nil else { throw Issue("Тестовое приложение уже запущено") }
        defer { _ = peer()?.terminate() }
        session.query = target.name
        await settle()
        guard let frame = window.pointer.frames[.center(target.id)] else { throw Issue("Нет тестовой программы") }
        try await click(frame.midX, frame.midY, in: window)
        await waitForWindow { opened && peer()?.isActive == true }
        try check("Реальный запуск через Launch Services передаёт фокус и скрывает Apsio",
                  requests.last == target.url && opened && !window.isVisible && peer()?.isActive == true)
        guard let other = peer() else { throw Issue("Нет второго приложения") }
        func show() async throws {
            delegate.show()
            await waitForWindow { window.isKeyWindow && NSApp.isActive }
            try check("Apsio возвращается одним вызовом", window.isVisible && window.isKeyWindow && NSApp.isActive)
        }
        func switchAway() async throws {
            NSApp.yieldActivation(to: other)
            other.activate()
            await waitForWindow { !NSApp.isActive && other.isActive }
            await settle()
            try check("Фокус действительно перешёл тестовому приложению", !NSApp.isActive && other.isActive)
        }
        try await show()
        session.query = "Safari"
        try await switchAway()
        try check("Переключение без запуска скрывает сетку", !window.isVisible && requests.count == 2)
        try await show()
        session.toggleSettings()
        try await switchAway()
        try check("Настройки остаются открытыми", window.isVisible && session.showingSettings)
        try await show()
        session.toggleSettings()
        session.createFolder()
        session.draft = "Черновик"
        try await switchAway()
        try check("Редактор и черновик не теряются при смене фокуса",
                  window.isVisible && session.editing != nil && session.draft == "Черновик")
        try await show()
        session.cancel()
    }

    @MainActor private final class MenuWitness: NSObject {
        let menu: NSMenu
        var opened = 0, closed = 0, commands = 0
        var drawn = false
        var movedPointer = false
        var becameActive = false
        let start = NSEvent.mouseLocation

        init(_ menu: NSMenu) {
            self.menu = menu
            super.init()
            let nc = NotificationCenter.default
            nc.addObserver(self, selector: #selector(begin), name: NSMenu.didBeginTrackingNotification, object: menu)
            nc.addObserver(self, selector: #selector(end), name: NSMenu.didEndTrackingNotification, object: menu)
            nc.addObserver(self, selector: #selector(command), name: NSMenu.willSendActionNotification, object: menu)
        }

        @objc private func begin() {
            opened += 1
            movedPointer = NSEvent.mouseLocation != start
            // Cancel our menu from inside AppKit's tracking loop, without a click or Escape.
            let timer = Timer(timeInterval: 0.08, target: self, selector: #selector(cancel), userInfo: nil, repeats: false)
            RunLoop.main.add(timer, forMode: .eventTracking)
            RunLoop.main.add(timer, forMode: .default)
        }
        @objc private func cancel() {
            let frame = menu.accessibilityFrame()
            drawn = !frame.isEmpty && NSScreen.screens.contains { $0.frame.intersects(frame) } &&
                    frame.insetBy(dx: -36, dy: -36).contains(start)
            becameActive = NSApp.isActive
            movedPointer = movedPointer || NSEvent.mouseLocation != start
            menu.cancelTrackingWithoutAnimation()
        }
        @objc private func end() { closed += 1 }
        @objc private func command() { commands += 1 }
    }

    private static func checkStatusMenu(_ delegate: AppDelegate) async throws {
        let session = delegate.session!
        func click(_ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags = []) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0,
                               windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)
        }
        try check("Обычный клик переключает окно, правый и Ctrl-клик вызывают меню",
                  !StatusMenuBar.opensMenu(for: click(.leftMouseUp)) && !StatusMenuBar.opensMenu(for: nil) &&
                  StatusMenuBar.opensMenu(for: click(.rightMouseUp)) &&
                  StatusMenuBar.opensMenu(for: click(.leftMouseUp, .control)))
        guard let bar = NSApp.accessibilityExtrasMenuBar() as? StatusMenuBar,
              let extra = bar.accessibilityChildren()?.first as? NSAccessibilityElement else {
            throw Issue("Missing status menu")
        }
        let menu = bar.menu
        let rows = menu.items
        try check("Без значка и без окна доступно одно меню",
                  delegate.statusItem == nil && !delegate.window.isVisible && bar.accessibilityChildren()?.count == 1 &&
                  extra.accessibilityChildren()?.first as? NSMenu === menu && rows.count == 4 && rows[2].isSeparatorItem)
        for language in [Language.en, .de, .es, .ru] {
            session.preferences.language = language
            try check("Пункты меню обновились на месте (\(language.rawValue))",
                      zip(rows, menu.items).allSatisfy { $0 === $1 } &&
                      rows.map(\.title) == [session.t(.showLauncher), session.t(.settingsMenu), "", session.t(.quit)])
        }
        try check("Команды адресованы Apsio и имеют исходные сочетания",
                  rows[0].target === delegate && rows[1].target === delegate && rows[3].target === NSApp &&
                  rows.map(\.keyEquivalent) == ["", ",", "", "q"])
        // Avoid popping up the test menu during an active click or drag.
        var still = 0, previous = NSEvent.mouseLocation
        for _ in 0..<50 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            let point = NSEvent.mouseLocation
            still = point == previous && NSEvent.pressedMouseButtons == 0 ? still + 1 : 0
            previous = point
            if still == 7 { break }
        }
        guard !NSApp.isActive, still == 7 else { throw Issue("Pointer busy, skipped popup") }
        let witness = MenuWitness(menu)
        print("Status menu ready")
        fflush(stdout)
        if arguments.contains("--self-check") {
            try check("Действие показа меню доступно", extra.accessibilityPerformShowMenu())
        }
        for _ in 0..<120 where witness.closed == 0 { try? await Task.sleep(nanoseconds: 50_000_000) }
        try check("Родное меню начало и завершило отслеживание", witness.opened == 1 && witness.closed == 1)
        try check("Родное меню видно у неподвижного указателя",
                  witness.drawn && !witness.movedPointer && NSEvent.mouseLocation == witness.start)
        try check("Пункты не выбраны, окно и значок не появились",
                  witness.commands == 0 && !delegate.window.isVisible && !NSApp.isActive && !witness.becameActive &&
                  delegate.statusItem == nil && requests.isEmpty)
        try check("После закрытия осталось то же меню", extra.accessibilityChildren()?.first as? NSMenu === menu)
    }

    private static func checkSearchKeys(_ window: LauncherWindow) async throws {
        let session = window.session!
        try check("Фоновый запуск не открывает сетку", !window.isVisible && !window.isKeyWindow)
        // Exercise the real field editor without taking focus from the user's app.
        NSApp.setActivationPolicy(.prohibited)
        window.ignoresMouseEvents = true
        window.alphaValue = 0
        window.orderBack(nil)
        await settle()
        session.preferences.motion.speed = .off
        let fixtures = (0..<(session.pageSize + 2)).map { i in
            Installed(url: store.directory.appendingPathComponent("Cafe \(i).app"),
                      bundle: "local.tests.cafe.\(i)", name: "Cafe \(i)")
        }
        session.load(fixtures)
        func press(_ code: Int, _ text: String, _ flags: NSEvent.ModifierFlags = [], repeatKey: Bool = false) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                        context: nil, characters: text, charactersIgnoringModifiers: text,
                                        isARepeat: repeatKey, keyCode: UInt16(code))!
            window.sendEvent(event)
        }
        func right(_ repeated: Bool = false) {
            press(kVK_RightArrow, "\u{f703}", [.function, .numericPad], repeatKey: repeated)
        }
        func left() { press(kVK_LeftArrow, "\u{f702}", [.function, .numericPad]) }
        func editor() async throws -> NSTextView {
            await waitForWindow { window.firstResponder is NSTextView }
            guard let field = window.firstResponder as? NSTextView else { throw Issue("Нет поля поиска") }
            return field
        }
        func clickSearch() async throws {
            await settle()
            let frame = window.pointer.searchFrame
            guard !frame.isEmpty, let view = window.contentView else { throw Issue("Нет границ поиска") }
            let point = CGPoint(x: frame.midX, y: view.bounds.height - frame.midY)
            func mouse(_ type: NSEvent.EventType) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                   timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                   context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            }
            // The field editor tracks until mouse-up. Queue it only in this test process.
            NSApp.postEvent(mouse(.leftMouseUp), atStart: true)
            window.sendEvent(mouse(.leftMouseDown))
            await settle()
        }

        press(kVK_ANSI_C, "c")
        let field = try await editor()
        try check("Первый символ не выделен при автоматическом фокусе",
                  field.selectedRange() == NSRange(location: 1, length: 0) && session.query == "c")
        let initial = session.items
        guard initial.count > 1 else { throw Issue("Нет результатов для проверки поиска") }
        right()
        try check("Одна → сразу выбирает второй результат", session.selection == initial[1])
        press(kVK_ANSI_A, "a")
        let hits = session.items
        guard hits.count > session.pageSize else { throw Issue("Не хватает результатов для второй страницы") }
        try check("Продолжение ввода сужает запрос и выбирает первое совпадение",
                  session.query == "ca" && session.selection == hits[0])
        left()
        try check("← на первом результате редактирует запрос", field.selectedRange().location == 1)
        right()
        try check("→ внутри текста перемещает только курсор",
                  field.selectedRange().location == 2 && session.selection == hits[0])
        press(kVK_LeftArrow, "\u{f702}", .shift)
        try check("⇧← выделяет букву", field.selectedRange() == NSRange(location: 1, length: 1))
        right()
        try check("→ снимает выделение без перехода к значку",
                  field.selectedRange() == NSRange(location: 2, length: 0) && session.selection == hits[0])
        field.selectAll(nil)
        right()
        try check("Ручное выделение всего запроса остаётся у текстового редактора",
                  field.selectedRange() == NSRange(location: 2, length: 0) && session.selection == hits[0])
        field.setMarkedText("ca", selectedRange: NSRange(location: 2, length: 0),
                            replacementRange: NSRange(location: 0, length: 2))
        try check("Поле готово к подтверждению текста методом ввода", field.hasMarkedText())
        right()
        try check("→ не меняет результат при незавершённом вводе", session.selection == hits[0])
        field.unmarkText()
        field.setSelectedRange(NSRange(location: 2, length: 0))
        right()
        right(true)
        try check("Удержание → двигает выделение без потери фокуса",
                  session.selection == hits[2] && window.firstResponder === field)
        left()
        try check("← возвращает предыдущий результат", session.selection == hits[1])
        press(kVK_DownArrow, "\u{f701}")
        right()
        try check("Горизонтальный выбор работает и после ↓", session.selection == hits[session.columns + 2])
        press(kVK_LeftArrow, "\u{f702}", .option)
        try check("⌥← перемещает курсор по словам без перестановки значков",
                  field.selectedRange().location == 0 && session.selection == hits[session.columns + 2])
        press(kVK_RightArrow, "\u{f703}", .option)
        try check("⌥→ возвращает курсор в конец слова", field.selectedRange().location == 2)
        try await clickSearch()
        left()
        try check("После клика ← редактирует текст даже на другом результате",
                  field.selectedRange().location == 1 && session.selection == hits[session.columns + 2])
        right()
        right(true)
        try check("После клика → останавливается в конце строки",
                  field.selectedRange().location == 2 && session.selection == hits[session.columns + 2])
        press(kVK_ANSI_F, "f")
        right()
        try check("Допечатка сохраняет режим редактирования после клика",
                  session.query == "caf" && session.selection == hits[0])
        left()
        press(kVK_DownArrow, "\u{f701}")
        right()
        try check("↓ возвращает управление результатам из середины строки",
                  session.selection == hits[session.columns + 1] && session.query == "caf")
        press(kVK_Delete, "\u{7f}")
        press(kVK_ANSI_Z, "z")
        right()
        try check("Пустая выдача не перемещает курсор и не запускает приложения",
                  session.query == "caz" && session.selection == nil && requests.isEmpty)
        press(kVK_Delete, "\u{7f}")
        right()
        press(kVK_Return, "\r", .command)
        try check("⌘Return находит выбранный значок без запуска",
                  session.query.isEmpty && session.selection == hits[1] && requests.isEmpty)

        session.go(Layout.home)
        session.preferences.compactHeader = true
        window.makeFirstResponder(nil)
        await settle()
        try await clickSearch()
        _ = try await editor()
        right()
        try check("Клик в пустой поиск не даёт стрелкам уйти в сетку", session.selection == nil)
        press(kVK_ANSI_C, "c")
        press(kVK_ANSI_A, "a")
        right()
        try check("Клик до ввода в компактной шапке оставляет → в тексте",
                  session.query == "ca" && session.selection == hits[0])
        press(kVK_Escape, "\u{1b}")
        await settle()
        try check("Esc сразу убирает текст и фокус из поля", session.query.isEmpty && !(window.firstResponder is NSTextView))
        press(kVK_ANSI_C, "c")
        right()
        try check("Esc завершает редактирование мышью", session.query == "c" && session.selection == initial[1])
        press(kVK_Escape, "\u{1b}")
        window.makeFirstResponder(nil)
        await settle()
        press(kVK_ANSI_C, "c")
        press(kVK_ANSI_A, "a")
        right()
        let compact = try await editor()
        try check("В компактной шапке быстрый ввод и → до появления курсора не теряются",
                  session.query == "ca" && session.selection == hits[1] &&
                  compact.selectedRange() == NSRange(location: 2, length: 0))
        for _ in 1..<session.pageSize { right(true) }
        try check("Стрелки переходят на следующую страницу", session.page == 1 && session.selection == hits[session.pageSize])
        left()
        let target = session.apps[hits[session.pageSize - 1]]?.url
        press(kVK_Return, "\r")
        try check("Return запускает только выбранное приложение", target.map { requests == [$0] } == true)

        var tea = Installed(url: store.directory.appendingPathComponent("MattCha.app"),
                            bundle: "local.tests.tea", name: "MattCha")
        var chat = Installed(url: store.directory.appendingPathComponent("Mattermost.app"),
                             bundle: "local.tests.chat", name: "Mattermost")
        tea.useCount = 3
        chat.useCount = 42
        session.load([tea, chat])
        window.makeFirstResponder(nil)
        window.orderBack(nil)
        await settle()
        press(kVK_ANSI_M, "m")
        press(kVK_ANSI_A, "a")
        press(kVK_ANSI_T, "t")
        _ = try await editor()
        try check("Быстрый ввод mat выбирает более частое приложение",
                  session.query == "mat" && session.grid == [chat.id, tea.id] && session.selection == chat.id)
        press(kVK_Return, "\r")
        try check("Return после mat отправляет ровно один запрос Mattermost",
                  requests.count == 2 && requests.last == chat.url)
    }

    private static func checkFeatures(_ delegate: AppDelegate, key: (Int, String, Bool) -> Void) async throws {
        let session = delegate.session!
        let window = delegate.window!
        guard let safari = catalog.first(where: { $0.englishName == "Safari" }),
              let notes = catalog.first(where: { $0.englishName == "Notes" }) else { throw Issue("Missing fixture") }
        let grid = session.grid
        session.preferences.motion.speed = .off
        session.preferences.desktop.accent = .lime
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        await waitForWindow { window.isKeyWindow }
        key(kVK_ANSI_F, "f", true)
        await waitForWindow { window.firstResponder is NSTextView }
        for (code, letter) in zip([kVK_ANSI_S, kVK_ANSI_A, kVK_ANSI_F], "ыфа") {
            key(code, String(letter), false)
        }
        await settle()
        try snapshot(window, "FeatureSearch")
        try check("Набор ыфа оставляет введённый текст и выбирает Safari",
                  session.query == "ыфа" && session.selection == safari.id &&
                  session.keyboardMatch(for: session.selection)?.text == "saf")
        try check("Набор запроса ничего не запускает", requests.isEmpty)
        session.query = ""
        session.preferences.compactHeader = true
        session.query = "pfv"
        await settle()
        try snapshot(window, "FeatureCompact")
        try check("Обратная раскладка в компактном режиме",
                  session.selection == notes.id && session.keyboardMatch(for: notes.id)?.text == "зам")
        key(kVK_Return, "\r", true)
        await settle()
        try check("⌘Return переходит к значку без запуска и сброса порядка",
                  !session.searching && session.selection == notes.id && requests.isEmpty && session.grid == grid)

        let hide = session.hide
        session.hide = {}
        session.preferences.showBoards = true
        session.go(Layout.home)
        session.editBoard(.group)
        session.boardDraft?.name = "Тест"
        session.saveBoardEditor()
        session.addHomeShortcut(safari)
        session.clearSelection()
        await settle()
        try snapshot(window, "FeatureWelcome")
        guard let group = session.homePage?.groups.first?.id,
              let initialY = window.pointer.frames[.homeGroup(group)]?.minY,
              let add = pinFrame, let left = quickBars[.favorites], let right = quickBars[.recents]
        else { throw Issue("Нет общей панели на Главной") }
        try check("Пустая история отделена от четырёх подсказок, слева можно закрепить приложение",
                  session.favoriteIDs.isEmpty && session.lastOpenedIDs.isEmpty && session.starterIDs.count == 4 &&
                  session.starterIDs.first == safari.id &&
                  left.contains(add) && session.starterIDs.allSatisfy { right.contains(quickButtons[$0] ?? .zero) })
        try await click(add.midX, add.midY, in: window)
        await waitForWindow { window.firstResponder is NSTextView }
        for (code, letter) in zip([kVK_ANSI_S, kVK_ANSI_A, kVK_ANSI_F], "ыфа") {
            key(code, String(letter), false)
        }
        await settle()
        try snapshot(window, "FeatureFavoritePicker")
        try check("Кнопка открывает поиск с фокусом в поле ввода",
                  session.boardDraft?.action == .favorite && session.boardDraft?.name == "ыфа" && session.query.isEmpty)
        key(kVK_Return, "\r", false)
        await settle()
        try check("Return закрепляет Safari без запуска и убирает дубликат из подсказок",
                  session.boardDraft == nil && session.favoriteIDs == [safari.id] && requests.isEmpty &&
                  !session.starterIDs.contains(safari.id) && session.starterIDs.count == 4 && session.lastOpenedIDs.isEmpty)
        guard let plus = pinFrame else { throw Issue("Нет кнопки добавления в избранное") }
        try await click(plus.midX, plus.midY, in: window)
        await waitForWindow { window.firstResponder is NSTextView }
        try check("Уже закреплённые приложения исключены из поиска",
                  session.boardDraft?.action == .favorite && !session.boardApps(matching: "Safari").contains { $0.id == safari.id })
        key(kVK_Escape, "", false)
        await settle()
        try check("Esc оставляет избранное без изменений", session.boardDraft == nil && session.favoriteIDs == [safari.id])
        session.history(redo: false)
        await settle()
        guard let suggestion = quickButtons[notes.id], session.starterIDs.contains(notes.id) else {
            throw Issue("Нет подсказки для Заметок")
        }
        try await click(suggestion.midX, suggestion.midY, in: window)
        await settle()
        try snapshot(window, "FeatureSingle")
        guard let single = quickBars[.recents], let icon = quickButtons[notes.id],
              let populatedY = window.pointer.frames[.homeGroup(group)]?.minY else { throw Issue("Нет недавнего значка") }
        try check("Успешный запуск заменяет подсказку слева от остальных без скачка сетки",
                  single == right && single.contains(icon) && populatedY == initialY && session.favoriteIDs.isEmpty &&
                  requests == [notes.url] && session.lastOpenedIDs == [notes.id] && session.starterIDs.count == 3 &&
                  session.starterIDs.allSatisfy { (quickButtons[$0]?.minX ?? 0) > icon.maxX })
        let mixed = session.starterIDs
        for language in [Language.en, .de, .es] {
            session.preferences.language = language
            session.preferences.theme = .light
            await settle()
            try check("Смешанный ряд и выбор приложений сохраняются — \(language.rawValue)",
                      session.starterIDs == mixed && session.lastOpenedIDs == [notes.id] &&
                      mixed.allSatisfy { right.contains(quickButtons[$0] ?? .zero) } && left.contains(pinFrame ?? .zero))
            if language == .en { try snapshot(window, "FeatureSingleLight") }
        }
        session.preferences.language = .ru
        session.preferences.theme = .dark
        session.preferences.showRecents = false
        await settle()
        try snapshot(window, "FeatureEmpty")
        try check("При отключении без избранного ряд полностью исчезает",
                  quickBars.isEmpty && pinFrame == nil && session.starterIDs.isEmpty &&
                  left.height == 42 && right.height == left.height &&
                  populatedY - (window.pointer.frames[.homeGroup(group)]?.minY ?? populatedY) == left.height)
        session.preferences.showRecents = true
        session.history(redo: false)
        session.history(redo: false)
        session.preferences.showBoards = false
        session.preferences.compactHeader = false
        try check("После проверки группы восстановлена исходная сетка", !session.hasHomeContent && session.grid == grid)
        for name in ["Calendar", "Mail", "Music", "Photos", "Maps", "Notes"] {
            guard let app = catalog.first(where: { $0.englishName == name }) else { throw Issue(name) }
            if name == "Calendar" || name == "Mail" { session.pin(app.id) }
            session.activate(app.id)
        }
        await settle()
        try check("Четыре недавних и два избранных без пересечений",
                  session.lastOpenedIDs.first == notes.id && session.lastOpenedIDs.count == 4 &&
                  session.favoriteIDs.count == 2 && Set(session.lastOpenedIDs).isDisjoint(with: session.favoriteIDs))
        try snapshot(window, "FeatureRecents")
        let second = session.lastOpenedIDs[1]
        guard let pins = quickBars[.favorites], let latest = quickBars[.recents],
              let recentFrame = quickButtons[second] else { throw Issue("Нет кнопок быстрого запуска") }
        try check("Две половины с разделителем на всю ширину, история заменила все подсказки",
                  latest.minX - pins.maxX == 1 && pins.minX == 32 && latest.maxX == window.frame.width - 32 &&
                  abs(pins.width - latest.width) <= 1 && session.starterIDs.isEmpty &&
                  session.lastOpenedIDs.allSatisfy { latest.contains(quickButtons[$0] ?? .zero) })
        try await click(recentFrame.midX, recentFrame.midY, in: window)
        try check("Нажатие на недавнее открывает выбранное приложение и передвигает его в начало",
                  requests.count == 8 && requests.last == session.apps[second]?.url &&
                  session.lastOpenedIDs.first == second && session.grid == grid)
        let favorites = session.favoriteIDs
        let recent = session.lastOpenedIDs
        for id in favorites { session.pin(id) }
        await settle()
        try snapshot(window, "FeatureRecentsOnly")
        try check("После снятия всех звёздок остаётся кнопка добавления и недавние не двигаются",
                  session.lastOpenedIDs == recent && session.favoriteIDs.isEmpty && pinFrame != nil &&
                  quickBars[.favorites] == pins && quickBars[.recents] == latest)
        for id in favorites { session.pin(id) }
        session.toggleWidget(.disks)
        await settle()
        try snapshot(window, "FeatureDisk")
        try await click(612, 220, in: window)
        try check("Карточка открывает в Finder только выбранный тестовый том",
                  revealedDisks.map(\.path) == ["/Volumes/Studio SSD"] && requests.count == 8)
        if !window.isKeyWindow {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            await waitForWindow { window.isKeyWindow }
        }
        let menu = try await menuTitles(96, 222, in: window, selecting: "Macintosh HD")
        try check("Меню виджета выбирает том", menu.contains("Studio SSD") && session.homePage?.preferredDisk == "startup")
        try await click(612, 220, in: window)
        try check("После переключения открыт корень системного диска",
                  revealedDisks.count == 2 && revealedDisks.last?.path == "/")
        let home = session.homePage!.id
        session.chooseDisk("external", on: home)
        await settle()
        func button(_ view: NSView, title: String) -> NSButton? {
            if let b = view as? NSButton, b.title == title { return b }
            for child in view.subviews { if let b = button(child, title: title) { return b } }
            return nil
        }
        for action in [Phrase.cancel, .diskEject] {
            try await click(286, 222, in: window)
            await waitForWindow { window.attachedSheet != nil }
            guard let sheet = window.attachedSheet, let view = sheet.contentView,
                  let choice = button(view, title: session.t(action)) else {
                if let sheet = window.attachedSheet { try snapshot(sheet, "FeatureConfirm") }
                throw Issue("Кнопка подтверждения \(session.t(action)) недоступна")
            }
            try check("До подтверждения тестовый том подключён", sampleDisks.withLock { $0.count == 2 })
            choice.performClick(nil)
            await waitForWindow { window.attachedSheet == nil }
            await settle()
            if action == .cancel {
                try check("Отмена сохраняет том", sampleDisks.withLock { $0.count == 2 })
            } else {
                try check("Подтверждение извлекает только тестовый внешний том", sampleDisks.withLock { $0.map(\.id) == ["startup"] })
            }
        }
        try snapshot(window, "FeatureOffline")
        session.chooseDisk("startup", on: home)
        for widget in [BoardWidget.clock, .week, .note] { session.toggleWidget(widget) }
        session.nudgeBoard(-1, widget: .note)
        session.editBoard(.note)
        session.boardDraft?.name = "Выбрать обложку альбома"
        session.saveBoardEditor()
        await settle()
        try snapshot(window, "FeatureRow")
        let previous = session.homePage
        session.preferences.language = .de
        session.preferences.theme = .light
        await settle()
        try snapshot(window, "FeatureRowLight")
        try check("Тема и язык сохраняют выбор диска и сетку", session.homePage == previous && session.grid == grid)
        session.preferences.theme = .dark
        session.preferences.language = .ru
        session.preferences.showBoards = true
        session.toggleWidget(.disks)
        await settle()
        try snapshot(window, "FeatureBoard")
        try check("Виджет на отдельной доске", session.onBoard && session.currentBoard?.widgets.last == .disks)
        session.preferences.showBoards = false
        session.pane = .gridOptions
        session.toggleSettings()
        await settle()
        try snapshot(window, "FeatureSettings")
        try await click(663, 335, in: window)
        try check("Переключатель убирает недавние и сохраняется",
                  !session.preferences.showRecents && !Preferences(from: defaults).showRecents && session.lastOpenedIDs.isEmpty)
        session.toggleSettings()
        await settle()
        try snapshot(window, "FeatureNoRecents")
        try check("Избранное, виджеты и сетка остались", session.favoriteIDs.count == 2 &&
                  session.homePage == previous && session.grid == grid)
        try check("После отключения «Недавних» порядок избранного сохранён", session.favoriteIDs == favorites)
        try check("Отдельное избранное не растягивается", quickBars[.recents] == nil &&
                  (quickBars[.favorites]?.width ?? .infinity) < pins.width && pinFrame != nil)
        session.hide = hide
        session.preferences.showRecents = true
        let more = catalog.map(\.id).filter { !favorites.contains($0) && !recent.contains($0) }.prefix(16)
        for id in more.prefix(4) { session.pin(id) }
        await settle()
        try check("Шесть избранных и кнопка добавления помещаются до разделителя",
                  session.favoriteIDs.count == 6 && pins.contains(pinFrame ?? .zero) &&
                  session.favoriteIDs.allSatisfy { pins.contains(quickButtons[$0] ?? .zero) })
        for id in more.dropFirst(4) { session.pin(id) }
        await settle()
        try snapshot(window, "FeatureManyPins")
        try check("При переполнении избранного все недавние помещаются в окне",
                  session.favoriteIDs.count == 18 && quickBars[.favorites] != nil &&
                  (quickBars[.recents]?.maxX ?? .infinity) <= window.frame.width - 32)
        for id in more { session.pin(id) }
        session.query = "ыфа"
        await settle()
        key(kVK_Return, "\r", false)
        await settle()
        try check("Return открывает только Safari и скрывает окно",
                  requests.count == 9 && requests.last == safari.url && session.lastOpenedIDs.first == safari.id && !window.isVisible)
    }

    private static func checkUpdates(_ delegate: AppDelegate) async throws {
        let session = delegate.session!, window = delegate.window!, updates = delegate.updates
        let original = session.grid
        session.preferences.motion.speed = .off
        session.preferences.desktop.accent = .lime
        session.preferences.theme = .dark
        session.preferences.compactHeader = true
        session.preferences.automaticUpdateChecks = true
        await settle()
        try check("Проверка оставляет сетку открытой до нажатия на шестерёнку",
                  !session.modal && updates.unread && session.grid == original && updates.notes?.complete == true)
        try await click(832, 35, in: window)
        try check("Шестерёнка с точкой открывает сразу нужный выпуск",
                  session.showingSettings && session.pane == .updates && !updates.unread &&
                  updates.available?.version == buildVersion)
        var summaries = Set<[String]>()
        for (language, theme) in [(Language.ru, Appearance.dark), (.en, .light), (.de, .dark), (.es, .light)] {
            session.preferences.language = language
            session.preferences.theme = theme
            await settle()
            let items = updates.highlights(in: session.strings.language.rawValue)
            try check("Карточка \(language.rawValue) меняет язык без новых запросов",
                      (1...3).contains(items.count) && items == updates.notes?.highlights[language.rawValue] &&
                      summaries.insert(items).inserted &&
                      releaseChecks == 1 && summaryChecks == 1 && !updates.unread)
            try snapshot(window, "ReleaseCard-" + language.rawValue)
        }
        session.preferences.language = .ru
        session.preferences.theme = .dark
        fixtureVersion = "99.0.1"
        updates.checkNow()
        await settle()
        try check("Выпуск без перевода не показывает устаревшие пункты",
                  updates.notes == nil && updates.available?.version == fixtureVersion && !updates.unread &&
                  updates.status == .available && summaryChecks == 2 && session.grid == original && requests.isEmpty)
        try snapshot(window, "ReleaseCard-unavailable")
        session.pane = .general
        session.toggleSettings()
        await settle()
        try await click(832, 35, in: window)
        try check("После прочтения шестерёнка сохраняет выбранную вкладку",
                  session.showingSettings && session.pane == .general && session.grid == original)
    }

    private static func checkTrackpad(_ app: AppDelegate, escape: () -> Void) async throws {
        let session = app.session!, window = app.window!, reader = app.trackpad
        let pinch: [UInt8] = [100, 91, 83, 72, 66, 52]
        let spread = Array(pinch.reversed()) + [UInt8(0)]
        let original = session.grid
        try check("Жесты по умолчанию выключены", !session.preferences.trackpadEnabled &&
                  !session.preferences.spreadToHide && reader.childPID == nil && session.trackpadStatus == .off)
        try check("Символ жеста доступен", NSImage(systemSymbolName: "hand.pinch", accessibilityDescription: nil) != nil)
        session.preferences.desktop.accent = .lime
        session.preferences.motion.speed = .off
        try await click(832, 35, in: window)
        try check("Строка жестов доступна в основных настройках", session.pane == .general && !padRow.isEmpty)
        try snapshot(window, "TrackpadGeneral")
        try await click(padRow.midX, padRow.midY, in: window)
        try check("Открывается отдельная панель", session.pane == .trackpad && !padSwitch.isEmpty)
        try check("До согласия системный жест не меняется", session.appsGestureStatus == .automatic &&
                  defaults.object(forKey: AppsGesture.key) == nil && appsGestureChanges == 0)
        try snapshot(window, "TrackpadOff")
        try await click(padSwitch.midX, padSwitch.midY, in: window)
        await waitForWindow { session.trackpadStatus == .ready }
        try check("Переключатель запускает тестовый модуль и сохраняет настройку",
                  Preferences(from: defaults).trackpadEnabled && session.trackpadStatus == .ready && reader.childPID != nil)
        try check("После подключения временно отключены только Приложения",
                  session.appsGestureStatus == .reserved && appsGestureChanges == 1 &&
                  defaults.object(forKey: AppsGesture.key) as? Bool == false)
        let first = reader.childPID
        try snapshot(window, "TrackpadReady")
        try reader.simulate(pinch + [0])
        await waitForWindow { session.trackpadFeedback == .pinchDetected }
        try check("Проверка сведения оставляет панель открытой", session.trackpadFeedback == .pinchDetected &&
                  window.isVisible && session.showingSettings)
        try snapshot(window, "TrackpadDetected")
        try await click(padMode.maxX - 60, padMode.midY, in: window)
        try check("Режим разведения сохраняется", Preferences(from: defaults).spreadToHide)
        try reader.simulate(spread)
        await waitForWindow { session.trackpadFeedback == .spreadDetected }
        try check("Панель показывает разведение", session.trackpadFeedback == .spreadDetected && window.isVisible)
        for (language, theme) in [(Language.ru, Appearance.dark), (.en, .light), (.de, .dark), (.es, .light)] {
            session.preferences.language = language
            session.preferences.theme = theme
            await settle()
            try snapshot(window, "Trackpad-" + language.rawValue)
            try check("Смена языка и темы не перезапускает модуль " + language.rawValue,
                      reader.childPID == first && session.grid == original && session.preferences.spreadToHide)
        }
        session.preferences.language = .ru
        session.preferences.theme = .dark
        escape()
        try check("Esc возвращает в Основные", session.showingSettings && session.pane == .general)
        escape()
        await settle()
        try reader.simulate(pinch + [0])
        await settle()
        try check("В режиме разведения сведение не закрывает окно", window.isVisible && window.isKeyWindow)
        try reader.simulate(spread)
        await waitForWindow { !window.isVisible }
        try check("Разведение скрывает активное окно", !window.isVisible)
        try reader.simulate(spread + [100, 89, 84, 0])
        await settle()
        try check("Разведение в фоне и короткое движение не открывают окно", !window.isVisible)
        try reader.simulate(pinch + [0])
        await waitForWindow { window.isKeyWindow && NSApp.isActive }
        try check("Сведение возвращает одно рабочее окно", window.isKeyWindow && window.isVisible &&
                  window.contentView?.layer?.animation(forKey: "Apsio.appearance") == nil)
        session.preferences.spreadToHide = false
        try reader.simulate(spread)
        await settle()
        try check("По умолчанию разведение не задействовано", window.isVisible && window.isKeyWindow)
        try reader.simulate(pinch + Array(pinch.reversed()) + pinch)
        await waitForWindow { !window.isVisible }
        await settle()
        try check("До отрыва пальцев нет повторного переключения", !window.isVisible)
        session.preferences.motion.speed = .smooth
        try reader.simulate([0] + pinch + [0])
        await waitForWindow { window.isKeyWindow && NSApp.isActive }
        try check("Отрыв пальцев разрешает новый вызов", window.isKeyWindow && window.isVisible)
        await waitForWindow { window.contentView?.layer?.animation(forKey: "Apsio.appearance") == nil }
        try check("Анимация не оставляет искажения или полупрозрачную сетку",
                  window.contentView?.layer?.animation(forKey: "Apsio.appearance") == nil && window.alphaValue == 1)
        session.createFolder()
        session.draft = "Черновик"
        try reader.simulate(pinch + [0])
        await settle()
        try check("Жест не прерывает редактор", window.isVisible && session.editing != nil && session.draft == "Черновик")
        session.cancel()
        session.toggleSettings()
        session.pane = .trackpad
        try reader.simulate([254])
        await waitForWindow { session.trackpadStatus == .noTrackpad }
        await settle()
        try snapshot(window, "TrackpadMissing")
        try check("Нет устройства, доступна повторная попытка", session.trackpadStatus == .noTrackpad && reader.childPID == nil)
        try check("Потеря устройства возвращает системный жест",
                  defaults.object(forKey: AppsGesture.key) == nil && appsGestureChanges == 2)
        session.retryTrackpad()
        await waitForWindow { session.trackpadStatus == .ready }
        try check("Повторное подключение", reader.childPID != nil && reader.childPID != first)
        try reader.simulate([255])
        await waitForWindow { session.trackpadStatus == .unavailable }
        try check("Сбой модуля не закрывает Apsio", session.trackpadStatus == .unavailable && window.isVisible)
        try check("После отказа модуля системное действие снова доступно",
                  defaults.object(forKey: AppsGesture.key) == nil && appsGestureChanges == 4)
        session.retryTrackpad()
        await waitForWindow { session.trackpadStatus == .ready }
        await settle()
        try await click(padSwitch.midX, padSwitch.midY, in: window)
        try check("Отключение завершает чтение", reader.childPID == nil && session.trackpadStatus == .off &&
                  !Preferences(from: defaults).trackpadEnabled)
        try check("Выключение через панель вернуло исходное состояние",
                  defaults.object(forKey: AppsGesture.key) == nil && appsGestureChanges == 6)
        session.preferences.trackpadEnabled = true
        await waitForWindow { session.trackpadStatus == .ready }
        defaults.set(true, forKey: AppsGesture.key)
        defaults.synchronize()
        session.checkAppsGesture()
        try check("Ручное изменение получает приоритет", session.appsGestureStatus == .override)
        await settle()
        try snapshot(window, "TrackpadManual")
        session.preferences.trackpadEnabled = false
        try check("Выбор в macOS сохранён при выключении",
                  defaults.bool(forKey: AppsGesture.key) && appsGestureChanges == 7)
        defaults.set(false, forKey: AppsGesture.key)
        defaults.synchronize()
        session.preferences.trackpadEnabled = true
        await waitForWindow { session.trackpadStatus == .ready }
        try check("Выключенный заранее жест остался нетронутым",
                  session.appsGestureStatus == .alreadyOff && appsGestureChanges == 7)
        await settle()
        try snapshot(window, "TrackpadAlreadyOff")
        session.resetPreferences()
        try check("Сброс отключает жесты и сохраняет сетку", !session.preferences.trackpadEnabled &&
                  reader.childPID == nil && session.grid == original && requests.isEmpty &&
                  defaults.object(forKey: AppsGesture.key) as? Bool == false && appsGestureChanges == 7)
        defaults.set(true, forKey: AppsGesture.key)
        defaults.synchronize()
        session.preferences.trackpadEnabled = true
        await waitForWindow { session.trackpadStatus == .ready }
        reader.setEnabled(false)
        try check("Остановка при выходе возвращает Приложения, сохраняя настройку Apsio",
                  defaults.bool(forKey: AppsGesture.key) && Preferences(from: defaults).trackpadEnabled &&
                  !appsGesture.pendingRestore && appsGestureChanges == 9)
    }

    static func run(_ delegate: AppDelegate) async {
        if arguments.contains("--manual-settings") { return }
        let session = delegate.session!
        let window = delegate.window!
        func key(_ code: Int, _ char: String, command: Bool = false, auto: Bool = false) {
            let input = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command ? [.command] : [],
                                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                         context: nil, characters: char, charactersIgnoringModifiers: char,
                                         isARepeat: auto, keyCode: UInt16(code))!
            if command {
                NSApp.sendEvent(input)
            } else {
                window.sendEvent(input)
            }
        }
        func drag(_ from: String, _ destination: Destination, fraction: CGFloat = 0.5) throws {
            guard let start = window.pointer.frames[.center(from)], let end = window.pointer.frames[destination] else {
                throw Issue("Координаты значка не найдены")
            }
            func send(_ type: NSEvent.EventType, _ location: CGPoint) {
                let point = CGPoint(x: location.x, y: window.contentView!.bounds.height - location.y)
                let input = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                               timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil,
                                               eventNumber: 1, clickCount: 1, pressure: 1)!
                window.sendEvent(input)
            }
            let target = CGPoint(x: end.minX + fraction * end.width, y: end.midY)
            send(.leftMouseDown, CGPoint(x: start.midX, y: start.midY))
            send(.leftMouseDragged, target)
            send(.leftMouseUp, target)
        }
        var status: Int32 = 0
        do {
            await settle()
            if arguments.contains("--workspace-window") {
                try await checkWorkspace(delegate, window: window)
                try FileManager.default.removeItem(at: store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Workspace window OK")
                exit(0)
            }
            if arguments.contains("--view-window") {
                try await checkWindowModes(window)
                try FileManager.default.removeItem(at: store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Window modes OK")
                exit(0)
            }
            if arguments.contains("--page-motion-window") {
                try await checkPageMotion(window) { key(kVK_PageDown, "\u{f72d}") }
                try FileManager.default.removeItem(at: store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Page motion OK")
                exit(0)
            }
            if arguments.contains("--status-menu-window") {
                try await checkStatusMenu(delegate)
                try FileManager.default.removeItem(at: store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Status menu OK")
                exit(0)
            }
            if arguments.contains("--search-window") {
                try await checkSearchKeys(window)
                try FileManager.default.removeItem(at: store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Search window OK")
                exit(0)
            }
            if arguments.contains("--calendar-window") {
                try await checkCalendarWindow(delegate)
                try FileManager.default.removeItem(at: store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Calendar window OK")
                exit(0)
            }
            if arguments.contains("--favorites-window") {
                try await checkFavoriteDrops(delegate, escape: { key(kVK_Escape, "\u{1B}") })
                try FileManager.default.removeItem(at: store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Favorites window OK")
                exit(0)
            }
            if arguments.contains("--trackpad-window") {
                try await checkTrackpad(delegate, escape: { key(kVK_Escape, "\u{1B}") })
                try FileManager.default.removeItem(at: store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Trackpad window OK")
                exit(0)
            }
            if arguments.contains("--updates-window") {
                try await checkUpdates(delegate)
                try FileManager.default.removeItem(at: store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Updates window OK")
                exit(0)
            }
            if arguments.contains("--features-window") {
                try await checkFeatures(delegate, key: { key($0, $1, command: $2) })
                try FileManager.default.removeItem(at: store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Features window OK")
                exit(0)
            }
            if arguments.contains("--editor-focus") {
                try await checkEditorFocus(delegate, key: { key($0, $1, command: $2) })
                try FileManager.default.removeItem(at: store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Focus OK")
                exit(0)
            }
            if arguments.contains("--home-window") {
                try await checkHome(delegate, key: { key($0, $1, command: $2) }, drag: drag)
                try FileManager.default.removeItem(at: store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Home OK")
                exit(0)
            }
            if arguments.contains("--reopen-check") {
                try await checkReopen(delegate)
                key(kVK_ANSI_S, "s")
                try check("После серии вызовов первый символ попадает в поиск", session.query == "s")
                try await checkPendingLaunch(delegate)
                AppDates.flush()
                CatalogCache.flush()
                try FileManager.default.removeItem(at: store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Reopen OK")
                exit(0)
            }
            if arguments.contains("--board-window") {
                try await boardWindow(delegate, key: { key($0, $1, command: $2) })
                exit(0)
            }
            if arguments.contains("--folder-icons") {
                try await folderIcons(session, window)
                try FileManager.default.removeItem(at: store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Icons OK")
                exit(0)
            }
            if arguments.contains("--site-screens") {
                try await siteScreens(session, window)
                try FileManager.default.removeItem(at: store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Gallery OK")
                exit(0)
            }
            func id(_ name: String) throws -> String {
                guard let item = catalog.first(where: { $0.englishName == name }) else { throw Issue("Missing \(name)") }
                return item.id
            }
            let books = try id("Books"), clock = try id("Clock"), chess = try id("Chess")
            let meter = try id("Digital Color Meter"), graph = try id("Grapher"), capture = try id("Screenshot")
            let calc = try id("Calculator")
            let reference = store.directory.appendingPathComponent("reference.json")
            func menuHas(_ title: String) -> Bool {
                NSApp.mainMenu?.items.contains { item in
                    item.submenu?.items.contains { $0.title == title } == true
                } == true
            }
            try check("Окно Apsio с сеткой", window.isVisible && window.title == "Apsio" && session.grid.count == 32)
            if arguments.contains("--hidden-check") {
                let data = try Data(contentsOf: store.file)
                func launcherCount() -> Int { NSApp.windows.filter { $0 is LauncherWindow && $0.isVisible }.count }
                try check("Холодный старт без значков и без сочетания",
                          !delegate.hasMenuIcon && !session.shortcutEnabled && NSApp.activationPolicy() == .accessory &&
                          window.isVisible && launcherCount() == 1)
                try check("Тестовая замена при скрытых значках", dock.confirm(.replace) == .dockReplaced)
                let pins = defaults.array(forKey: "persistent-apps") as? [DockLauncher.Tile]
                let tile = pins?.first?["tile-data"] as? DockLauncher.Tile
                let link = tile?["file-data"] as? DockLauncher.Tile
                let target = URL(string: link?["_CFURLString"] as? String ?? "")
                try check("Закреплённая ссылка ведёт в ту же тестовую сборку", target?.path == Bundle.main.bundleURL.path)
                delegate.content.handleMemoryPressure()
                try check("При нехватке памяти активная сетка остаётся на экране", delegate.content.installed && window.isVisible)
                window.performClose(nil)
                await settle()
                try check("После закрытия процесс жив, окон нет", !window.isVisible && launcherCount() == 0)
                delegate.content.handleMemoryPressure()
                try check("Обработчик нехватки памяти выгружает скрытую сетку",
                          !delegate.content.installed && window.pointer.frames.isEmpty)
                print("Closed OK")
                fflush(stdout)
                for _ in 0..<90 where !window.isVisible { await settle() }
                try check("Launch Services вернул одно окно в том же процессе",
                          window.isVisible && window === delegate.window && launcherCount() == 1)
                await settle()
                try check("После выгрузки у значков снова есть рабочие области и сохранён прежний размер",
                          delegate.content.installed && session.grid.first.map { window.pointer.frames[.center($0)] != nil } == true &&
                          window.contentView?.bounds.size == NSSize(width: Theme.width, height: Theme.height))
                key(kVK_ANSI_Comma, ",", command: true)
                await settle()
                try check("Настройки и выход доступны после открытия",
                          session.showingSettings && menuHas("Завершить Apsio"))
                session.preferences.desktop.icons = .menuOnly
                await settle()
                try check("Значок строки меню можно вернуть", delegate.hasMenuIcon && NSApp.activationPolicy() == .accessory)
                delegate.statusItem?.button?.performClick(nil)
                await settle()
                try check("Нажатие на значок Apsio скрывает окно", !window.isVisible)
                delegate.content.handleMemoryPressure()
                try check("Открытые настройки защищены от выгрузки", session.showingSettings && delegate.content.installed)
                delegate.statusItem?.button?.performClick(nil)
                await settle()
                try check("Повторное нажатие возвращает то же окно и настройки",
                          window.isVisible && session.showingSettings && launcherCount() == 1)
                session.preferences.desktop.icons = .dockAndMenu
                await settle()
                try check("Оба значка можно вернуть", delegate.hasMenuIcon && NSApp.activationPolicy() == .regular)
                session.preferences.desktop.icons = .invisible
                key(kVK_Escape, "\u{1b}")
                await settle()
                let result = try Data(contentsOf: store.file)
                try check("Смена видимости сохранила раскладку и окно", data == result && window.isVisible && launcherCount() == 1)

                let document = store.directory.appendingPathComponent("Apsio-test.txt")
                try Data("Apsio".utf8).write(to: document)
                let receiver = Installed(url: Bundle.main.bundleURL, bundle: Bundle.main.bundleIdentifier!, name: "WindowTests")
                var sent: Bool?
                SystemActions.launch([document], using: receiver) { sent = $0 }
                for _ in 0..<18 where sent == nil || deliveredFiles.isEmpty { await settle() }
                try check("NSWorkspace доставил тестовый документ в выбранный пакет",
                          sent == true && deliveredFiles.map { $0.resolvingSymlinksInPath().path } == [document.resolvingSymlinksInPath().path])
                var rejected: Bool?
                SystemActions.launch([store.directory], using: receiver) { rejected = !$0 }
                try check("Вместо документа нельзя отправить каталог", rejected == true && deliveredFiles.count == 1)
                try FileManager.default.removeItem(at: store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Hidden OK")
                exit(0)
            }
            if restoring {
                try check("После перезапуска поиск пуст и активна главная", session.query.isEmpty && session.group == Layout.home)
                try check("Порядок и перенос из «Редко» сохранены", session.grid.first == books)
                try check("Иерархия папок сохранена", session.pathTitle(graph).contains("Анализ  ›  Графики"))
                try check("Лишних запусков нет", requests.isEmpty)
                try check("После перезапуска на месте пробел, избранное и имя страницы",
                          session.grid.contains(where: Layout.isGap) && session.favoriteIDs == [calc] &&
                          session.pageTitle(0) == "Работа")
                try check("Фоновая проверка после перезапуска не повторяется в тот же день",
                          session.preferences.automaticUpdateChecks && releaseChecks == 0 &&
                          delegate.updates.available?.version == "99.0.0" && !delegate.updates.unread)
                try check("Новый процесс восстановил настройки", session.preferences.language == .en &&
                          session.preferences.theme == .light && session.preferences.iconSize == 64 &&
                          !session.preferences.showLabels && window.appearance?.name == .aqua)
                try check("Однострочная панель сохранилась после перезапуска", session.preferences.compactHeader &&
                          (window.pointer.frames[.group(Layout.rare)]?.midY ?? .infinity) < 60)
                try check("Скорость и отдельные эффекты сохранились после перезапуска",
                          session.preferences.motion.speed == .quick && !session.preferences.motion[.panels] &&
                          session.preferences.motion[.pages] && session.preferences.motion[.window] && session.preferences.motion[.folders])
                try check("Восстановлены английские подписи и меню", menuHas("Settings…") &&
                          session.label(Layout.home) == "Home" && session.label(Layout.rare) == "Rarely Used")
                let restored = try Data(contentsOf: store.file)
                let expected = try Data(contentsOf: reference)
                try check("После смены языка и перезапуска раскладка побайтно совпадает",
                          restored == expected && session.children(Layout.rare) == [chess, clock])
                session.resetPreferences()
                await settle()
                try check("Сброс отключает запросы к GitHub", !Preferences(from: defaults).automaticUpdateChecks)
                try check("Сброс вернул двухстрочную панель", !Preferences(from: defaults).compactHeader &&
                          (window.pointer.frames[.group(Layout.rare)]?.midY ?? 0) > 70)
                try check("Сброс вернул автоматические переходы", Preferences(from: defaults).motion == MotionOptions())
                try check("Сброс настроек не меняет папки и скрытые приложения",
                          session.preferences == Preferences() && session.children(Layout.rare) == [chess, clock] &&
                          session.pathTitle(graph).contains("Анализ  ›  Графики"))
                try FileManager.default.removeItem(at:store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Restore OK")
                exit(0)
            }
            try check("На чистой раскладке программы не прячутся сами", session.children(Layout.rare).isEmpty)
            for item in [books, chess, clock] { session.move(item, into: Layout.rare) }
            await settle()
            try check("На главной есть все три утилиты", [meter, graph, capture].allSatisfy(session.grid.contains))
            try snapshot(window, "Apsio")
            let frames = window.pointer.frames
            key(kVK_RightArrow, "\u{f703}")
            key(kVK_RightArrow, "\u{f703}")
            await settle()
            try check("Стрелки меняют выделение внутри страницы без перестройки областей переноса",
                      session.selection == session.grid[1] && frames == window.pointer.frames)
            try snapshot(window, "GridCursor")
            session.showPage(0)
            await settle()
            try check("Сброс курсора работает без смены страницы", session.selection == nil && session.page == 0)
            guard let normalTab = window.pointer.frames[.group(Layout.rare)],
                  let normalCell = window.pointer.frames[.center(meter)] else { throw Issue("Не найдена обычная панель") }
            let initialGrid = session.grid
            let originalSystemAppearance = NSApp.appearance
            let originalLayout = try Data(contentsOf: store.file)
            key(kVK_ANSI_Comma, ",", command: true)
            try? await Task.sleep(nanoseconds: 85_000_000)
            try snapshot(window, "PanelEntering")
            await settle()
            try check("⌘, открывает настройки", session.showingSettings && menuHas("Настройки…"))
            try snapshot(window, "Settings")
            session.pane = .dockApps
            await settle()
            try check("Предпросмотр без записи и перезапуска", dock.inspect() == .replace && dockRefreshes == 0)
            try snapshot(window, "DockPreview")
            key(kVK_Escape, "\u{1b}")
            try check("Esc отменяет замену и возвращает в основные настройки",
                      session.showingSettings && session.pane == .general && dockRefreshes == 0)
            try check("Подтверждена только тестовая замена", dock.confirm(.replace) == .dockReplaced)
            await settle()
            session.pane = .dockApps
            await settle()
            try snapshot(window, "DockRestore")
            try check("Предложен возврат, сочетания и раскладка не изменились", dock.inspect() == .restore &&
                      dockRefreshes == 1 && session.preferences.desktop.hotkey == KeyBinding() &&
                      !session.shortcutEnabled && originalLayout == (try? Data(contentsOf: store.file)))
            _ = delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: true)
            try check("Повторное открытие из настройки возвращает на сетку",
                      !session.showingSettings && session.group == Layout.home && window.isVisible)
            key(kVK_ANSI_Comma, ",", command: true)
            try check("Восстановлен тестовый значок Dock", dock.confirm(.restore) == .dockRestored && dockRefreshes == 2)
            session.requestFullscreen(true)
            for _ in 0..<24 where !session.preferences.fullscreen { await settle() }
            try check("Настройки открываются во весь экран", session.preferences.fullscreen &&
                      window.styleMask.contains(.fullScreen) && window.isVisible && session.showingSettings &&
                      Preferences(from: defaults).fullscreen)
            session.requestFullscreen(false)
            for _ in 0..<24 where session.preferences.fullscreen { await settle() }
            try check("Возврат к окну сохраняет сетку", !session.preferences.fullscreen && !window.styleMask.contains(.fullScreen) &&
                      window.isVisible && session.grid.count == 32 && !Preferences(from: defaults).fullscreen)
            try check("Значок меню без Dock по умолчанию", delegate.hasMenuIcon && NSApp.activationPolicy() == .accessory)
            session.recording = true
            key(kVK_Space, " ", command: true)
            try check("⌘Пробел нельзя переназначить", session.keyIssue?.phrase == .shortcutReserved &&
                      session.preferences.desktop.hotkey == KeyBinding())
            session.applyShortcut = { binding, _ in binding.code == kVK_ANSI_K ? .shortcutBusy : nil }
            session.recording = true
            key(kVK_ANSI_K, "k", command: true)
            try check("При записи видно занятое сочетание, старое сохранено",
                      session.keyIssue?.phrase == .shortcutBusy && session.keyIssue?.key.display(session.strings) == "⌘K" &&
                      session.preferences.desktop.hotkey == KeyBinding() && !session.shortcutEnabled)
            await settle()
            try snapshot(window, "HotkeyConflict")
            session.applyShortcut = { _, _ in nil }
            session.recording = true
            key(kVK_ANSI_K, "k", command: true)
            try check("Запись своего сочетания", session.preferences.desktop.hotkey.code == kVK_ANSI_K)
            session.applyShortcut = { _, _ in .shortcutSystem }
            session.changeShortcut(true)
            try check("При включении повторно проверяется выбранная клавиша", !session.shortcutEnabled &&
                      session.keyIssue?.phrase == .shortcutSystem && !defaults.bool(forKey: "useGlobalShortcut"))
            session.applyShortcut = { _, _ in nil }
            session.chooseKey(KeyBinding())
            try check("После замены предупреждение исчезает", session.keyIssue == nil)
            try checkRegistration()
            session.pane = .gridOptions
            session.preferences.desktop.rows = 5
            session.preferences.desktop.columns = 9
            await settle()
            try check("Сетка 9 × 5", session.pageSize == 45 && session.grid.count == 45)
            try snapshot(window, "GridSettings")
            session.preferences.desktop.rows = 4
            session.preferences.desktop.columns = 8
            session.pane = .design
            await settle()
            try snapshot(window, "Design")
            session.preferences.desktop.accent = .lime
            await settle()
            try check("Фирменный лайм доступен и сохранён", Accent.lime.light == 0xC9F745 &&
                      Preferences(from: defaults).desktop.accent == .lime)
            try snapshot(window, "Lime")
            session.preferences.compactHeader = true
            await settle()
            try check("Настройка панели применяется сразу", Preferences(from: defaults).compactHeader &&
                      (window.pointer.frames[.group(Layout.rare)]?.midY ?? .infinity) < normalTab.midY - 40)
            try snapshot(window, "CompactSettings")
            session.pane = .motion
            session.preferences.motion.speed = .smooth
            await settle()
            try snapshot(window, "Motion")
            session.preferences.motion[.folders] = false
            session.preferences.motion.speed = .off
            await settle()
            try snapshot(window, "MotionOff")
            try check("Выбор эффектов работает независимо от общей скорости",
                      Preferences(from: defaults).motion.speed == .off && !session.preferences.motion[.folders] &&
                      session.preferences.motion[.pages])
            session.preferences.motion[.folders] = true
            session.preferences.motion.speed = .smooth
            session.pane = .design
            session.activate(calc)
            try check("Клик сквозь настройки не запускает программу", requests.isEmpty)
            session.preferences.theme = .system
            await settle()
            try check("Системная тема наследуется от macOS", window.appearance == nil)
            session.preferences.theme = .light
            session.preferences.language = .en
            await settle()
            try check("Английские меню и встроенная папка", menuHas("New Folder") && menuHas("Settings…") &&
                      session.label("folder:utilities") == "Utilities")
            try check("Светлая тема меняет только окно Apsio", window.appearance?.name == .aqua &&
                      NSApp.appearance === originalSystemAppearance)
            try snapshot(window, "SettingsLight")
            session.preferences.desktop.accent = .honey
            session.preferences.language = .de
            await settle()
            try check("Немецкое меню", menuHas("Einstellungen…") && session.label(Layout.home) == "Start")
            try snapshot(window, "SettingsDE")
            session.pane = .motion
            await settle()
            try snapshot(window, "MotionDE")
            session.preferences.language = .es
            await settle()
            try snapshot(window, "MotionES")
            session.pane = .updates
            await settle()
            try snapshot(window, "UpdatesES")
            session.pane = .general
            try check("Испанские подписи и меню", menuHas("Ajustes…") && session.label(Layout.rare) == "Poco usadas")
            session.preferences.language = .en
            key(kVK_Escape, "\u{1b}")
            await settle()
            try check("Esc закрыл только настройки", !session.showingSettings && window.isVisible)
            try check("Компактный режим освободил место для той же сетки",
                      session.grid == initialGrid && (window.pointer.frames[.center(meter)]?.minY ?? .infinity) < normalCell.minY - 34)
            try snapshot(window, "CompactLight")
            session.preferences.compactHeader = false
            await settle()
            try snapshot(window, "HomeLight")
            session.preferences.compactHeader = true
            session.query = "калькулятор"
            try check("Английский интерфейс находит точное русское название", session.selection == calc)
            session.query = ""
            await settle()
            key(kVK_ANSI_N, "n", command: true)
            await settle()
            key(kVK_Return, "\r")
            await settle()
            try check("Ошибка редактора на английском", session.notice?.key == .missingName &&
                      session.t(.missingName) == "Enter a folder name." && window.appearance?.name == .aqua)
            try snapshot(window, "EditorLight")
            key(kVK_Escape, "\u{1b}")
            session.preferences.language = .ru
            session.preferences.theme = .dark
            await settle()
            try snapshot(window, "CompactHeader")
            try check("Без согласия нет автоматических запросов",
                      !session.preferences.automaticUpdateChecks && releaseChecks == 0)
            session.preferences.automaticUpdateChecks = true
            await settle()
            try check("Сведения о новой версии не прерывают работу",
                      releaseChecks == 1 && delegate.updates.unread && !session.modal &&
                      session.grid == initialGrid && session.notice == nil && requests.isEmpty)
            try snapshot(window, "UpdateBadge")
            key(kVK_ANSI_Comma, ",", command: true)
            await settle()
            try check("На другой вкладке индикатор остаётся", session.showingSettings && delegate.updates.unread)
            try snapshot(window, "UpdateTab")
            session.pane = .updates
            await settle()
            try check("Просмотр скрывает индикатор и сохраняет ссылку на релиз",
                      !delegate.updates.unread && delegate.updates.available?.page.absoluteString ==
                          "https://github.com/rayout/apsio/releases/tag/v99.0.0")
            try snapshot(window, "Updates")
            delegate.updates.checkNow()
            await settle()
            try check("Повторная ручная проверка не возвращает точку", releaseChecks == 2 && !delegate.updates.unread)
            key(kVK_Escape, "\u{1b}")
            session.pane = .general
            await settle()
            session.hide()
            delegate.show()
            try check("Окно доступно с первого кадра", window.isVisible && window.alphaValue == 1)
            await settle()
            try check("После появления окно полностью видно", window.isVisible && window.alphaValue == 1)
            session.hide()
            delegate.show()
            try? await Task.sleep(nanoseconds: 35_000_000)
            session.hide()
            delegate.show()
            await settle()
            await waitForWindow { window.isKeyWindow && window.alphaValue == 1 }
            try check("Повторный показ во время анимации оставляет одно рабочее окно",
                      window.isKeyWindow && window.alphaValue == 1 &&
                      NSApp.windows.filter { $0 is LauncherWindow && $0.isVisible }.count == 1)
            session.preferences.motion[.window] = false
            session.hide()
            delegate.show()
            try check("Без эффекта окно сразу непрозрачно", window.isVisible && window.alphaValue == 1)
            session.begin(.create(parent: Layout.home, items: []))
            session.draft = "Черновик"
            session.hide()
            delegate.content.handleMemoryPressure()
            delegate.show()
            try check("При возврате из фона редактор сохраняет ввод",
                      session.draft == "Черновик" && session.editing != nil && delegate.content.installed)
            session.cancel()
            session.preferences.motion[.window] = true
            await settle()
            let currentLayout = try Data(contentsOf: store.file)
            try check("Смена настроек не затронула раскладку и тему системы", currentLayout == originalLayout &&
                      window.appearance?.name == .darkAqua && NSApp.appearance === originalSystemAppearance)
            try check("Обе цели переноса на вторую страницу доступны",
                      window.pointer.frames[.page(1)] != nil && window.pointer.frames[.pageArrow(1)] != nil)
            key(kVK_ANSI_F, "f", command: true)
            await settle()
            try check("⌘F активировал ввод", window.firstResponder is NSTextView)
            let keys = [kVK_ANSI_C, kVK_ANSI_A, kVK_ANSI_L, kVK_ANSI_C, kVK_ANSI_U,
                        kVK_ANSI_L, kVK_ANSI_A, kVK_ANSI_T, kVK_ANSI_O, kVK_ANSI_R]
            for (code, letter) in zip(keys, "calculator") { key(code, String(letter)) }
            await settle()
            try check("Быстрый ввод без пропуска букв", session.query == "calculator" && session.grid.contains(calc))
            try check("Поиск скрывает цели переноса панели", window.pointer.frames[.group(Layout.rare)] == nil)
            try snapshot(window, "CompactSearch")
            key(kVK_Escape, "\u{1b}")
            await settle()
            try check("Esc очистил поле поиска", session.query.isEmpty && session.items.count > 32)
            key(kVK_ANSI_3, "3", command: true)
            await settle()
            try check("⌘3 открывает подсказки, последние запуски видны без перемещения приложений",
                      session.group == Session.suggestions && session.grid == [meter, graph, capture] &&
                      session.dateLabel(meter) != nil && Array(session.children(Layout.home).prefix(initialGrid.count)) == initialGrid)
            try snapshot(window, "RareSuggestions")
            session.preferences.rareDays = 60
            try check("Смена порога сокращает только подсказки", session.grid == [meter, graph])
            session.preferences.rareDays = 30
            session.go(Layout.rare)
            await settle()
            try check("Вручную отложенные программы сохранились", session.grid == [books, chess, clock])
            session.preferences.compactHeader = false
            await settle()
            try check("Возврат полной панели сохранил раздел", session.group == Layout.rare &&
                      window.pointer.frames[.group(Layout.rare)] == normalTab)
            try snapshot(window, "Rare")
            key(kVK_ANSI_4, "4", command: true)
            await settle()
            try check("⌘4 открывает новые приложения без системных обновлений", session.group == Session.recent && session.grid.isEmpty)
            try snapshot(window, "NewAppsEmpty")
            key(kVK_ANSI_2, "2", command: true)
            try check("Все приложения доступны без пропусков", session.items.count == catalog.count)
            key(kVK_ANSI_1, "1", command: true)
            await settle()
            key(kVK_PageDown, "\u{f72d}")
            try check("Следующая страница", session.page == 1)
            try? await Task.sleep(nanoseconds: 140_000_000)
            try snapshot(window, "PageNext")
            await settle()
            let secondPage = session.grid
            try check("Цели переноса соответствуют второй странице",
                      window.pointer.frames[.center(meter)] == nil &&
                      secondPage.allSatisfy { window.pointer.frames[.center($0)] != nil })
            key(kVK_PageUp, "\u{f72c}")
            try check("Первая страница", session.page == 0)
            try? await Task.sleep(nanoseconds: 140_000_000)
            try snapshot(window, "PageBack")
            await settle()
            for _ in 0..<3 {
                key(kVK_PageDown, "\u{f72d}")
                try? await Task.sleep(nanoseconds: 45_000_000)
                key(kVK_PageUp, "\u{f72c}")
                try? await Task.sleep(nanoseconds: 45_000_000)
            }
            let start = Date()
            while window.pointer.frames[.center(meter)] != normalCell && Date().timeIntervalSince(start) < 1 {
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
            print("Page settled after reversal in \(Int(Date().timeIntervalSince(start) * 1000)) ms")
            try snapshot(window, "Reversed")
            try check("Быстрая смена направления возвращает исходную сетку без запуска",
                      session.page == 0 && session.grid == initialGrid && requests.isEmpty &&
                      window.pointer.frames[.center(meter)] == normalCell &&
                      secondPage.allSatisfy { window.pointer.frames[.center($0)] == nil })
            session.preferences.motion[.pages] = false
            key(kVK_PageDown, "\u{f72d}")
            try? await Task.sleep(nanoseconds: 60_000_000)
            try snapshot(window, "PageInstant")
            try check("Без перехода вторая страница по-прежнему доступна", session.grid == secondPage)
            session.preferences.motion[.pages] = true
            session.hide()
            delegate.show()
            await settle()
            try check("Повторное открытие сразу показывает главную без перелистывания",
                      session.grid == initialGrid && window.pointer.frames[.center(meter)] == normalCell)
            if let tools = session.grid.first(where: { session.layout.titles[$0] == "Утилиты" }) {
                session.activate(tools)
                try? await Task.sleep(nanoseconds: 110_000_000)
                try snapshot(window, "FolderEntering")
                await settle()
                try snapshot(window, "Folder")
                key(kVK_Escape, "\u{1b}")
                try check("Esc вернул к значку папки", session.group == Layout.home && session.selection == tools)
            }
            key(kVK_ANSI_N, "n", command: true)
            await settle()
            await waitForWindow { session.editing != nil && window.firstResponder is NSTextView }
            try check("⌘N открыл создание папки", session.editing != nil)
            try check("Имя новой папки сразу принимает ввод", window.firstResponder is NSTextView)
            try snapshot(window, "Create")
            key(kVK_Escape, "\u{1b}")
            try check("Esc отменил создание", session.editing == nil)
            await settle()
            try drag(graph, .center(meter))
            await settle()
            try check("Перенос на значок предлагает создать папку", session.editing != nil)
            session.draft = "Анализ"
            session.decoration = FolderStyle(color: .lilac, symbol: "📊")
            key(kVK_Return, "\r")
            guard let analysis = session.layout.parent(of: graph) else { throw Issue("Папка не создана") }
            try check("Обе утилиты в папке", session.children(analysis) == [meter, graph])
            try check("Папка с цветом и эмодзи", session.layout.styles?[analysis] == FolderStyle(color: .lilac, symbol: "📊"))
            session.activate(analysis)
            key(kVK_ANSI_N, "n", command: true)
            session.draft = "Графики"
            key(kVK_Return, "\r")
            guard let charts = session.selection else { throw Issue("Вложенная папка не создана") }
            session.drop(graph, on: .center(charts))
            try check("Программа во вложенной папке", session.children(charts) == [graph])
            session.go(Layout.home)
            // A folder transition deliberately unpublishes drop targets until its
            // animation finishes. Wait for both real hit areas, not a fixed frame time.
            await waitForWindow {
                window.pointer.frames[.center(capture)] != nil && window.pointer.frames[.center(analysis)] != nil
            }
            try drag(capture, .center(analysis), fraction: 0.15)
            try check("Перестановка между соседями", session.items.firstIndex(of: capture)! + 1 == session.items.firstIndex(of: analysis)!)
            await settle()
            session.preferences.compactHeader = true
            await settle()
            try drag(capture, .group(Layout.rare))
            try check("Скрытие без удаления", !session.items.contains(capture) && session.children(Layout.rare).contains(capture))
            session.drop(capture, on: .group(Layout.home))
            session.drop(books, on: .group(Layout.home))
            try check("Возврат в начало главной", session.items.first == books)
            session.begin(.rename(analysis))
            session.decoration = FolderStyle(color: .lime, symbol: "📊")
            session.submit()
            try check("Оформление папки применено", session.layout.styles?[analysis] == FolderStyle(color: .lime, symbol: "📊"))
            session.pin(calc)
            session.begin(.namePage(0))
            session.draft = "Работа"
            session.submit()
            session.insertSpace(before: capture)
            await settle()
            try snapshot(window, "CompactFavorites")
            session.preferences.compactHeader = false
            await settle()
            try snapshot(window, "Workspace")
            session.preferences.compactHeader = true
            await settle()
            let gap = session.grid.firstIndex(where: Layout.isGap)!
            let beforeSpace = session.layout
            try drag(calc, .slot(gap))
            try check("Значок попал в конкретное пустое место", session.grid[gap] == calc)
            window.makeFirstResponder(nil)
            key(kVK_ANSI_Z, "z", command: true)
            try check("⌘Z возвращает пробел и позицию", session.layout == beforeSpace)
            session.mark(calc)
            session.mark(capture)
            key(kVK_ANSI_N, "n", command: true)
            try check("⌘N включает все выделенные значки", session.editing == .create(parent: Layout.home, items: session.orderedSelection)
                      && session.orderedSelection.count == 2)
            key(kVK_Escape, "\u{1b}")
            await settle()
            try drag(calc, .center(analysis))
            try check("Два значка одним переносом в папку", session.children(analysis).contains(calc) &&
                      session.children(analysis).contains(capture))
            session.history(redo: false)
            try check("Отмена группового переноса за один шаг", session.layout == beforeSpace)
            session.query = "Grapher"
            key(kVK_Return, "\r", command: true)
            try check("⌘Return показывает значок внутри папки", session.group == charts && session.selection == graph && session.query.isEmpty)
            await settle()
            try check("В компактной панели доступны переносы на уровень вверх и домой",
                      window.pointer.frames[.group(analysis)] != nil && window.pointer.frames[.group(Layout.home)] != nil)
            try snapshot(window, "CompactFolder")
            session.go(Layout.home)
            session.query = "Grapher"
            try check("Поиск по вложенным папкам", session.grid == [graph])
            session.query = "Chess"
            try check("Поиск охватывает «Редко»", session.grid == [chess])
            session.query = "Calculator"
            try check("Найден калькулятор", session.grid.contains(calc))
            try check("Перемещение и поиск ничего не открыли", requests.isEmpty)
            session.query = session.label(calc)
            try check("Точное имя приложения важнее частичного совпадения", session.selection == calc)
            key(kVK_Return, "\r")
            key(kVK_Return, "\r", auto: true)
            if arguments.contains("--launch-calculator") {
                for _ in 0..<18 where session.busy { await settle() }
                try check("Система открыла Калькулятор", opened)
            }
            try check("Return запустил только выбранную программу", requests == [session.apps[calc]!.url])
            try check("После запуска Apsio скрыт и поиск очищен", !window.isVisible && session.query.isEmpty)
            _ = delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
            await settle()
            try check("Повторный вызов открыл главную", window.isVisible && session.group == Layout.home)
            session.query = "предыдущий поиск"
            delegate.show()
            try check("Открытие окна также очищает прошлый запрос", session.query.isEmpty)
            let saved = try Data(contentsOf: store.file)
            try saved.write(to: reference)
            session.preferences.language = .en
            session.preferences.theme = .light
            session.preferences.iconSize = 64
            session.preferences.showLabels = false
            session.preferences.motion.speed = .quick
            session.preferences.motion[.panels] = false
            await settle()
            try snapshot(window, "NoLabels")
            try check("Имя, позиция и вложенность сохранены при переводе",
                      session.pathTitle(graph).contains("Анализ  ›  Графики") && session.grid.first == books &&
                      session.children(Layout.rare) == [chess, clock])
            _ = defaults.synchronize()
            print("Window OK")
        } catch {
            print("Window ERROR — \(error.localizedDescription)")
            print("active", NSApp.isActive, "key", window.isKeyWindow, "visible", window.isVisible,
                  "alpha", window.alphaValue, "editor", session.editing != nil, "input", window.firstResponder is NSTextView)
            status = 1
        }
        if status != 0 {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: store.directory)
        }
        exit(status)
    }
}

// An isolated pasteboard delivers a local file to the actual SwiftUI drop destination.
@MainActor
final class ImageDrop: NSObject, NSDraggingInfo {
    var includeTiles = false
    weak var draggingDestinationWindow: NSWindow?
    let draggingPasteboard = NSPasteboard.withUniqueName()
    let draggingSourceOperationMask = NSDragOperation.copy
    let draggingSequenceNumber = 581
    var draggingLocation = NSPoint(x: 456, y: 638 - 371)
    var draggedImageLocation: NSPoint { draggingLocation }
    nonisolated var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingFormation: NSDraggingFormation = .none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }

    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?,
                                classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {
        let objects = draggingPasteboard.readObjects(forClasses: classes, options: searchOptions) ?? []
        var stop: ObjCBool = false
        for (index, object) in objects.enumerated() {
            if let item = object as? NSPasteboardWriting { block(NSDraggingItem(pasteboardWriter: item), index, &stop) }
            if stop.boolValue { break }
        }
    }

    func send(_ file: URL, to window: NSWindow) throws {
        try send(Data(file.absoluteString.utf8), kind: file.isFileURL ? .fileURL : .URL, to: window)
    }

    func send(_ data: Data, kind: NSPasteboard.PasteboardType, to window: NSWindow) throws {
        draggingDestinationWindow = window
        draggingPasteboard.declareTypes([kind], owner: nil)
        guard draggingPasteboard.setData(data, forType: kind),
              let view = window.contentView else {
            throw Issue("Не удалось создать тестовый перенос")
        }
        // SwiftUI can register a child destination instead of the hosting view.
        func destinations(_ node: NSView) -> [NSView] {
            guard !node.isHidden, node.bounds.contains(node.convert(draggingLocation, from: nil)) else { return [] }
            let candidates = node.subviews.reversed().flatMap(destinations)
            return node.registeredDraggedTypes.isEmpty ? candidates : candidates + [node]
        }
        // Editor tests intentionally skip tiles that can also open dropped documents.
        let targets = destinations(view).filter { includeTiles || kind.rawValue == "local.projectresume.board-shortcut" || $0.bounds.width > 350 }
        for target in targets {
            let accepted = target.draggingEntered(self)
            if accepted.isEmpty {
                target.draggingExited(self)
                continue
            }
            _ = target.draggingUpdated(self)
            guard target.prepareForDragOperation(self), target.performDragOperation(self) else {
                throw Issue("Не удалось передать файл в \(type(of: target))")
            }
            target.concludeDragOperation(self)
            return
        }
        throw Issue("Перенос не принят. Получатели \(targets.map { String(describing: type(of: $0)) }), типы \(draggingPasteboard.types ?? [])")
    }
}

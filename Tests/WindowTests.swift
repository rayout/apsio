import AppKit
import Carbon.HIToolbox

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
        if arguments.contains("--hidden-check") {
            var prefs = Preferences(from: result)
            prefs.desktop.icons = .invisible
            prefs.save(to: result)
        }
        return result
    }()
    static let store = Store(directory: FileManager.default.temporaryDirectory
        .appendingPathComponent("apsio-window-\(runID.uuidString)"))
    // Capture only built-in macOS apps. Other installed apps remain private.
    static let catalog = Catalog.scan(roots: [Catalog.roots[0], Catalog.roots[3]]).map { app in
        var sample = app
        sample.added = nil
        let ages = ["Digital Color Meter": 100, "Grapher": 70, "Screenshot": 36]
        sample.lastUsed = ages[app.englishName].map { Date().addingTimeInterval(-Double($0) * 86_400) }
        return sample
    }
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

    static func latestRelease() async throws -> Release {
        releaseChecks += 1
        return Release("v99.0.0")!
    }

    static var requests: [URL] = []
    static var opened = false
    static var deliveredFiles: [URL] = []

    static func open(_ item: Installed, completion: @escaping @MainActor (Bool) -> Void) {
        requests.append(item.url)
        if arguments.contains("--launch-calculator"), item.url.path == "/System/Applications/Calculator.app" {
            SystemActions.open(item) { success in opened = success; completion(success) }
        } else {
            completion(true)
        }
    }

    private static func check(_ message: String, _ condition: Bool) throws {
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

    private static func settle() async { try? await Task.sleep(nanoseconds: 300_000_000) }

    private static func snapshot(_ window: NSWindow, _ name: String) throws {
        guard let view = window.contentView?.superview,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else { throw Issue("Не удалось получить содержимое окна") }
        view.layoutSubtreeIfNeeded()
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { throw Issue("Сбой PNG") }
        try png.write(to: Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("\(name).png"))
    }

    // Render only system apps from an isolated layout for the public site.
    private static func siteScreens(_ session: Session, _ window: NSWindow) async throws {
        let russian = arguments.contains("--film") && arguments.contains("--ru")
        session.preferences.language = russian ? .ru : .en
        session.preferences.desktop.accent = .lime
        session.preferences.desktop.columns = 6
        session.preferences.desktop.rows = 3
        session.preferences.iconSize = 80
        func apps(_ names: [String]) -> [String] {
            names.compactMap { name in catalog.first { $0.englishName == name }?.id }
        }
        let main = apps(["Safari", "Messages", "Mail", "Calendar", "Notes", "Photos", "Music", "Maps",
                         "Reminders", "Freeform", "Calculator", "App Store", "Terminal", "System Settings",
                         "Finder", "Home", "Contacts", "FaceTime"])
        if arguments.contains("--film") {
            func frame(_ name: String) async throws {
                await settle()
                try snapshot(window, (russian ? "Film-ru-" : "Film-") + name)
            }
            let creative = apps(["Preview", "QuickTime Player", "Photo Booth", "Screenshot"])
            guard creative.count == 4, main.count >= 17 else { throw Issue("Missing demo apps") }
            for id in (Array(main.prefix(7)) + creative + Array(main.dropFirst(7))).reversed() {
                session.move(id, into: Layout.home, at: .first)
            }
            session.begin(.namePage(0))
            session.draft = russian ? "На каждый день" : "Everyday"
            session.submit()
            try await frame("start")
            for (index, id) in creative.enumerated() {
                session.mark(id)
                try await frame("mark\(index)")
            }
            session.createFolder()
            try await frame("new")
            for n in 1...6 {
                session.draft = String((russian ? "Студия" : "Studio").prefix(n))
                try await frame("type\(n)")
            }
            session.selectIcon(.preset(.artDesign))
            try await frame("ready")
            session.submit()
            guard let studio = session.selection, session.children(studio) == creative else {
                throw Issue("Incorrect demo folder")
            }
            try await frame("created")
            session.go(Layout.home)
            try await frame("home")
            session.begin(.rename(studio))
            try await frame("folder")
            session.cancel()
            for n in 1...5 {
                session.query = String("photo".prefix(n))
                if n == 5, session.selection != creative[2],
                   let index = session.grid.firstIndex(of: creative[2]) {
                    session.navigate(index)
                }
                try await frame("query\(n)")
            }
            guard session.selection == creative[2] else { throw Issue("Unexpected search result") }
            session.locate(creative[2])
            try await frame("found")
            session.go(Layout.home)
            session.preferences.theme = .light
            try await frame("light")
            session.pane = .design
            session.toggleSettings()
            try await frame("appearance")
            return
        }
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
    private static func click(_ x: CGFloat, _ y: CGFloat, in window: NSWindow) async throws {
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
            try? await Task.sleep(nanoseconds: 45_000_000)
            print("Window fade, 45 ms: \(window.alphaValue), reduce motion: \(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)")
            await settle()
            try check("После появления окно полностью видно", window.isVisible && window.alphaValue == 1)
            session.hide()
            delegate.show()
            try? await Task.sleep(nanoseconds: 35_000_000)
            session.hide()
            delegate.show()
            await settle()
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
            try check("⌘N открыл создание папки", session.editing != nil && window.firstResponder is NSTextView)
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
            await settle()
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
private final class ImageDrop: NSObject, NSDraggingInfo {
    weak var draggingDestinationWindow: NSWindow?
    let draggingPasteboard = NSPasteboard.withUniqueName()
    let draggingSourceOperationMask = NSDragOperation.copy
    let draggingSequenceNumber = 581
    let draggingLocation = NSPoint(x: 456, y: 638 - 371)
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
        draggingDestinationWindow = window
        draggingPasteboard.declareTypes([.fileURL], owner: nil)
        guard draggingPasteboard.setData(Data(file.absoluteString.utf8), forType: .fileURL),
              let view = window.contentView else {
            throw Issue("Не удалось создать тестовый перенос")
        }
        // SwiftUI can register a child destination instead of the hosting view.
        func destinations(_ node: NSView) -> [NSView] {
            guard !node.isHidden, node.bounds.contains(node.convert(draggingLocation, from: nil)) else { return [] }
            let candidates = node.subviews.reversed().flatMap(destinations)
            return node.registeredDraggedTypes.isEmpty ? candidates : candidates + [node]
        }
        // Only address the editor, never a document receiver on a background tile.
        let targets = destinations(view).filter { $0.bounds.width > 350 }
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

// This private test bundle can receive its own fixture through Launch Services.
// The production launcher declares no document types or open-file callbacks.
extension AppDelegate {
    @objc func application(_ application: NSApplication, open urls: [URL]) {
        WindowTests.deliveredFiles.append(contentsOf: urls)
    }
}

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
    static let catalog = Catalog.scan(roots: [Catalog.roots[0], Catalog.roots[3]])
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

    // Render the public gallery from an isolated English layout with system apps only.
    private static func siteScreens(_ session: Session, _ window: NSWindow) async throws {
        session.preferences.language = .en
        session.preferences.desktop.accent = .lime
        session.preferences.desktop.columns = 6
        session.preferences.desktop.rows = 3
        session.preferences.iconSize = 80
        func apps(_ names: [String]) -> [String] {
            names.compactMap { name in catalog.first { $0.englishName == name }?.id }
        }
        let tools = apps(["Screenshot", "Digital Color Meter", "Grapher", "Preview", "Photo Booth", "QuickTime Player"])
        session.begin(.create(parent: Layout.home, items: tools))
        session.decoration = FolderStyle(color: .lilac, symbol: "🎨")
        session.draft = "Studio"
        session.submit()
        guard let studio = session.selection else { throw Issue("Missing Studio folder") }
        let main = apps(["Safari", "Messages", "Mail", "Calendar", "Notes", "Photos", "Music", "Maps",
                         "Reminders", "Freeform", "Calculator", "App Store", "Terminal", "System Settings",
                         "Finder", "Home", "Contacts", "FaceTime"])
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
                window.performClose(nil)
                await settle()
                try check("После закрытия процесс жив, окон нет", !window.isVisible && launcherCount() == 0)
                print("Closed OK")
                fflush(stdout)
                for _ in 0..<90 where !window.isVisible { await settle() }
                try check("Launch Services вернул одно окно в том же процессе",
                          window.isVisible && window === delegate.window && launcherCount() == 1)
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
                try check("Новый процесс восстановил настройки", session.preferences.language == .en &&
                          session.preferences.theme == .light && session.preferences.iconSize == 64 &&
                          !session.preferences.showLabels && window.appearance?.name == .aqua)
                try check("Восстановлены английские подписи и меню", menuHas("Settings…") &&
                          session.label(Layout.home) == "Home" && session.label(Layout.rare) == "Rarely Used")
                let restored = try Data(contentsOf: store.file)
                let expected = try Data(contentsOf: reference)
                try check("После смены языка и перезапуска раскладка побайтно совпадает",
                          restored == expected && session.children(Layout.rare) == [chess, clock])
                session.resetPreferences()
                try check("Сброс настроек не меняет папки и скрытые приложения",
                          session.preferences == Preferences() && session.children(Layout.rare) == [chess, clock] &&
                          session.pathTitle(graph).contains("Анализ  ›  Графики"))
                try FileManager.default.removeItem(at:store.directory)
                defaults.removePersistentDomain(forName: suite)
                print("Restore OK")
                exit(0)
            }
            try check("На главной есть все три утилиты", [meter, graph, capture].allSatisfy(session.grid.contains))
            try snapshot(window, "Apsio")
            let originalSystemAppearance = NSApp.appearance
            let originalLayout = try Data(contentsOf: store.file)
            key(kVK_ANSI_Comma, ",", command: true)
            await settle()
            try check("⌘, открывает настройки", session.showingSettings && menuHas("Настройки…"))
            try snapshot(window, "Settings")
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
            session.preferences.language = .es
            await settle()
            try check("Испанские подписи и меню", menuHas("Ajustes…") && session.label(Layout.rare) == "Poco usadas")
            session.preferences.language = .en
            key(kVK_Escape, "\u{1b}")
            await settle()
            try check("Esc закрыл только настройки", !session.showingSettings && window.isVisible)
            try snapshot(window, "HomeLight")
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
            key(kVK_Escape, "\u{1b}")
            await settle()
            try check("Esc очистил поле поиска", session.query.isEmpty && session.items.count > 32)
            key(kVK_ANSI_3, "3", command: true)
            await settle()
            try check("В «Редко» попали Книги, Шахматы и Часы", session.grid == [books, chess, clock])
            try snapshot(window, "Rare")
            key(kVK_ANSI_2, "2", command: true)
            try check("Все приложения доступны без пропусков", session.items.count == catalog.count)
            key(kVK_ANSI_1, "1", command: true)
            key(kVK_PageDown, "\u{f72d}")
            try check("Следующая страница", session.page == 1)
            key(kVK_PageUp, "\u{f72c}")
            try check("Первая страница", session.page == 0)
            if let tools = session.grid.first(where: { session.layout.titles[$0] == "Утилиты" }) {
                session.activate(tools)
                await settle()
                try snapshot(window, "Folder")
                key(kVK_Escape, "\u{1b}")
                try check("Esc вернул к значку папки", session.group == Layout.home && session.selection == tools)
            }
            key(kVK_ANSI_N, "n", command: true)
            await settle()
            try check("⌘N открыл создание папки", session.editing != nil)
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
            try snapshot(window, "Workspace")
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

// This private test bundle can receive its own fixture through Launch Services.
// The production launcher declares no document types or open-file callbacks.
extension AppDelegate {
    @objc func application(_ application: NSApplication, open urls: [URL]) {
        WindowTests.deliveredFiles.append(contentsOf: urls)
    }
}

import Foundation

@main @MainActor
struct CoreTests {
    private static var total = 0

    static func check(_ message: String, _ condition: @autoclosure () throws -> Bool) throws {
        guard try condition() else { throw Issue("Ошибка — \(message)") }
        total += 1
        print("✓ \(message)")
    }

    static func rejects(_ message: String, _ perform: () throws -> Void) throws {
        do { try perform() } catch { try check(message, true); return }
        throw Issue("Ожидался отказ — \(message)")
    }

    static func main() async throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent("apsio-\(UUID().uuidString)")
        defer { AppDates.flush(); CatalogCache.flush(); try? files.removeItem(at: folder) }
        if !CommandLine.arguments.contains("--features") {
            try await startupTests(in: folder.appendingPathComponent("startup"))
            if CommandLine.arguments.contains("--startup") {
                print("Startup OK — \(total)")
                return
            }
        }
        try await launcherFeatures(in: folder.appendingPathComponent("launcher-features"))
        if CommandLine.arguments.contains("--features") {
            print("Features OK — \(total)")
            return
        }
        let store = Store(directory: folder)
        func app(_ number: Int, prefix: String = "/Applications") -> Installed {
            Installed(url: URL(fileURLWithPath: "\(prefix)/Sample \(number).app"),
                      bundle: "test.sample.\(number)", name: "Пример \(number)")
        }
        let catalog = (1...72).map { app($0) }
        let a = app(1).id, b = app(2).id, c = app(3).id
        let home = Layout.home, rare = Layout.rare
        let suiteName = "local.projectresume.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try check("Чистые настройки", Preferences(from: defaults) == Preferences())
        try check("Региональный вариант языка", Language.preferred(["fr-CA", "es-MX"]) == .es)
        try check("Резервный английский язык", Language.preferred(["ko-KR"]) == .en)
        var preferences = Preferences()
        preferences.language = .de
        preferences.theme = .light
        preferences.iconSize = 60
        preferences.showLabels = false
        preferences.save(to: defaults)
        try check("Язык, тема, подписи и размер сохраняются", Preferences(from: defaults) == preferences)
        try check("Старая конфигурация сохраняет обычную шапку", !Preferences(from: defaults).compactHeader)
        preferences.compactHeader = true
        preferences.save(to: defaults)
        try check("Компактная шапка сохраняется с остальными настройками", Preferences(from: defaults) == preferences)
        defaults.removeObject(forKey: "motionOptions")
        try check("Предыдущая версия настроек получает автоматические переходы", Preferences(from: defaults) == preferences)
        var motion = MotionOptions()
        for effect in MotionEffect.allCases {
            let normal = motion.duration(effect, reduceMotion: false)
            motion.speed = .smooth
            let smooth = motion.duration(effect, reduceMotion: false)
            motion.speed = .quick
            let quick = motion.duration(effect, reduceMotion: false)
            try check("Скорость перехода \(effect)", 0 < quick && quick < normal && normal < smooth && smooth <= 0.25)
            motion[effect] = false
            try check("Независимый переключатель \(effect)", MotionEffect.allCases.allSatisfy {
                (motion.duration($0, reduceMotion: false) == 0) == ($0 == effect)
            })
            motion[effect] = true
            for speed in MotionSpeed.allCases {
                motion.speed = speed
                try check("Уменьшение движения \(effect) / \(speed)", motion.duration(effect, reduceMotion: true) == 0)
            }
            try check("Все переходы отключены", motion.duration(effect, reduceMotion: false) == 0)
            motion.speed = .automatic
        }
        preferences.motion.speed = .smooth
        preferences.motion[.panels] = false
        preferences.motion.speed = .off
        preferences.save(to: defaults)
        var restoredMotion = Preferences(from: defaults).motion
        restoredMotion.speed = .quick
        try check("Отключение и включение сохраняет выбор эффектов", !restoredMotion[.panels] && restoredMotion[.pages])
        defaults.set(Data("bad".utf8), forKey: "motionOptions")
        preferences.motion = MotionOptions()
        try check("Сбой чтения анимаций не сбрасывает остальные настройки", Preferences(from: defaults) == preferences)
        defaults.removeObject(forKey: "compactHeader")
        defaults.set("bad", forKey: "interfaceLanguage")
        defaults.set("bad", forKey: "appearance")
        defaults.set(666, forKey: "gridIconSize")
        defaults.set(true, forKey: "showLabels")
        try check("Недопустимые параметры заменяются стандартными", Preferences(from: defaults) == Preferences())

        let viewSuite = "Apsio-View-" + UUID().uuidString
        let viewDefaults = UserDefaults(suiteName: viewSuite)!
        defer { viewDefaults.removePersistentDomain(forName: viewSuite) }
        viewDefaults.set(true, forKey: "compactHeader")
        viewDefaults.set(false, forKey: "showLabels")
        viewDefaults.set(false, forKey: "showRecents")
        viewDefaults.set(true, forKey: "hideHomeExtras")
        var view = Preferences(from: viewDefaults)
        try check("Обновление сохраняет прежнюю компактную шапку и скрытые элементы",
                  view.windowMode == .compact && view.hideHomeExtras && !view.showRecents && !view.showLabels)
        view.windowMode = .minimal
        try check("Минималистичный вид учитывает отключённые элементы",
                  !view.elements.cards && !view.elements.hints && !view.showRecents && !view.showLabels && view.hideHomeExtras)
        view.windowMode = .standard
        view.showRecents = true
        view.showLabels = true
        view.hideHomeExtras = false
        view.windowMode = .minimal
        try check("Новый вид запоминает выбор с первого включения",
                  !view.showRecents && !view.showLabels && view.hideHomeExtras)
        view.elements.favorites = false
        view.elements.groups = true
        let simple = view.elements
        view.windowMode = .appsOnly
        try check("Вид с сеткой оставляет подписи и скрывает дополнительные панели",
                  view.elements == WindowElements(favorites: false, recents: false, labels: true,
                                                  widgets: false, groups: false, hints: false, cards: false))
        view.elements.widgets = true
        view.elements.cards = true
        view.save(to: viewDefaults)
        var reopened = Preferences(from: viewDefaults)
        try check("Выбор вида и элементов пережил перезапуск", reopened == view)
        reopened.windowMode = .minimal
        try check("Изменения вида с сеткой не затронули минималистичный", reopened.elements == simple)
        reopened.windowMode = .compact
        try check("Обычный и компактный виды сохраняют общие элементы", reopened.elements == WindowElements())
        reopened.elements.groups = false
        reopened.save(to: viewDefaults)
        try check("Скрытие только групп сохраняется отдельно от виджетов", Preferences(from: viewDefaults) == reopened)
        viewDefaults.set("invalid", forKey: "launcherMode")
        viewDefaults.set(Data("bad".utf8), forKey: "minimalElements")
        let recovered = Preferences(from: viewDefaults)
        try check("Неверные данные одного вида не портят остальные",
                  recovered.windowMode == .compact && recovered.elements == reopened.elements &&
                  recovered.elements(for: .appsOnly) == view.elements && !recovered.elements(for: .minimal).hints)

        try check("Краткие описания поддерживают все языки приложения",
                  Set(Language.allCases.filter { $0 != .system }.map(\.rawValue)) == ReleaseNotes.languages)
        for language in Language.allCases where language != .system {
            let strings = Strings(language)
            try check("Перевод всех фраз \(language.rawValue)", Set(strings.values.keys) == Set(Phrase.allCases.map(\.rawValue))
                && !strings.values.values.contains(where: \.isEmpty))
            try check("Подстановка имени и номера \(language.rawValue)",
                      [Phrase.page, .moveToPage, .moveToFolder, .dissolveInfo, .launchFailed,
                       .days, .updateAvailable, .whatsNew, .lastChecked, .checkLimited, .shortcutBusy, .shortcutSystem, .shortcutReserved].allSatisfy {
                          strings.text($0, "%@–Mixed").contains("%@–Mixed")
                      })
        }
        try await folderTests(in: folder.appendingPathComponent("folder-art"))
        let utility = Installed(url: URL(fileURLWithPath: "/System/Applications/Utilities/MockUtility.app"),
                                bundle: "mock.utility", name: "Mock Utility")
        var named = Layout.initial([utility])
        let utilities = "folder:utilities"
        try check("Стандартная папка переводится", named.title(utilities, strings: Strings(.es)) == "Utilidades")
        try named.rename(utilities, to: "Утилиты")
        try check("Пользовательское имя имеет приоритет", named.title(utilities, strings: Strings(.en)) == "Утилиты")
        var state = try store.load(catalog)
        try check("Исходный каталог без дублей", state.contents[home] == catalog.map(\.id))
        try state.move(a, to: home, at: .after(c))
        try check("Вперёд внутри раздела", Array(state.contents[home]!.prefix(3)) == [b, c, a])
        try state.move(a, to: home, at: .before(b))
        try check("Назад внутри раздела", state.contents[home] == catalog.map(\.id))
        try state.move(c, to: rare)
        try check("Программа только в одном разделе", !state.contents[home]!.contains(c) && state.contents[rare] == [c])
        try rejects("Запрещено переместить корень") { try state.move(home, to: rare) }
        try rejects("Запрещено переместить «Редко»") { try state.move(rare, to: home) }
        try rejects("Пустое название папки") { _ = try state.create(" ", in: home) }
        try rejects("Повтор одного объекта при группировке") { _ = try state.create("X", in: home, items: [a, a]) }
        let f = try state.create("Каталог", in: home, items: [a, b])
        let nested = try state.create("Группа", in: f, items: [b])
        try check("Папка в папке", state.path(to: b) == [home, f, nested, b])
        try rejects("Нет циклов в папках") { try state.move(f, to: nested) }
        try rejects("Перенос папки в себя") { try state.move(f, to: f) }
        try state.rename(nested, to: "  Файлы  ")
        try check("Переименование", state.title(nested) == "Файлы")
        try state.move(f, to: rare, at: .first)
        try check("Содержимое переезжает с папкой", state.path(to: b) == [rare, f, nested, b])
        try state.dissolve(f)
        try check("Расформирование сохраняет порядок", state.contents[rare] == [a, nested, c])
        try state.dissolve(nested)
        try check("Все приложения сохранены", state.contents[rare] == [a, b, c])
        try store.save(state)
        try check("Загрузка сохраняет раскладку", try store.load(catalog) == state)
        let reduced = Array(catalog.dropFirst())
        try check("Временная недоступность сохраняет место", try store.load(reduced) == state)
        let moved = app(1, prefix: "/Applications/Tools")
        var changed = state
        let replacement = Installed(url: app(1).url, bundle: "replacement", name: "Другое приложение")
        changed.reconcile(reduced + [replacement, moved])
        try changed.validate()
        try check("Новый пакет по прежнему пути не забирает место исходного",
                  changed.parent(of: a) == home && changed.contents[rare]?.first == moved.id)
        state = try store.load(reduced + [moved])
        try check("Однозначно перенесённый пакет сохраняет место", state.contents[rare] == [moved.id, b, c])
        state = try store.load(catalog + [moved])
        try check("Две копии одной программы сохранены", state.parent(of: a) == home && state.parent(of: moved.id) == rare)
        state = try store.load(catalog + [moved, app(73)])
        try check("Новая программа добавляется в конец", state.contents[home]?.last == app(73).id)

        // Deterministic stress test for cross-folder moves, including forbidden cycles.
        var seed: UInt64 = 123
        func pick(_ names: [String]) -> String {
            seed = seed &* 6364136223846793005 &+ 1
            return names[Int((seed >> 24) % UInt64(names.count))]
        }
        for i in 1...8 { _ = try state.create("Папка \(i)", in: home) }
        let groups = state.contents.keys.sorted()
        let nodes = (Array(state.identifiers.keys) + Array(state.titles.keys)).sorted()
        for i in 0..<500 {
            let item = pick(nodes), group = pick(groups)
            let before = state
            let allowed = state.canMove(item, to: group)
            do { try state.move(item, to: group, at: i.isMultiple(of: 2) ? .first : .last) }
            catch { if allowed || state != before { throw error } }
            try state.validate()
        }
        try store.save(state)
        try check("500 переносов и восстановление структуры", try store.load(catalog + [moved, app(73)]) == state)

        var requests: [URL] = []
        var finish: (@MainActor (Bool) -> Void)?
        try store.save(.initial(catalog))
        let session = Session(store: store, catalog: catalog) { item, done in requests.append(item.url); finish = done }
        session.navigate(1)
        session.shift(1)
        try check("Порядок с клавиатуры", session.grid.prefix(2).elementsEqual([b, a]))
        session.drop(a, on: .page(2))
        try check("Между страницами", session.page == 2 && session.grid.first == a)
        session.drop(a, on: .page(0))
        try check("Возврат с последней страницы", session.page == 0 && session.grid.first == a)
        let exactApp = Installed(url: URL(fileURLWithPath: "/Applications/Calc.app"), bundle: "mock.calc", name: "Калькулятор")
        let similarApp = Installed(url: URL(fileURLWithPath: "/Applications/Plot.app"), bundle: "mock.plot", name: "Графический калькулятор")
        let search = Session(store: Store(directory: folder.appendingPathComponent("search")),
                             catalog: [similarApp, exactApp]) { _, _ in }
        search.query = "калькулятор"
        try check("Русский запрос ставит точное имя первым", search.items == [exactApp.id, similarApp.id])
        search.query = "кальку"
        try check("Начало названия важнее совпадения в середине", search.selection == exactApp.id)
        search.load([similarApp])
        try check("Обновление каталога пересчитывает поиск", search.items == [similarApp.id])
        session.query = "Sample 1"
        let beforeSearch = session.layout
        session.drop(a, on: .after(b))
        try check("Поиск не меняет порядок", session.layout == beforeSearch)
        session.back()
        session.begin(.create(parent: home, items: [a, b]))
        session.cancel()
        try check("Отмена сохраняет данные", session.layout == beforeSearch)
        try check("Расстановка не запускает приложения", requests.isEmpty)
        session.activate(a)
        session.activate(b)
        try check("Пока открывается первое приложение, повтор игнорируется", requests == [app(1).url])
        finish?(false)
        try check("Ошибка запуска видна", session.notice != nil && !session.busy)
        session.activate("app:/not-in-index.app")
        try check("Внешний путь не открывается", requests.count == 1)
        let corrupt = Data("{broken".utf8)
        try corrupt.write(to: store.file)
        session.load(catalog)
        session.move(a, into: rare)
        try check("Повреждённые данные не перезаписываются", try Data(contentsOf: store.file) == corrupt && session.locked)
        try store.save(.initial(catalog))
        session.load(catalog)
        try files.removeItem(at: store.file)
        try files.createDirectory(at: store.file, withIntermediateDirectories: false)
        session.move(a, into: rare)
        try check("При сбое записи исходный порядок сохранён", session.grid.first == a && session.notice != nil)
        let suiteStore = Store(directory: folder.appendingPathComponent("features"))
        var examples = catalog
        examples[0].added = Date()
        examples[1].added = Date().addingTimeInterval(-89 * 24 * 3600)
        let model = Session(store: suiteStore, catalog: examples) { _, _ in }
        let base = model.layout
        model.go(Session.recent)
        try check("Новые программы отфильтрованы по дате", model.items == [a])
        model.go(home)
        model.mark(a)
        model.mark(c, range: true)
        try check("Диапазон выделения", model.orderedSelection == [a, b, c])
        model.move(b, into: rare, at: .first)
        try check("Групповой перенос в порядке сетки", model.children(rare) == [a, b, c])
        model.history(redo: false)
        try check("Отмена сохраняет всю группу", model.layout == base && model.canRedo)
        model.history(redo: true)
        try check("Повтор переноса", model.children(rare) == [a, b, c])
        model.history(redo: false)
        model.insertSpace(before: b)
        try check("Создание пробела сбросило повтор", Layout.isGap(model.items[1]) && !model.canRedo)
        model.drop(c, on: .slot(1))
        try check("Перенос на пустую ячейку", model.items[1] == c && Layout.isGap(model.items[3]))
        model.pack()
        try check("Уплотнение сетки", model.items.count == examples.count && !model.items.contains(where: Layout.isGap))
        model.pin(b)
        model.begin(.namePage(model.pageCount))
        model.draft = "Студия"
        model.submit()
        let studio = model.page
        try check("Именованная страница", studio == 3 && model.grid.isEmpty && model.pageTitle(studio) == "Студия")
        model.showPage(0)
        model.drop(a, on: .page(studio))
        try check("Перенос на новую страницу с сохранением избранного",
                  model.page == studio && model.grid.first == a && model.favoriteIDs == [b])
        model.go(home)
        model.begin(.create(parent: home, items: [c, b]))
        model.draft = "🎮"
        model.decoration = FolderStyle(color: .sea, symbol: "🧩")
        model.submit()
        let box = model.selection!
        try check("Избранное независимо от положения в папках", model.layout.parent(of: b) == box && model.favoriteIDs == [b])
        model.query = "Sample 2"
        model.locate(b)
        try check("Переход из поиска к значку", model.group == box && model.selection == b && model.query.isEmpty)
        let final = model.layout
        model.preferences.desktop.locked = true
        model.pin(b)
        model.drop(b, on: .group(rare))
        model.move(b, into: home)
        model.begin(.rename(box))
        model.history(redo: false)
        try check("Блокировка не допускает правки", model.layout == final && model.editing == nil)
        model.preferences.desktop.locked = false
        let data = try final.backup()
        try check("Экспорт без путей программ", !String(decoding: data, as: UTF8.self).contains("/Applications/"))
        let otherMac = (1...73).map { app($0, prefix: "/Other/Applications") }
        let migrated = try Layout.restoring(data, apps: otherMac)
        try check("Восстановление на другом Mac по идентификатору", migrated.parent(of: otherMac[1].id) == box &&
                  migrated.styles?[box] == model.decoration && migrated.pages?[studio] == "Студия" &&
                  migrated.favorites == [otherMac[1].id] && migrated.parent(of: otherMac[72].id) == home)
        try check("Неверная копия не изменила раскладку", !model.restore(Data("{}".utf8)) && model.layout == final)
        try check("Импорт корректной копии", model.restore(try base.backup()) && model.layout == base)
        model.history(redo: false)
        try check("Отмена импорта", model.layout == final)
        try check("Все данные сохранились между запусками", try suiteStore.load(examples) == final)
        model.preferences.desktop.rows = 6
        model.preferences.desktop.columns = 10
        try check("Количество мест настраивается", model.pageSize == 60)
        model.preferences.desktop.icons = .invisible
        model.preferences.desktop.accent = .lime
        model.preferences.desktop.opacity = 0.8
        model.preferences.save(to: defaults)
        try check("Сохранение системных и визуальных параметров", Preferences(from: defaults) == model.preferences)
        try check("Защита системных сочетаний", !KeyBinding(code: 49, flags: 1).allowed &&
                  !KeyBinding(code: 49, flags: 5).allowed && !KeyBinding(code: 1, flags: 0, name: "S").allowed)
        try check("Нельзя перехватить ⌘Q и ⌘, для вызова Apsio", !KeyBinding(code: 12, flags: 1, name: "Q").allowed &&
                  !KeyBinding(code: 43, flags: 1, name: ",").allowed)
        let busy = KeyBinding(code: 40, flags: 6, name: "K")
        let available = KeyBinding(code: 8, flags: 7, name: "C")
        let beforeCheck = model.preferences.desktop.hotkey
        var checks: [Bool] = []
        model.applyShortcut = { key, activate in
            checks.append(activate)
            return key.matches(busy) ? .shortcutBusy : nil
        }
        model.chooseKey(busy)
        try check("Проверка при выключенной клавише сохранила старую", checks == [false] &&
                  model.keyIssue?.phrase == .shortcutBusy && model.keyIssue?.key == busy &&
                  model.preferences.desktop.hotkey == beforeCheck && !model.shortcutEnabled)
        model.chooseKey(available)
        try check("Свободное сочетание очищает ошибку", model.keyIssue == nil &&
                  model.preferences.desktop.hotkey == available && !model.shortcutEnabled)
        model.shortcutEnabled = true
        model.chooseKey(busy)
        try check("При конфликте включённая клавиша остаётся прежней", checks.last == true &&
                  model.shortcutEnabled && model.preferences.desktop.hotkey == available)
        model.chooseKey(KeyBinding(code: 49, flags: 1))
        try check("Системная комбинация не доходит до регистрации", checks.count == 3 &&
                  model.keyIssue?.phrase == .shortcutReserved)
        model.chooseKey(KeyBinding(code: 40, flags: 0, name: "K"))
        try check("Одиночная буква не считается занятой", model.keyIssue?.phrase == .badKey && checks.count == 3)
        try check("Совпадение учитывает физическую клавишу и модификаторы",
                  busy.matches(KeyBinding(code: 40, flags: 6, name: "Л")) &&
                  !busy.matches(KeyBinding(code: 40, flags: 7, name: "K")))
        try check("Лайм доступен во всех переводах", Accent.allCases.contains(.lime) &&
                  Strings(.ru).text(.lime) == "Лайм" && Strings(.en).text(.lime) == "Lime")
        let doc = folder.appendingPathComponent("Note.txt")
        try Data("Apsio".utf8).write(to: doc)
        var received: [URL] = []
        var chosen: String?
        model.openDocuments = { urls, app, done in
            received = urls
            chosen = app.id
            done(true)
        }
        try check("Нельзя передать приложение или внешний адрес вместо файла",
                  !model.documents([URL(string: "https://example.com")!], to: a) && !model.documents([examples[0].url], to: b))
        try check("Файл отправлен только выбранной программе", model.documents([doc], to: b) && received == [doc] && chosen == b)
        try await performanceTests(in: folder.appendingPathComponent("performance"))
        print("Core OK — \(total)")
    }
}

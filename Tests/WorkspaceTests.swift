import Foundation

@main @MainActor
struct WorkspaceTests {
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

    static func main() {
        do { try run() } catch {
            print("Workspace ERROR — \(error)")
            exit(1)
        }
    }

    static func run() throws {
        let suite = "local.projectresume.tests.workspace." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            AppDates.flush()
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        func app(_ name: String, _ bundle: String) -> Installed {
            Installed(url: URL(fileURLWithPath: "/Applications/\(name).app"), bundle: bundle, name: name)
        }
        let catalog = [app("Safari", "com.apple.Safari"), app("Terminal", "com.apple.Terminal"),
                       app("DropTerm", "local.dropterm"), app("Photoshop", "com.adobe.Photoshop"),
                       app("Mail", "com.apple.mail"), app("Finder", "com.apple.finder")] +
            (1...72).map { app("Example \($0)", "local.test.\($0)") }

        func store(_ name: String) -> Store { Store(directory: folder.appendingPathComponent(name)) }
        try preferences(defaults)
        try projection(catalog)
        try grid(store("grid"), catalog)
        try folderPanel(store("folders"), catalog)
        try aliases(store("aliases"), catalog)
        try profiles(store("profiles"), catalog)
        try actions(store("actions"), catalog)
        print("Workspace OK — \(total)")
    }

    static func preferences(_ defaults: UserDefaults) throws {
        var p = Preferences(from: defaults)
        try check("Старая раскладка не меняет внешний вид", p.labelStyle == .always && !p.popupFolders &&
                  !p.liquidGlass && p.optionEditing && p.resumeSeconds == 10)
        p.labelStyle = .smart
        p.popupFolders = true
        p.liquidGlass = true
        p.optionEditing = false
        p.resumeSeconds = 30
        p.save(to: defaults)
        try check("Переключатели сохраняются", Preferences(from: defaults) == p)
        p.showLabels = false
        try check("Отключение подписей важнее умного режима", p.labelStyle == .hidden)
        p.showLabels = true
        try check("Умный режим восстановлен", p.labelStyle == .smart)
        defaults.set(5000, forKey: "resumeSeconds")
        try check("Неподдерживаемый тайм-аут отброшен", Preferences(from: defaults).resumeSeconds == 10)
    }

    static func projection(_ catalog: [Installed]) throws {
        var layout = Layout.initial(catalog)
        let original = layout.contents[Layout.home]!
        let saved = [GridWidget(kind: .calendar, page: 0, row: 4, column: 8),
                     GridWidget(kind: .note, page: 0, row: 0, column: 0),
                     GridWidget(kind: .disk, page: 0, row: 0, column: 2),
                     GridWidget(kind: .calendar, page: 1, row: 0, column: 0)]
        for columns in 5...10 {
            for rows in 3...6 {
                let map = GridProjection(items: original, widgets: saved, columns: columns, rows: rows)
                let indices = map.items.indices.filter { !Layout.isGap(map.items[$0]) }
                try check("Раскладка \(columns)×\(rows) сохраняет все иконки и места виджетов без наложений",
                          map.occupied.count == 11 && Set(map.widgets.map(\.id)) == Set(saved.map(\.id)) &&
                          indices.map { map.items[$0] } == original &&
                          indices.compactMap(map.originalIndex) == Array(original.indices) &&
                          map.occupied.allSatisfy { map.originalIndex($0) == nil } &&
                          map.widgets.allSatisfy { map.fits($0, excluding: $0.id) })
            }
        }
        layout.gridWidgets = saved + [saved[0]]
        try rejects("Дубликат виджета не может затереть другой") { try layout.validate() }
        let calendars = [0, 2, 4].map { GridWidget(kind: .calendar, page: 0, row: 0, column: $0) }
        let caption = GridProjection(items: original, widgets: calendars, columns: 6, rows: 4, dividers: [1])
        try check("У разделителя останется место даже с тремя календарями", caption.occupied.count == 12 &&
                  caption.widgets.filter { $0.page == 0 && $0.row == 0 }.count == 2)
        layout.gridWidgets = saved
        layout.gridWidgets?[0].column = -1
        try rejects("Некорректная ячейка отклонена") { try layout.validate() }
        layout.gridWidgets = saved
        layout.gridWidgets?[1].note = String(repeating: "A", count: 281)
        try rejects("Слишком длинная заметка отклонена") { try layout.validate() }
    }

    static func grid(_ store: Store, _ catalog: [Installed]) throws {
        var preferences = Preferences()
        preferences.desktop.columns = 5
        preferences.desktop.rows = 3
        let s = Session(store: store, catalog: catalog, preferences: preferences) { _, done in done(true) }
        let initial = s.items
        s.beginGridNote(at: 0)
        s.draft = "Черновик"
        s.cancel()
        try check("После отмены добавления нет пустой заметки", s.items == initial && s.pageWidgets.isEmpty && !s.canUndo)
        s.beginGridNote(at: 0)
        s.draft = "Текст"
        s.submit()
        try check("Добавление и текст сохраняются вместе", s.pageWidgets.first?.note == "Текст")
        s.history(redo: false)
        try check("⌘Z возвращает раскладку до создания заметки", s.pageWidgets.isEmpty && !s.canUndo)
        guard let month = s.addGridWidget(.calendar, at: 0), let note = s.addGridWidget(.note, at: 2) else {
            throw Issue("Не удалось создать виджеты")
        }
        try check("Календарь и заметка заняли шесть ячеек", s.homeProjection?.occupied == Set([0, 1, 2, 3, 5, 6]))
        s.navigate(1)
        try check("При навигации выбрана первая программа", s.selection == initial[0])
        let prior = s.layout
        s.drop(initial[2], on: .slot(0))
        try check("Иконку нельзя бросить поверх календаря", s.layout == prior)
        try check("Виджеты не наезжают друг на друга", !s.moveGridWidget(note, to: 0, row: 0, column: 1) && s.layout == prior)
        s.drop(initial[1], on: .page(1))
        try check("Переход на страницу учитывает виджеты", s.page == 1 && s.grid.first == initial[1])
        s.history(redo: false)
        try check("Отмена сохраняет исходные места виджетов", s.layout == prior)
        try check("Перенос между страницами", s.moveGridWidget(month, to: 1, row: 0, column: 1) &&
                  s.pageWidgets.first?.id == month && s.items.filter { !Layout.isGap($0) } == initial)
        s.begin(.tileNote(note))
        s.draft = "Собрать демо"
        s.submit()
        let fromDisk = try store.readLayout()
        try check("Заметка сохранена и виртуальные места не попали в файл",
                  fromDisk.gridWidgets?.first { $0.id == note }?.note == "Собрать демо" &&
                  fromDisk.contents[Layout.home] == initial)
        let exported = try s.layout.backup()
        try check("Текст заметки остаётся локальным при экспорте", !String(decoding: exported, as: UTF8.self).contains("Собрать демо"))
        try check("Импорт собственной раскладки сохраняет текст", s.restore(exported) &&
                  s.layout.gridWidgets?.first { $0.id == note }?.note == "Собрать демо")
        s.preferences.elements.widgets = false
        try check("Скрытие виджетов полностью освобождает сетку", s.items == initial && s.pageWidgets.isEmpty)
        s.preferences.elements.widgets = true
        s.preferences.popularityDays = 7
        try check("Сортировка сохраняет координаты", s.homeProjection?.occupied == Set([2, 3, 16, 17, 21, 22]))
        s.preferences.popularityDays = 0
        s.removeGridWidget(month)
        s.removeGridWidget(note)
        try check("Удаление возвращает исходную сетку", s.items == initial && s.layout.gridWidgets == nil)
    }

    static func folderPanel(_ store: Store, _ catalog: [Installed]) throws {
        let s = Session(store: store, catalog: catalog) { _, done in done(true) }
        let items = s.items
        s.begin(.create(parent: Layout.home, items: Array(items.prefix(9))))
        s.draft = "Студия"
        s.submit()
        guard let folder = s.selection else { throw Issue("Не создана папка") }
        s.activate(folder)
        try check("Без настройки папка занимает окно", s.group == folder && !s.folderPanel)
        s.preferences.popupFolders = true
        try check("Девять иконок помещаются в карточку", s.folderPanel && s.columns == 3 && s.rows == 3)
        s.optionHeld = true
        let now = ContinuousClock.Instant.now
        s.rememberDismissal(at: now)
        s.reopen(at: now.advanced(by: .seconds(10)))
        try check("Возврат на границе тайм-аута не оставляет режим правки", s.folderPanel && !s.optionHeld)
        s.rememberDismissal(at: now)
        s.reopen(at: now.advanced(by: .seconds(11)))
        try check("После тайм-аута видна главная", s.atHome && s.page == 0)
        s.showPage(1)
        s.rememberDismissal(at: now)
        s.reopen(at: now.advanced(by: .seconds(3)))
        try check("Восстановлена та же страница", s.page == 1)
        s.preferences.resumeSeconds = 0
        s.rememberDismissal(at: now)
        s.reopen(at: now)
        try check("Возврат можно полностью отключить", s.page == 0)
        s.preferences.resumeSeconds = 30
        s.activate(folder)
        s.query = "safari"
        s.rememberDismissal(at: now)
        s.reopen(at: now)
        try check("Текст поиска не возобновляется", s.query.isEmpty && s.atHome)
        s.move(items[9], into: folder)
        s.activate(folder)
        try check("Десятая иконка открывает полную сетку", s.group == folder && !s.folderPanel && s.items.count == 10)
        s.hide = { s.rememberDismissal(at: now) }
        s.activate(items[0])
        s.reopen(at: now)
        try check("После запуска из папки открывается главная", s.atHome && s.selection == nil)
    }

    static func aliases(_ store: Store, _ catalog: [Installed]) throws {
        let s = Session(store: store, catalog: catalog) { _, done in done(true) }
        let collision = SearchIndex(catalog, aliases: [catalog[0].id: ["Terminal"]])
        let names = collision.results(for: "Terminal", folders: [], label: { $0 })
        try check("Точное имя приложения важнее чужого псевдонима", names.ids.prefix(2) == [catalog[1].id, catalog[0].id])
        for (term, app) in [("браузер", 0), ("консоль", 2), ("фотошоп", 3)] {
            s.query = term
            try check("Встроенный псевдоним \(term)", s.selection == catalog[app].id)
        }
        let id = catalog[1].id
        s.query = ""
        s.begin(.aliases(id))
        s.draft = "работа, shell desk, РАБОТА"
        s.submit()
        try check("Псевдонимы нормализованы", s.layout.aliases?[id] == ["работа", "shell desk"])
        s.query = "hf,jnf"
        try check("Псевдоним находится в другой раскладке", s.selection == id)
        s.query = ""
        var apps = catalog
        apps[1] = Installed(url: URL(fileURLWithPath: "/Elsewhere/Terminal.app"), bundle: catalog[1].bundle, name: "Terminal")
        let data = try s.layout.backup()
        var restored = try Layout.restoring(data, apps: apps)
        try check("Экспорт псевдонимов не раскрывает путь и восстанавливает привязку",
                  restored.aliases?[apps[1].id] == s.layout.aliases?[id] && restored.aliases?[id] == nil &&
                  !String(decoding: data, as: UTF8.self).contains("/Applications/"))
        try rejects("Ограничение длины псевдонима") { try restored.setAliases(String(repeating: "A", count: 51), for: apps[1].id) }
        try rejects("Псевдоним нельзя добавить несуществующей программе") { try restored.setAliases("alias", for: id) }
        s.begin(.aliases(id))
        s.draft = ""
        s.submit()
        s.query = "работа"
        try check("Удаление обновляет индекс сразу", s.layout.aliases == nil && !s.items.contains(id))
        s.query = ""
        s.history(redo: false)
        s.query = "работа"
        try check("Отмена возвращает ключи поиска", s.selection == id)
    }

    static func profiles(_ store: Store, _ catalog: [Installed]) throws {
        let s = Session(store: store, catalog: catalog) { _, done in done(true) }
        let first = s.items[0]
        s.pin(first)
        s.toggleWidget(.week)
        guard let tile = s.addGridWidget(.disk) else { throw Issue("Не создан диск") }
        let original = try Data(contentsOf: store.file)
        let home = try Data(contentsOf: store.homeFile)
        try check("До создания профиля реестр не нужен", !FileManager.default.fileExists(atPath: ProfileLibrary.file(store).path))
        try check("Создание рабочей копии", s.saveProfile("Работа") && s.favoriteIDs == [first] &&
                  s.layout.gridWidgets?.first?.id == tile && !s.canUndo && !s.canRedo)
        let work = s.profiles.selected
        try check("Дубликат имени отклонён", !s.saveProfile(" РАБОТА ") && s.profiles.selected == work)
        try check("Новая ссылка выключена", s.profiles.active.link == nil)
        s.enableProfileLink(true, for: work)
        guard let url = s.profiles.active.link else { throw Issue("Не создана ссылка") }
        s.pin(first)
        s.toggleWidget(.week)
        let workLayout = s.layout
        let workHome = s.homeState?.book
        try check("Создание чистого профиля", s.saveProfile("Дом", duplicate: false) && s.favoriteIDs.isEmpty &&
                  s.layout.gridWidgets == nil && !s.canUndo)
        let other = s.profiles.selected
        try check("Переименование не меняет идентификатор", s.saveProfile("Домашний", editing: other) &&
                  s.profiles.active.name == "Домашний" && s.profiles.selected == other)
        let cold = Session(store: store, catalog: catalog) { _, done in done(true) }
        try check("Выбор сохранён после перезапуска", cold.profiles.selected == other && cold.layout == s.layout)
        for link in [url.absoluteString + "?command=launch", url.absoluteString + "#tail",
                     "apsio://profile/\(work.uuidString)", "https://profile/\(url.lastPathComponent)"] {
            cold.activateProfileLink(URL(string: link)!)
        }
        try check("Посторонние URL и публичные ID не принимаются", cold.profiles.selected == other)
        cold.begin(.aliases(first))
        cold.activateProfileLink(url)
        try check("Редактор не прерван автоматизацией", cold.modal && cold.profiles.selected == other)
        cold.cancel()
        cold.applyDeferredProfile()
        try check("После закрытия редактора выбран рабочий профиль", cold.profiles.selected == work &&
                  cold.layout == workLayout && cold.homeState?.book == workHome && !cold.canUndo)
        cold.enableProfileLink(false, for: work)
        try check("Отзыв отключает ссылку", cold.profiles.resolve(url) == nil)
        cold.enableProfileLink(true, for: work)
        try check("Новая ссылка не возвращает доступ старой", cold.profiles.active.link != url && cold.profiles.resolve(url) == nil)
        try check("Возврат к основной раскладке", cold.selectProfile(LayoutProfile.primary) &&
                  cold.favoriteIDs == [first] && cold.layout.gridWidgets?.first?.id == tile)
        let current = try Data(contentsOf: store.file)
        let currentHome = try Data(contentsOf: store.homeFile)
        try check("Исходные файлы не переписаны", original == current && home == currentHome)
        let bad = ProfileLibrary.destination(work, root: store)
        try Data("invalid".utf8).write(to: bad.file)
        try check("Повреждённая копия не заменяет активную", !cold.selectProfile(work) &&
                  cold.profiles.selected == LayoutProfile.primary && cold.favoriteIDs == [first])
        try check("Последний рабочий выбор остался на диске", try ProfileLibrary.read(from: store).selected == LayoutProfile.primary)
        try Data("invalid".utf8).write(to: ProfileLibrary.file(store))
        let recovery = Session(store: store, catalog: catalog) { _, done in done(true) }
        try check("Сбой реестра запрещает перезапись, основная сетка доступна", recovery.profilesLocked &&
                  recovery.profiles.selected == LayoutProfile.primary && !recovery.saveProfile("Тест") &&
                  recovery.favoriteIDs == [first])
    }

    static func actions(_ store: Store, _ catalog: [Installed]) throws {
        var opened = [String]()
        let s = Session(store: store, catalog: catalog) { app, done in opened.append(app.id); done(true) }
        var dispatched = [AppAction]()
        s.runAction = { action, _, done in
            dispatched.append(action)
            done(true)
        }
        s.perform(.privateWindow, on: catalog[0].id)
        try check("Приватное окно требует явного разрешения", dispatched.isEmpty && s.notice?.key == .accessRequired)
        s.quickAccess = { true }
        s.perform(.privateWindow, on: catalog[2].id)
        try check("Неизвестный обработчик не запускается", dispatched.isEmpty && opened.isEmpty)
        s.perform(.privateWindow, on: catalog[0].id)
        s.perform(.terminalSession, on: catalog[1].id)
        s.perform(.newMessage, on: catalog[4].id)
        s.perform(.homeDirectory, on: catalog[5].id)
        try check("Команды адресованы подходящим приложениям", dispatched == [.privateWindow, .terminalSession, .newMessage, .homeDirectory] && opened.isEmpty)
        let browser = "com.apple.Safari"
        try check("Команда приватного окна требует и подписи, и сочетания",
                  AppAction.isPrivateCommand("Новое частное окно", key: "n", modifiers: 1, bundle: browser) &&
                  AppAction.isPrivateCommand("New private window", key: "P", modifiers: 1, bundle: "org.mozilla.firefox") &&
                  !AppAction.isPrivateCommand("New window", key: "N", modifiers: 1, bundle: browser) &&
                  !AppAction.isPrivateCommand("Private", key: "N", modifiers: 0, bundle: browser))
        let documents = ["One.txt", "Two.txt"].map { store.directory.appendingPathComponent($0) }
        var delivered = [[URL]]()
        s.openDocuments = { urls, app, done in
            if app.id == catalog[2].id { delivered.append(urls) }
            done(true)
            done(false)
        }
        try check("Приложения и сетевые ссылки исключены из сброса файлов",
                  !s.documents(documents + [catalog[0].url], to: catalog[2].id) &&
                  !s.documents([URL(string: "https://example.com")!], to: catalog[2].id) && delivered.isEmpty)
        try check("Пакет файлов открывается одной командой без второго запуска",
                  s.documents(documents, to: catalog[2].id) && delivered == [documents] && opened.isEmpty && s.notice == nil)
    }
}

import Foundation
import os

extension CoreTests {
    static func launcherFeatures(in directory: URL) async throws {
        let store = Store(directory: directory)
        func app(_ name: String, _ ru: String? = nil, root: String = "/Applications") -> Installed {
            Installed(url: URL(fileURLWithPath: "\(root)/\(name).app"), bundle: "mock.\(name)",
                      name: name, names: ["en": name, "ru": ru ?? name], lastUsed: Date())
        }
        let safari = app("Safari"), notes = app("Notes", "Заметки"), finder = app("Finder")
        let terminal = app("Terminal", "Терминал"), mail = app("Mail", "Почта"), music = app("Music", "Музыка")
        let catalog = [safari, notes, finder, terminal, mail, music]
        var prefs = Preferences()
        prefs.language = .ru
        var opened = [String]()
        var success = true
        let s = Session(store: store, catalog: catalog, preferences: prefs) { app, done in
            opened.append(app.id)
            done(success)
        }
        let grid = s.items
        let file = try Data(contentsOf: store.file)
        try check("Системная дата не добавляет приложение в недавние", s.lastOpenedIDs.isEmpty)
        for (input, output, app) in [("ыфа", "saf", safari), ("ЫФАФКШ", "safari", safari),
                                     ("pfv", "зам", notes), ("еук", "ter", terminal), ("аш", "fi", finder)] {
            s.query = input
            try check("Поиск по клавишам \(input) → \(output)", s.query == input && s.selection == app.id &&
                      s.keyboardMatch(for: s.selection)?.text == output)
            try check("Выбор приложения в редакторе по \(input)", s.boardApps(matching: input).first?.id == app.id)
        }
        try check("Поиск ничего не запускает", opened.isEmpty && s.lastOpenedIDs.isEmpty)
        let idx = SearchIndex(catalog)
        let ids = idx.results(for: "аш", folders: ["Домашние", "АШ", "Ашрам"], label: { $0 })
        try check("Точное имя, префикс, исправленный префикс, часть слова",
                  ids.ids == ["АШ", "Ашрам", finder.id, "Домашние"] && ids.corrected == [finder.id])
        let matches = idx.results(for: "ыфа", folders: ["Safari downloads"], label: { $0 },
                                  websites: [.init(id: "site", title: "Web", host: "safari.example")])
        try check("Вторая раскладка ищет также папки и сайты",
                  matches.ids == [safari.id, "Safari downloads", "site"] && matches.corrected == Set(matches.ids))
        let folder = idx.results(for: "rjl", folders: ["Код"], label: { $0 })
        try check("Английские клавиши для русской папки", folder.ids == ["Код"])
        let people = idx.results(for: "k.lb", folders: ["Люди"], label: { $0 })
        try check("Точка внутри слова соответствует ю", people.ids == ["Люди"] && people.corrected == ["Люди"])
        let website = idx.results(for: "example.org", folders: [], label: { $0 },
                                  websites: [.init(id: "site", title: "Website", host: "example.org")])
        let bundle = idx.results(for: "mock.mail", folders: [], label: { $0 })
        try check("Домен и идентификатор приложения остаются буквальными",
                  website.ids == ["site"] && website.alternate == nil &&
                  bundle.ids == [mail.id] && bundle.alternate == nil)
        for text in ["ы", "тest", "https://example.org", "01", "üö"] {
            try check("Без подстановки для \(text)", SearchIndex.Alternate(text) == nil)
        }
        s.query = "safari"
        try check("Точный запрос без подсказки", s.selection == safari.id && s.keyboardMatch(for: safari.id) == nil)
        s.query = "ыфа"
        s.locate(safari.id)
        try check("Переход из исправленного поиска сохраняет сетку", s.atHome && s.selection == safari.id &&
                  s.items == grid && s.keyboardMatch(for: safari.id) == nil)
        s.preferences.language = .en
        s.query = "pfv"
        try check("Раскладка не зависит от языка интерфейса", s.selection == notes.id)
        s.query = ""
        for a in [safari, notes, terminal, music, mail, notes] { s.activate(a.id) }
        let last = [notes.id, mail.id, music.id, terminal.id]
        try check("Четыре последних приложения в порядке запуска, без повторов", s.lastOpenedIDs == last)
        try check("Ручной порядок сохранён, «Новые» независимы", s.items == grid && s.recentIDs.isEmpty &&
                  !s.homeSorted && s.launchCount(notes.id) == 0 && (try Data(contentsOf: store.file)) == file)
        success = false
        s.activate(finder.id)
        try check("Неудачный запуск не меняет недавние", s.lastOpenedIDs == last)
        s.pin(mail.id)
        try check("Закрепление убирает повтор", s.lastOpenedIDs == [notes.id, music.id, terminal.id, safari.id])
        s.begin(.create(parent: Layout.home, items: [music.id]))
        s.draft = "Скрытые"
        s.submit()
        guard let group = s.selection else { throw Issue("Тестовая папка") }
        s.move(group, into: Layout.rare)
        try check("«Редко» исключает и вложенные приложения", s.lastOpenedIDs == [notes.id, terminal.id, safari.id])
        let saved = try Data(contentsOf: store.file)
        let suite = "local.projectresume.recents.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        try check("Новый параметр включён по умолчанию", Preferences(from: defaults).showRecents)
        s.preferences.showRecents = false
        s.preferences.save(to: defaults)
        let cold = Session(store: store, catalog: catalog, preferences: Preferences(from: defaults)) { _, done in done(true) }
        try check("Переключатель переживает перезапуск", !cold.preferences.showRecents &&
                  s.lastOpenedIDs.isEmpty && cold.lastOpenedIDs.isEmpty)
        cold.preferences.showRecents = true
        try check("При включении восстанавливается список, сохранены папки и избранное",
                  cold.lastOpenedIDs == [notes.id, terminal.id, safari.id] && cold.favoriteIDs == [mail.id] &&
                  (try Data(contentsOf: store.file)) == saved)
        cold.load(catalog.filter { $0.id != safari.id })
        try check("Удаление убирает недоступный значок", cold.lastOpenedIDs == [notes.id, terminal.id])
        let duplicate = app("Notes", "Заметки", root: "/Other")
        cold.load(catalog + [duplicate])
        try check("Две копии не подменяют запущенную", cold.lastOpenedIDs.first == notes.id &&
                  !cold.lastOpenedIDs.contains(duplicate.id))
        cold.activate(duplicate.id)
        try check("Две копии дают один ярлык последнего запуска", cold.lastOpenedIDs.first == duplicate.id &&
                  !cold.lastOpenedIDs.contains(notes.id))
        cold.load(catalog)
        try check("При удалении запущенной копии подмена запрещена", !cold.lastOpenedIDs.contains(notes.id))
        try quickStripTests(in: directory.appendingPathComponent("quick-strip"))
        try favoriteDropTests(in: directory.appendingPathComponent("favorite-drops"), apps: catalog)
        try await diskTests(in: directory.appendingPathComponent("disks"), apps: catalog)
    }

    private static func favoriteDropTests(in directory: URL, apps: [Installed]) throws {
        let store = Store(directory: directory)
        var launches = 0
        let s = Session(store: store, catalog: apps) { _, done in launches += 1; done(true) }
        let grid = s.items
        let a = grid[0], b = grid[1], c = grid[2]
        let initial = s.layout
        s.drop(a, on: .favorites)
        try check("Перенос в избранное копирует ссылку, сохраняя исходные места",
                  s.favoriteIDs == [a] && s.layout.contents == initial.contents && s.items == grid)
        s.drop(a, on: .favorites)
        try check("Повторный перенос не снимает закрепление", s.favoriteIDs == [a])
        s.history(redo: false)
        try check("Повторный перенос не создал лишний шаг отмены", s.layout == initial && !s.canUndo)
        s.history(redo: true)
        for id in [c, a, b] { s.mark(id) }
        s.drop(c, on: .favorites)
        try check("Добавляется вся подборка в порядке сетки без дублей",
                  s.favoriteIDs == [a, b, c] && s.marked.isEmpty && s.layout.contents == initial.contents)
        let restored = Session(store: store, catalog: apps.reversed()) { _, _ in }
        try check("Порядок избранного сохранён при перезапуске", restored.favoriteIDs == [a, b, c])
        s.history(redo: false)
        try check("Подборка отменяется целиком", s.favoriteIDs == [a])
        s.begin(.create(parent: Layout.home, items: [b]))
        s.draft = "Test"
        s.submit()
        guard let folder = s.parent(of: b), folder != Layout.home else { throw Issue("Нет папки") }
        s.drop(folder, on: .favorites)
        s.drop("app:/missing.app", on: .favorites)
        try check("Папки и отсутствующие приложения не закрепляются", s.favoriteIDs == [a])
        s.go(folder)
        s.drop(b, on: .favorites)
        try check("Закрепление из папки не вынимает приложение",
                  s.favoriteIDs == [a, b] && s.parent(of: b) == folder && s.group == folder)
        s.preferences.desktop.locked = true
        s.drop(c, on: .favorites)
        try check("Блокировка защищает от обоих видов переноса",
                  !s.addFavoriteApplications([s.apps[c]!.url]) && s.favoriteIDs == [a, b])
        s.preferences.desktop.locked = false
        s.go(Session.all)
        s.query = s.label(c)
        let query = s.query
        let selected = s.selection
        s.drop(c, on: .favorites)
        try check("Закрепление из поиска сохраняет запрос и выбор",
                  s.query == query && selected == c && s.selection == c && s.favoriteIDs == [a, b, c])
        s.go(Layout.home)
        s.preferences.popularityDays = 7
        s.drop(grid[3], on: .favorites)
        try check("Сортировка по частоте не мешает закрепить приложение",
                  s.favoriteIDs.last == grid[3] && s.homeSorted)
        let file = URL(fileURLWithPath: "/tmp/example.txt")
        let unknown = URL(fileURLWithPath: "/tmp/missing.app")
        let known = s.apps[grid[4]]!.url
        try check("Смешанный набор файлов и неизвестная программа не изменяют избранное",
                  !s.addFavoriteApplications([known, file]) && !s.addFavoriteApplications([known, unknown]) &&
                  !s.addFavoriteApplications([URL(string: "https://example.org/Mail.app")!]) && s.favoriteIDs.count == 4)
        try check("Одна и та же ссылка из Finder закрепляется один раз",
                  s.addFavoriteApplications([known, known]) && s.favoriteIDs.count == 5 && s.favoriteIDs.last == grid[4])
        try check("Перенос не создаёт запусков или статистику",
                  launches == 0 && s.lastOpenedIDs.isEmpty && grid.allSatisfy { s.launchCount($0) == 0 })
    }

    private static func quickStripTests(in directory: URL) throws {
        let store = Store(directory: directory)
        func system(_ name: String, _ bundle: String, root: String = "/System/Applications") -> Installed {
            Installed(url: URL(fileURLWithPath: "\(root)/\(name).app"), bundle: "com.apple." + bundle, name: name)
        }
        let safari = system("Safari", "Safari", root: "/Applications")
        let notes = system("Notes", "Notes"), calendar = system("Calendar", "iCal")
        let calculator = system("Calculator", "calculator"), maps = system("Maps", "Maps")
        let music = system("Music", "Music"), other = system("Clock", "clock")
        let apps = [other, maps, calculator, calendar, music, safari, notes]
        var success = false
        var launches = [String]()
        var prefs = Preferences()
        prefs.popularityDays = 7
        prefs.hideHomeExtras = true
        let s = Session(store: store, catalog: apps, preferences: prefs) { app, done in
            launches.append(app.id)
            done(success)
        }
        let first = [safari.id, notes.id, calendar.id, calculator.id]
        try check("Первые подсказки не создают историю или статистику",
                  s.starterIDs == first && s.lastOpenedIDs.isEmpty && first.allSatisfy { s.launchCount($0) == 0 })
        s.editBoard(.favorite)
        s.boardDraft?.name = "ыфа"
        s.saveBoardEditor()
        try check("Выбор избранного работает при скрытых группах, не создавая доску или запуск",
                  launches.isEmpty && !s.hasHomeContent && s.favoriteIDs == [safari.id] &&
                  s.starterIDs == [notes.id, calendar.id, calculator.id, music.id])
        s.editBoard(.favorite)
        s.saveBoardEditor(app: safari)
        try check("Устаревший выбор не снимает звёздочку", s.favoriteIDs == [safari.id] && s.boardDraft?.problem == .noResults)
        s.cancelBoardEditor()
        s.preferences.desktop.locked = true
        s.editBoard(.favorite)
        try check("Блокировка защищает избранное", s.boardDraft == nil)
        s.preferences.desktop.locked = false
        s.history(redo: false)
        s.activate(notes.id)
        try check("Отмена закрепления и неудачное открытие сохраняют подсказки",
                  s.starterIDs == first && s.lastOpenedIDs.isEmpty && s.launchCount(notes.id) == 0)
        success = true
        s.activate(notes.id)
        s.activate(other.id)
        s.activate(notes.id)
        try check("Недавние и подсказки занимают четыре места без дублей",
                  s.lastOpenedIDs == [notes.id, other.id] && s.starterIDs == [safari.id, calendar.id] &&
                  s.launchCount(notes.id) == 2 && s.launchCount(safari.id) == 0)
        s.preferences.language = .de
        let cold = Session(store: store, catalog: apps.reversed(), preferences: s.preferences) { _, done in done(true) }
        try check("Язык и перезапуск не меняют реальные открытия и подсказки",
                  cold.lastOpenedIDs == s.lastOpenedIDs && cold.starterIDs == s.starterIDs)
        cold.preferences.showRecents = false
        try check("Настройка выключает обе части недавних", cold.starterIDs.isEmpty && cold.lastOpenedIDs.isEmpty)
        cold.preferences.showRecents = true
        cold.preferences.popularityDays = 0
        cold.begin(.create(parent: Layout.home, items: [safari.id]))
        cold.draft = "Скрытые"
        cold.submit()
        guard let folder = cold.selection else { throw Issue("Нет тестовой папки") }
        cold.move(folder, into: Layout.rare)
        try check("Подсказки исключают вложенные значки из «Редко»",
                  cold.starterIDs == [calendar.id, calculator.id])
        cold.load(apps + [system("Calendar", "iCal", root: "/Other")])
        try check("Неоднозначные копии исключены из подсказок", cold.starterIDs == [calculator.id, music.id])
        cold.load([notes, other, system("Music", "Music", root: "/Other")])
        try check("Нет подстановки посторонних приложений или копий из других папок",
                  cold.starterIDs.isEmpty && cold.lastOpenedIDs == [notes.id, other.id])
        cold.load(apps)
        cold.activate(music.id)
        cold.activate(calendar.id)
        try check("Четыре запуска полностью заменяют подсказки",
                  cold.starterIDs.isEmpty && cold.lastOpenedIDs == [calendar.id, music.id, notes.id, other.id])
    }

    private static func diskTests(in directory: URL, apps: [Installed]) async throws {
        let store = Store(directory: directory)
        let s = Session(store: store, catalog: apps) { _, _ in }
        let saved = try Data(contentsOf: store.file)
        try check("Диски по умолчанию скрыты", !s.hasHomeContent && BoardPage().widgets == [.clock, .week, .note])
        s.toggleWidget(.disks)
        guard let page = s.homePage else { throw Issue("Нет Главной") }
        s.chooseDisk("startup", on: page.id)
        s.toggleWidget(.clock)
        s.nudgeBoard(1, widget: .disks)
        let cold = try store.loadBoards(home: true)
        try check("Восстановлены порядок виджетов и выбор диска",
                  cold.pages[0].widgets == [.clock, .disks] && cold.pages[0].preferredDisk == "startup")
        s.history(redo: false)
        try check("Отмена возвращает позицию диска", s.homePage?.widgets == [.disks, .clock])
        s.preferences.desktop.locked = true
        s.chooseDisk("blocked", on: page.id)
        s.toggleWidget(.disks)
        try check("Блокировка защищает настройки виджета", s.homePage?.preferredDisk == "startup" &&
                  s.homePage?.widgets == [.disks, .clock])
        s.preferences.desktop.locked = false
        s.preferences.showBoards = true
        s.toggleWidget(.disks)
        let board = try store.loadBoards()
        try check("Доска независима от Главной", board.pages[0].widgets == [.clock, .week, .note, .disks] &&
                  board.pages[0].preferredDisk == nil && (try Data(contentsOf: store.file)) == saved)
        struct Legacy: Decodable {
            struct Page: Decodable { let widgets: [String] }
            let pages: [Page]
        }
        let data = try Data(contentsOf: store.boardsFile)
        let legacy = try JSONDecoder().decode(Legacy.self, from: data)
        try check("Старая версия видит только знакомые карточки", legacy.pages[0].widgets == ["clock", "week", "note"])
        let future = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"week\"", with: "\"future\"")
        var forward = try JSONDecoder().decode(BoardBook.self, from: Data(future.utf8))
        try forward.validate()
        forward.pages[0].widgets.removeAll { $0 == .clock }
        let extra = try JSONDecoder().decode(Legacy.self, from: JSONEncoder().encode(forward))
        try check("Неизвестный виджет скрыт и сохранён после правки", extra.pages[0].widgets.contains("future") &&
                  forward.pages[0].widgets == [.note, .disks])
        let root = DiskVolume(id: "startup", url: URL(fileURLWithPath: "/"), mountToken: 1, name: "Mac",
                              available: 20, total: 100, external: false, removable: true)
        func drive(_ token: UInt64) -> DiskVolume {
            DiskVolume(id: "usb", url: URL(fileURLWithPath: "/Volumes/Example"), mountToken: token,
                       name: "Example", available: nil, total: 0, external: true, removable: true)
        }
        let usb = drive(2)
        try check("Автовыбор внешнего, ручной выбор внутреннего",
                  DiskVolume.selected(in: [root, usb], preference: nil) == usb &&
                  DiskVolume.selected(in: [root, usb], preference: root.id) == root)
        try check("Отключённый том не заменяется другим", DiskVolume.selected(in: [root], preference: usb.id) == nil)
        try check("Ёмкость, отсутствующие данные и флаг извлечения",
                  root.fractionFree == 0.2 && usb.fractionFree == nil && !root.canEject && usb.canEject)
        let unmounted = OSAllocatedUnfairLock(initialState: [URL]())
        let service = DiskService(list: { [root, usb] }, unmount: { url in unmounted.withLock { $0.append(url) } })
        for blocked in [root, drive(3)] {
            do { try await service.eject(blocked); throw Issue("Недопустимое извлечение") }
            catch let failure as Issue where failure.key == .diskUnavailable {}
        }
        try check("Системный и сменившийся носители защищены", unmounted.withLock { $0.isEmpty })
        try await service.eject(usb)
        try check("Только выбранный внешний том передан имитации извлечения", unmounted.withLock { $0 == [usb.url] })
        let busy = DiskService(list: { [usb] }, unmount: { _ in throw Issue("busy") })
        do { try await busy.eject(usb); throw Issue("Занятый том") }
        catch let failure as Issue where failure.key == .diskEjectFailed {
            try check("Занятый диск сообщает об ошибке без принудительного извлечения", true)
        }
        let startup = DiskVolume.mounted().first { $0.id == "startup" }
        try check("macOS возвращает ёмкость загрузочного тома", startup?.fractionFree != nil && startup?.canEject == false)
    }
}

import Foundation
import os

extension CoreTests {
    private static func checkSearchFrequency(in directory: URL) async throws {
        func fixture(_ name: String, _ uses: Int = 0) -> Installed {
            var app = Installed(url: directory.appendingPathComponent(name + ".app"),
                                bundle: "mock.\(name)", name: name)
            app.useCount = uses
            return app
        }
        let tea = fixture("MattCha", 3), chat = fixture("Mattermost", 42)
        let exact = fixture("Mat"), alias = fixture("Chat"), substring = fixture("Format", 500)
        let matches = SearchIndex([tea, chat, exact, alias, substring], aliases: [alias.id: ["mat"]])
        let result = matches.results(for: "MaT", folders: ["Materials"], label: { $0 },
                                     websites: [.init(id: "site", title: "Math", host: "example.org")])
        try check("Частота меняет порядок только внутри одного уровня совпадений",
                  result.ids == [exact.id, alias.id, chat.id, tea.id, "Materials", "site", substring.id])
        let store = Store(directory: directory)
        var prefs = Preferences()
        prefs.language = .en
        prefs.showRecents = false
        var succeeded = false
        var requests: [String] = []
        let empty = [fixture("MattCha"), fixture("Mattermost")]
        let s = Session(store: store, catalog: empty, preferences: prefs) { item, done in
            requests.append(item.id)
            done(succeeded)
        }
        let original = try Data(contentsOf: store.file)
        let home = s.items
        s.query = "mat"
        let index = s.appIndex
        try check("При равной частоте сохраняется порядок каталога", s.items == [tea.id, chat.id])
        s.activate(chat.id)
        s.query = "ma"
        try check("Отказ запуска не повышает результат", s.selection == tea.id)
        succeeded = true
        s.activate(chat.id)
        s.query = "mat"
        try check("Успешное открытие учитывается и без Spotlight в ручном режиме",
                  s.items == [chat.id, tea.id] && s.selection == chat.id && s.launchCount(chat.id) == 0 &&
                  s.lastOpenedIDs.isEmpty && index === s.appIndex)
        s.query = ""
        try check("Частота поиска не меняет порядок Главной", s.items == home && !s.homeSorted &&
                  (try Data(contentsOf: store.file)) == original)

        let warm = Session(store: store, catalog: empty, preferences: prefs,
                           previewLayout: try store.readLayout()) { item, done in
            requests.append(item.id)
            done(true)
        }
        warm.query = " Mat "
        let warmIndex = warm.appIndex
        try check("Счётчик поиска из памяти не попадает в хранилище", warm.selection == tea.id)
        warm.rescan = { [tea, chat] in [tea, chat] }
        warm.refreshIfNeeded(now: .distantFuture)
        await warm.scanTask?.value
        try check("После проверки кэша Mat выделяет Mattermost без перестроения ключей",
                  warm.items == [chat.id, tea.id] && warm.selection == chat.id && warmIndex === warm.appIndex)
        try check("В выборе приложений для группы действует тот же порядок",
                  warm.boardApps(matching: "Mat").map(\.id) == [chat.id, tea.id])
        warm.query = "ьфе"
        try check("Исправление раскладки учитывает частоту и сохраняет подсказку",
                  warm.selection == chat.id && warm.keyboardMatch(for: chat.id)?.text == "mat")
        warm.query = "mat"
        warm.navigate(1)
        let frequentTea = fixture("MattCha", 80)
        warm.rescan = { [frequentTea, chat] in [frequentTea, chat] }
        warm.refreshIfNeeded(now: .distantFuture)
        await warm.scanTask?.value
        try check("Фоновый пересчёт не перехватывает выбор стрелками",
                  warm.selection == tea.id && warm.items == [chat.id, tea.id])
        warm.query = "matt"
        try check("Следующий запрос видит новую частоту даже при обратном порядке",
                  warm.selection == tea.id && warm.items == [tea.id, chat.id] && warmIndex === warm.appIndex)
        warm.query = "Mattermost"
        warm.activate(warm.selection)
        try check("Точный запрос открывает только нужное приложение", requests == [chat.id, chat.id, chat.id])

        var dates = AppDates(store: store)
        dates.opened(chat, at: Date(), count: true)
        prefs.popularityDays = 7
        let ranked = Session(store: store, catalog: empty, preferences: prefs) { _, _ in }
        ranked.query = "mat"
        try check("Если системных данных нет, доступна сохранённая частота Главной",
                  ranked.selection == chat.id)
        ranked.preferences.popularityDays = 0
        ranked.query = "matt"
        try check("Ручной режим не использует отключённый счётчик Главной",
                  ranked.selection == tea.id)
    }

    static func launcherFeatures(in directory: URL) async throws {
        try await checkSearchFrequency(in: directory.appendingPathComponent("search-frequency"))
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
        try folderWidgetTests(in: directory.appendingPathComponent("folder-widget"), apps: catalog)
        try rowDividerTests(in: directory.appendingPathComponent("row-dividers"),
                            apps: (0..<51).map { app("Example \($0)") })
        try calendarMonthTests()
        try await agendaTests()
        try folderNavigationTests(in: directory.appendingPathComponent("folder-navigation"))
        try await diskTests(in: directory.appendingPathComponent("disks"), apps: catalog)
    }

    private static func rowDividerTests(in directory: URL, apps: [Installed]) throws {
        let store = Store(directory: directory)
        var prefs = Preferences()
        prefs.desktop.rows = 3
        prefs.desktop.columns = 8
        let s = Session(store: store, catalog: apps, preferences: prefs) { _, _ in }
        let original = s.layout, grid = s.grid
        try check("Ряды для подписи отражают заполнение сетки", s.dividerRows == 0..<3 && s.pageCount == 3)
        s.editDivider(above: 1)
        s.draft = "   "
        s.submit()
        try check("Пустая подпись не меняет сетку и оставляет редактор", s.editing != nil &&
                  s.notice?.key == .dividerNeedsName && s.layout == original)
        s.draft = "  Игры  "
        s.submit()
        try check("Разделитель не занимает ячейку и не переставляет программы", s.editing == nil &&
                  s.pageDividers == [1: "Игры"] && s.layout.contents == original.contents &&
                  s.pageCount == 3 && s.grid == grid)
        s.editDivider()
        s.draft = "Работа"
        s.submit()
        s.editDivider(above: 1)
        try check("Ранее заданная подпись подставляется при редактировании",
                  s.draft == "Игры" && s.dividerRow == 1 && s.pageDividers[0] == "Работа")
        s.dividerRow = 0
        s.submit()
        try check("Нельзя случайно затереть другой разделитель", s.editing != nil &&
                  s.pageDividers == [0: "Работа", 1: "Игры"])
        s.dividerRow = 2
        s.draft = "Отдых"
        s.submit()
        try check("Переименование и перенос изменяют одну подпись", s.pageDividers == [0: "Работа", 2: "Отдых"])
        s.removeDivider(2)
        try check("Убирается только выбранная подпись", s.pageDividers == [0: "Работа"] && s.grid == grid)
        s.history(redo: false)
        try check("Отмена возвращает разделитель", s.pageDividers[2] == "Отдых")
        s.history(redo: true)
        try check("Повтор убирает разделитель", s.pageDividers[2] == nil)
        s.query = "Example"
        s.editDivider(above: 0)
        s.removeDivider(0)
        try check("Поиск не показывает и не редактирует разделители", s.pageDividers.isEmpty && !s.modal)
        s.query = ""
        s.preferences.popularityDays = 7
        s.editDivider()
        s.removeDivider(0)
        try check("Сортировка скрывает разделители до возврата в ручной режим", s.pageDividers.isEmpty && !s.modal)
        s.preferences.popularityDays = 0
        s.preferences.desktop.locked = true
        s.editDivider(above: 1)
        s.removeDivider(0)
        try check("Блокировка оставляет подписи на экране и запрещает правки", !s.modal && s.pageDividers == [0: "Работа"])
        s.preferences.desktop.locked = false
        s.showPage(2)
        s.editDivider(above: 1)
        try check("На последней странице можно подписать только занятую строку",
                  s.pageDividers.isEmpty && !s.modal && s.dividerRows == 6..<7)
        s.editDivider(above: 0)
        s.draft = "Разное"
        s.submit()
        let cold = Session(store: store, catalog: apps, preferences: prefs) { _, _ in }
        try check("После перезапуска на первой странице только её подпись", cold.pageDividers == [0: "Работа"])
        cold.showPage(2)
        try check("Разделитель на последней странице не потерян", cold.pageDividers == [0: "Разное"])
        let restored = try Layout.restoring(s.layout.backup(), apps: apps)
        try check("Экспорт и восстановление сохраняют подписи и все приложения", restored == s.layout)
        cold.preferences.desktop.rows = 4
        cold.showPage(1)
        try check("При изменении высоты сетки подпись остаётся над тем же рядом", cold.pageDividers == [2: "Разное"])
        s.showPage(0)
        s.begin(.create(parent: Layout.home, items: Array(grid.prefix(3))))
        s.draft = "Папка"
        s.submit()
        guard let folder = s.selection else { throw Issue("Нет созданной папки") }
        s.go(folder)
        s.editDivider(above: 0)
        s.draft = "Мои игры"
        s.submit()
        try check("Папка хранит отдельные подписи", s.pageDividers == [0: "Мои игры"] &&
                  s.layout.rowTitles?[Layout.home]?[0] == "Работа")
        s.begin(.dissolve(folder))
        s.submit()
        try s.layout.validate()
        try check("Роспуск папки удаляет только её подписи", s.layout.rowTitles?[folder] == nil &&
                  s.layout.rowTitles?[Layout.home]?[0] == "Работа")
        var sample = original
        try sample.setDivider(String(repeating: "A", count: 51), in: Layout.home, above: 1)
        try check("Подпись ограничена 50 символами", sample.rowTitles?[Layout.home]?[1]?.count == 50)
        try sample.setDivider(nil, in: Layout.home, above: 1)
        try check("Удаление последней подписи восстанавливает исходное состояние", sample == original)
        for (group, row, name) in [("unknown", 0, "x"), (Layout.home, -1, "x"), (Layout.home, 0, "a\nb")] {
            var invalid = try JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as! [String: Any]
            invalid["rowTitles"] = [group: [String(row): name]]
            let data = try JSONSerialization.data(withJSONObject: invalid)
            try check("Проверка отклоняет неверную подпись в импортированной раскладке",
                      (try? Layout.restoring(data, apps: apps)) == nil)
        }
    }

    private static func calendarMonthTests() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich")!
        func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
        }
        let today = date(2024, 3, 31)
        func grid(_ value: Date, language: String = "ru") throws -> CalendarMonth {
            guard let month = CalendarMonth(containing: value, today: today,
                                            locale: Locale(identifier: language), calendar: calendar) else {
                throw Issue("Не построен месяц")
            }
            return month
        }
        let march = try grid(today)
        try check("31 марта выделено один раз и стоит в воскресенье",
                  march.title == "Март 2024" && march.weekdays.first?.lowercased() == "пн" &&
                  march.days.filter(\.today).map(\.number) == [31] && march.days.last?.today == true)
        let february = try grid(march.shifted(by: -1)!)
        try check("Шаг от 31 числа не пропускает високосный февраль",
                  february.days.filter(\.inMonth).count == 29 && february.days.allSatisfy { !$0.today } &&
                  february.shifted(by: 1) == march.start)
        let april = try grid(march.shifted(by: 1)!, language: "en")
        try check("После смены времени и языка остаётся верный первый день недели",
                  april.title == "April 2024" && april.weekdays.first == "Mon" &&
                  april.days.first?.number == 1 && april.shifted(by: -1) == march.start)
        let january = try grid(date(2027, 1, 1))
        let december = try grid(january.shifted(by: -1)!)
        try check("Стрелки работают через границу года", december.title == "Декабрь 2026" &&
                  december.shifted(by: 1) == january.start && january.days.first?.number == 28)
        try check("Показываются месяцы из четырёх, пяти и шести недель",
                  try grid(date(2021, 2, 1)).rows == 4 && december.rows == 5 && grid(date(2026, 8, 1)).rows == 6)
        calendar.firstWeekday = 1
        let sunday = try grid(today, language: "de")
        try check("Воскресенье первым учитывается независимо от языка Apsio",
                  sunday.weekdays.first == "So" && sunday.days[35].today && sunday.days.last?.number == 6)
        var valid = true
        for first in 1...7 {
            calendar.firstWeekday = first
            for offset in -24...24 {
                let value = try grid(march.shifted(by: offset)!, language: "es")
                let visible = value.days.filter(\.inMonth)
                let length = calendar.range(of: .day, in: .month, for: value.start)!.count
                let leading = (calendar.component(.weekday, from: value.start) - first + 7) % 7
                valid = valid && visible.map(\.number) == Array(1...length) &&
                    value.days.firstIndex(where: \.inMonth) == leading && value.days.count % 7 == 0 &&
                    value.days.filter(\.today).count == (offset == 0 ? 1 : 0)
            }
        }
        try check("343 сочетания месяца и начала недели без пустых или повторных дат", valid)
    }

    private static func folderNavigationTests(in directory: URL) throws {
        let store = Store(directory: directory)
        let apps = (0..<102).map { n in
            Installed(url: URL(fileURLWithPath: "/Applications/Sample\(n).app"),
                      bundle: "mock.sample\(n)", name: "Sample \(n)")
        }
        var layout = Layout.initial(apps)
        let top = layout.contents[Layout.home]!
        let outer = try layout.create("Tools", in: Layout.home, items: Array(top.suffix(68)))
        let inner = try layout.create("Media", in: outer, items: Array(top.suffix(34)))
        let other = try layout.create("Other", in: Layout.home)
        try store.save(layout)
        var opened = 0, hidden = 0
        let s = Session(store: store, catalog: apps) { _, _ in opened += 1 }
        s.hide = { hidden += 1 }
        try check("Боковые кнопки на Главной не закрывают окно",
                  !s.navigateFolder(forward: false) && !s.navigateFolder(forward: true) && hidden == 0)
        s.showPage(1)
        s.activate(outer)
        s.showPage(1)
        s.activate(inner)
        s.showPage(1)
        s.navigate(1)
        let selected = s.selection
        try check("Для проверки выбрана вторая страница вложенной папки",
                  s.group == inner && s.page == 1 && selected != nil)
        s.back()
        try check("Заголовок папки и Esc сохраняют путь вперёд",
                  s.group == outer && s.selection == inner && s.page == 1)
        try check("Назад возвращает на нужную страницу родительской папки",
                  s.navigateFolder(forward: false) && s.atHome && s.page == 1 && s.selection == outer)
        try check("Два нажатия вперёд возвращают обе страницы и выделение",
                  s.navigateFolder(forward: true) && s.group == outer && s.page == 1 && s.selection == inner &&
                  s.navigateFolder(forward: true) && s.group == inner && s.page == 1 && s.selection == selected &&
                  !s.navigateFolder(forward: true))
        s.query = "Sample"
        try check("Ввод поискового запроса защищён", !s.navigateFolder(forward: false) && s.query == "Sample")
        s.query = ""
        s.createFolder()
        s.draft = "Media tools"
        try check("Редактор не прерывается", !s.navigateFolder(forward: false) && s.draft == "Media tools")
        s.cancel()
        s.toggleSettings()
        try check("Настройки не закрываются", !s.navigateFolder(forward: false) && s.showingSettings)
        s.toggleSettings()
        s.preferences.desktop.locked = true
        try check("Переходы доступны при блокировке раскладки",
                  s.navigateFolder(forward: false) && s.navigateFolder(forward: true) && s.group == inner)
        s.preferences.desktop.locked = false
        s.back()
        s.back()
        s.activate(other)
        try check("Переход в другую папку сбрасывает оставшуюся историю",
                  !s.navigateFolder(forward: true) && s.group == other)
        s.back()
        s.reset()
        try check("Новый показ начинается без старой истории",
                  !s.navigateFolder(forward: true) && s.atHome && !s.canUndo && !s.canRedo)
        try check("Навигация ничего не запустила, не скрыла, не поменяла раскладку",
                  opened == 0 && hidden == 0 && (try store.readLayout()) == layout)
        s.activate(outer)
        s.back()
        s.move(outer, into: other)
        try check("Перенесённая папка не открывается по устаревшему пути",
                  !s.navigateFolder(forward: true) && s.atHome && s.parent(of: outer) == other)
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
        s.drop(a, on: .moveFavorite(anchor: c, after: true))
        try check("Первое избранное переходит в конец, сетка остаётся на месте",
                  s.favoriteIDs == [b, c, a] && s.layout.contents == initial.contents && s.lastOpenedIDs.isEmpty)
        s.drop(a, on: .moveFavorite(anchor: b, after: false))
        try check("Перенос обратно в начало сохраняется на диске",
                  s.favoriteIDs == [a, b, c] && (try store.readLayout()).favorites == [a, b, c])
        s.drop(c, on: .moveFavorite(anchor: "absent", after: false))
        s.drop(c, on: .moveFavorite(anchor: c, after: true))
        s.history(redo: false)
        try check("Отмена пропускает недействительные переносы", s.favoriteIDs == [b, c, a])
        s.history(redo: false)
        try check("Одна отмена на каждый перенос", s.favoriteIDs == [a, b, c])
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
        s.drop(b, on: .moveFavorite(anchor: a, after: false))
        s.drop(a, on: .removeFavorite)
        try check("Блокировка защищает от обоих видов переноса",
                  !s.addFavoriteApplications([s.apps[c]!.url]) && s.favoriteIDs == [a, b])
        s.preferences.desktop.locked = false
        let nested = s.layout.contents
        s.drop(b, on: .removeFavorite)
        s.drop(b, on: .removeFavorite)
        try check("Снятие закрепления не меняет папку и не повторяется",
                  s.favoriteIDs == [a] && s.group == folder && s.layout.contents == nested && s.parent(of: b) == folder)
        s.history(redo: false)
        try check("Отмена возвращает закрепление на своё место", s.favoriteIDs == [a, b])
        s.history(redo: true)
        try check("Повторное снятие сохраняет исходную папку", s.favoriteIDs == [a] && s.layout.contents == nested)
        s.history(redo: false)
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

    private static func folderWidgetTests(in directory: URL, apps: [Installed]) throws {
        let store = Store(directory: directory)
        let s = Session(store: store, catalog: apps) { _, _ in }
        let grid = try Data(contentsOf: store.file)
        for widget in [BoardWidget.clock, .week, .folders, .disks] { s.toggleWidget(widget) }
        guard let page = s.homePage else { throw Issue("Missing Home") }
        try check("Стандартные папки не требуют записи личных путей",
                  page.folderPaths == nil && page.folderURLs == BoardPage.standardFolders)
        let folder = directory.appendingPathComponent("Sample", isDirectory: true)
        s.chooseFolder(folder, at: 2, on: page.id)
        let loaded = try store.loadBoards(home: true).pages[0]
        try check("Папка и порядок четырёх виджетов переживают перезапуск",
                  loaded.widgets == [.clock, .week, .folders, .disks] && loaded.folderURLs[2].path == folder.path)
        s.nudgeBoard(1, widget: .folders)
        try check("Виджет папок и диск меняются местами", s.homePage?.widgets == [.clock, .week, .disks, .folders])
        s.history(redo: false)
        s.chooseFolder(folder, at: 0, on: page.id)
        try check("Повторный адрес не заменяет другую папку", s.boardIssue == .duplicateFolder && s.homePage == loaded)
        s.chooseFolder(URL(string: "https://example.org")!, at: 1, on: page.id)
        s.chooseFolder(directory, at: 8, on: page.id)
        s.chooseFolder(directory, at: 0, on: UUID())
        try check("Отвергнуты веб-адрес, неверное место и чужая страница", s.homePage == loaded)
        s.preferences.desktop.locked = true
        s.resetFolders(on: page.id)
        s.chooseFolder(directory, at: 1, on: page.id)
        try check("Заблокированная раскладка защищает виджет", s.homePage == loaded)
        s.preferences.desktop.locked = false
        s.resetFolders(on: page.id)
        try check("Сброс виджета не затрагивает сетку", s.homePage == page && (try Data(contentsOf: store.file)) == grid)
        s.history(redo: false)
        try check("Отмена возвращает пользовательский адрес", s.homePage == loaded)
        let legacy = try JSONSerialization.jsonObject(with: Data(contentsOf: store.homeFile)) as? [String: Any]
        let pages = legacy?["pages"] as? [[String: Any]]
        try check("Старая версия видит совместимый список виджетов",
                  (pages?.first?["widgets"] as? [String]) == ["clock", "week"])
        try check("Без нового поля остаются крупные карточки", !loaded.usesCompactWidgets && pages?.first?["compactWidgets"] == nil)
        s.setCompactWidgets(true, on: UUID())
        s.preferences.desktop.locked = true
        s.setCompactWidgets(true, on: page.id)
        try check("Чужая страница и блокировка не меняют размер виджетов", s.homePage == loaded)
        s.preferences.desktop.locked = false
        s.toggleWidget(.clock)
        s.setCompactWidgets(true, on: page.id)
        let compact = try store.loadBoards(home: true).pages[0]
        try check("Компактный ряд сохраняется без часов и с выбранной папкой",
                  compact.usesCompactWidgets && compact.widgets == [.week, .folders, .disks] &&
                  compact.folderPaths == loaded.folderPaths && compact.groups == loaded.groups &&
                  (try Data(contentsOf: store.file)) == grid)
        s.history(redo: false)
        try check("Отмена размера не возвращает часы", s.homePage?.usesCompactWidgets == false &&
                  s.homePage?.widgets == compact.widgets)
        s.history(redo: true)
        try check("Повтор включает компактный ряд", s.homePage == compact)
        s.setCompactWidgets(false, on: page.id)
        try check("Возврат к карточкам не теряет пользовательский путь", s.homePage?.compactWidgets == nil &&
                  s.homePage?.folderPaths == loaded.folderPaths && s.homePage?.widgets == compact.widgets)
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

import Foundation

@MainActor @main
struct BoardTests {
    static var count = 0

    static func check(_ message: String, _ pass: @autoclosure () throws -> Bool) throws {
        guard try pass() else { throw Issue(message) }
        count += 1
        print("✓ \(message)")
    }

    static func main() async {
        do { try await boards() }
        catch { print("Boards ERROR — \(error.localizedDescription)"); exit(1) }
        print("Boards OK — \(count)")
    }


    static func home(_ store: Store) throws {
        let catalog = (1...42).map {
            Installed(url: URL(fileURLWithPath: "/Applications/Sample\($0).app"),
                      bundle: "local.test.sample\($0)", name: "Sample\($0)")
        }
        var launches: [String] = []
        let s = Session(store: store, catalog: catalog) { app, done in launches.append(app.id); done(true) }
        s.openWebsite = { launches.append($0.absoluteString); return true }
        let first = s.grid
        let saved = try Data(contentsOf: store.file)
        try check("Чистая Главная без лишних групп и пятого раздела", s.atHome && !s.hasHomeContent &&
                  s.boardState == nil && !FileManager.default.fileExists(atPath: store.homeFile.path))
        s.toggleWidget(.week)
        try check("Виджет не меняет ёмкость или порядок сетки", s.hasHomeContent && s.grid == first &&
                  s.homePage?.widgets == [.week] && s.homePage?.hasHomeGroups == false)
        s.editBoard(.group)
        s.boardDraft?.name = "Первая"
        s.saveBoardEditor()
        let group = s.homePage!.groups[0].id
        try check("Открытая группа на Главной создана без папки", s.atHome && s.homePage!.groups.count == 1 &&
                  s.homePage!.groups.first?.name == "Первая" && s.layout.titles.isEmpty && !s.preferences.showBoards)
        let app = catalog[4]
        s.drop(app.id, on: .homeGroup(group))
        let appKey = s.boardCursor!
        try check("Значок из сетки создаёт ссылку без перемещения", s.grid == first &&
                  s.homePage?.shortcuts.first?.id == appKey && s.parent(of: app.id) == Layout.home)
        s.addHomeShortcut(app, group: group)
        try check("Повторный ярлык в одной группе запрещён", s.homePage?.shortcuts.count == 1 && s.boardIssue == .boardDuplicate)
        s.editBoard(.website, group: group)
        s.boardDraft?.name = "Портал"
        s.boardDraft?.address = "https://example.org/inside"
        s.saveBoardEditor()
        try check("После правки предупреждение о дубликате исчезает", s.boardIssue == nil)
        let web = s.homePage!.shortcuts[1]
        try check("После добавления сайта поиск подсказывает, что принимает ссылки", s.searchPrompt == .boardSearch)
        s.activate(nil)
        try check("Enter на домашней ссылке открывает только сайт", launches == ["https://example.org/inside"] && s.atHome)
        s.navigate(1)
        try check("Стрелки начинают с открытой группы", s.boardCursor == appKey && s.selection == nil)
        s.navigate(s.columns)
        try check("Из группы вниз в сетку", s.selection == first[0] && s.boardCursor == nil)
        s.navigate(-s.columns)
        try check("При возврате из сетки сохраняется столбец", s.selection == nil && s.boardCursor == appKey)
        s.navigate(1)
        s.navigate(s.columns)
        try check("Из ссылки вниз в тот же столбец сетки", s.selection == first[1] && s.boardCursor == nil)
        s.navigate(-s.columns)
        try check("Из сетки вверх в группу", s.selection == nil && s.boardCursor == web.id)
        s.showPage(1)
        try check("На другой странице своя шапка", s.boardCursor == nil && !s.hasHomeContent && s.page == 1)
        s.toggleWidget(.note)
        s.editBoard(.note)
        s.boardDraft?.name = "Заметка второй страницы"
        s.saveBoardEditor()
        s.pin(app.id)
        try check("Независимые страницы Главной", s.homePage?.widgets == [.note] && s.homePage?.note.isEmpty == false)
        s.history(redo: false)
        try check("Общая отмена сначала убирает последнее изменение сетки", s.favoriteIDs.isEmpty && s.homePage?.note.isEmpty == false)
        s.history(redo: false)
        try check("Следующая отмена возвращает предыдущее состояние заметки", s.page == 1 && s.homePage?.note.isEmpty == true)
        s.history(redo: true)
        s.history(redo: true)
        try check("Общий повтор возвращает оба изменения", s.favoriteIDs == [app.id] && s.homePage?.note == "Заметка второй страницы")
        s.pin(app.id)
        s.go(Session.all)
        s.query = "портал"
        try check("Поиск по домашним ссылкам доступен из остальных разделов",
                  s.selection == web.searchID && s.locateTitle(web.searchID) == .homeLocate)
        s.locate(web.searchID)
        try check("Результат возвращает на Главную к нужному значку", s.atHome && s.page == 0 && s.boardCursor == web.id)
        let home = try Data(contentsOf: store.homeFile)
        let filtered = Session(store: store, catalog: catalog) { _, _ in }
        filtered.navigate(1)
        try check("Перед скрытием выделена домашняя ссылка", filtered.boardCursor == appKey)
        filtered.preferences.elements.groups = false
        filtered.navigate(1)
        try check("Стрелки пропускают скрытые группы", filtered.selection == first[0] &&
                  filtered.boardCursor == nil && filtered.visibleHomePage?.widgets == [.week])
        filtered.query = "портал"
        try check("Скрытые сайты не попадают в поиск", filtered.grid.isEmpty && filtered.website(web.searchID) == nil &&
                  filtered.searchPrompt == .search)
        filtered.preferences.elements.groups = true
        try check("При возврате групп текущий поиск обновляется", filtered.selection == web.searchID &&
                  filtered.searchPrompt == .boardSearch)
        filtered.query = ""
        filtered.preferences.elements.widgets = false
        try check("Без виджетов доступны ссылки и сохранён календарь",
                  filtered.visibleHomePage?.shortcuts.count == 2 && filtered.visibleHomePage?.widgets.isEmpty == true &&
                  filtered.homePage?.widgets == [.week])
        filtered.preferences.windowMode = .appsOnly
        filtered.reset()
        try check("При возврате к сетке пропадают только панели",
                  filtered.atHome && filtered.homeState == nil && filtered.grid == first && !filtered.showsQuickStrip)
        filtered.preferences.windowMode = .standard
        try check("Смена видов не перезаписывает данные", filtered.visibleHomePage?.shortcuts.count == 2 &&
                  filtered.visibleHomePage?.widgets.isEmpty == true && (try Data(contentsOf: store.homeFile)) == home)
        s.preferences.showBoards = true
        try check("Доски отделены от Главной", s.onBoard && s.currentBoard?.shortcuts.isEmpty == true)
        s.editBoard(.website)
        s.boardDraft?.address = "https://board.example.org"
        s.saveBoardEditor()
        let board = try Data(contentsOf: store.boardsFile)
        s.preferences.showBoards = false
        try check("Отключение досок оставляет домашние группы", s.atHome && s.hasHomeContent && s.website(web.searchID) != nil)
        s.preferences.hideHomeExtras = true
        s.query = "портал"
        try check("Можно скрыть все домашние виджеты и ссылки сразу", s.homeState == nil && s.grid.isEmpty)
        s.query = ""
        s.preferences.hideHomeExtras = false
        try check("Скрытие и возврат не меняют файлы", try Data(contentsOf: store.homeFile) == home &&
                  Data(contentsOf: store.boardsFile) == board && s.grid == first)
        let cold = Session(store: store, catalog: catalog) { _, _ in }
        try check("Перезапуск сохраняет группы и выбор виджетов", cold.homePage?.groups.first?.name == "Первая" &&
                  cold.homePage?.widgets == [.week] && cold.homePage?.shortcuts.count == 2 && cold.boardState == nil)
        cold.showPage(1)
        try check("Заметка восстановилась на своей странице", cold.homePage?.note == "Заметка второй страницы")
        cold.showPage(0)
        cold.editBoard(.deleteGroup, target: group)
        cold.saveBoardEditor()
        try check("После удаления последнего сайта поле поиска возвращает обычную подсказку", cold.searchPrompt == .search)
        try check("Удаление последней группы оставляет виджет и все приложения", cold.homePage?.hasHomeGroups == false &&
                  cold.homePage?.widgets == [.week] && cold.grid == first)
        cold.toggleWidget(.week)
        try check("Удаление последнего виджета возвращает обычную сетку", !cold.hasHomeContent && cold.grid == first)
        try check("Домашние изменения не затрагивают отдельные доски", try Data(contentsOf: store.boardsFile) == board)
        let original = try JSONDecoder().decode(Layout.self, from: saved)
        try check("Порядок сетки и папки совпадают с исходными", original.contents == cold.layout.contents && original.titles == cold.layout.titles)
        let bad = Data("{".utf8)
        try bad.write(to: store.homeFile)
        cold.loadHome()
        cold.toggleWidget(.clock)
        try check("Повреждённая шапка не блокирует сетку и не перезаписывается", try Data(contentsOf: store.homeFile) == bad &&
                  cold.homeState == nil && cold.grid == first && !cold.readOnly)
    }

    static func homeVisibility(_ store: Store) throws {
        let app = Installed(url: URL(fileURLWithPath: "/Applications/Sample.app"),
                            bundle: "local.test.sample", name: "Sample")
        let session = Session(store: store, catalog: [app]) { _, _ in }
        session.pin(app.id)
        session.toggleWidget(.week)
        session.addHomeShortcut(app)
        let original = try Data(contentsOf: store.homeFile)
        session.preferences.windowMode = .appsOnly
        session.history(redo: false)
        try check("В сетке отменяется видимая правка без изменения скрытой группы",
                  session.favoriteIDs.isEmpty && !session.canUndo && (try Data(contentsOf: store.homeFile)) == original)
        session.preferences.windowMode = .standard
        session.history(redo: false)
        try check("Возврат вида сохраняет историю группы", session.favoriteIDs.isEmpty &&
                  session.homePage?.shortcuts.isEmpty == true && session.homePage?.widgets == [.week])
        session.history(redo: true)
        session.history(redo: true)
        try check("Повтор восстанавливает ярлык и избранное", session.favoriteIDs == [app.id] &&
                  session.homePage?.shortcuts.count == 1 && session.homePage?.widgets == [.week])
        session.preferences.elements.groups = false
        session.toggleWidget(.note)
        session.preferences.elements.groups = true
        session.preferences.elements.widgets = false
        session.editBoard(.group)
        session.boardDraft?.name = "Группа"
        session.saveBoardEditor()
        let restarted = Session(store: store, catalog: [app]) { _, _ in }
        try check("Редактор сохраняет скрытую часть страницы при правке видимой",
                  restarted.homePage?.shortcuts.count == 1 && restarted.homePage?.widgets == [.week, .note] &&
                  restarted.homePage?.groups.contains(where: { $0.name == "Группа" }) == true)

        var book = BoardBook(pages: [BoardPage(widgets: []), BoardPage(widgets: [.note]), BoardPage(widgets: [])])
        book.pages[2].groups[0].name = "На третьей"
        restarted.applyHome(book)
        restarted.showPage(2)
        restarted.preferences.elements.groups = false
        try check("Без последней группы остаётся страница с виджетом",
                  restarted.pageCount == 2 && restarted.page == 1 && restarted.hasHomeContent)
        restarted.preferences.elements.widgets = false
        try check("Нет пустых страниц от скрытых элементов", restarted.pageCount == 1 && restarted.page == 0)
    }

    static func boards() async throws {
        let suite = "Apsio-Boards-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let fm = FileManager.default
        let store = Store(directory: fm.temporaryDirectory.appendingPathComponent(suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? fm.removeItem(at: store.directory)
        }

        try home(Store(directory: store.directory.appendingPathComponent("home")))
        try homeVisibility(Store(directory: store.directory.appendingPathComponent("visibility")))
        for invalid in ["", " ", "https://", "ftp://example.org", "file:///tmp/test", "javascript:alert(1)",
                        "data:text/html,test", "tel:1234", "https://alice:secret@example.com", "https://a@b",
                        "https://example.com:99999/", "custom://icon", "/tmp/file", "//example.com",
                        "https://exa mple.com", "https://example.com\\path", "https://example.com/\nx"] {
            try check("Недопустимый адрес отклонён", BoardSite.url(invalid) == nil)
        }
        try check("Домен без схемы открывается по HTTPS",
                  BoardSite.url(" example.com/test?q=1#item ")?.absoluteString == "https://example.com/test?q=1#item")
        try check("Локальная стартовая страница по HTTP",
                  BoardSite.url("http://localhost:3000/home")?.host == "localhost" && BoardSite.url("nas.local:8080")?.port == 8080)
        try check("В запрос значка попадает только HTTPS-источник",
                  SiteIcon.origin(for: "https://example.org:8443/path/private?q=q#here")?.absoluteString == "https://example.org:8443/favicon.ico"
                  && SiteIcon.origin(for: "http://example.org") == nil)
        let a = Installed(url: URL(fileURLWithPath: "/Applications/Sample.app"), bundle: "app.a", name: "Sample")
        let b = Installed(url: URL(fileURLWithPath: "/Applications/Other.app"), bundle: "app.b", name: "Other")
        let moved = Installed(url: URL(fileURLWithPath: "/Applications/Tool/Sample.app"), bundle: a.bundle, name: "Sample")
        let second = Installed(url: URL(fileURLWithPath: "/Applications/Alt.app"), bundle: a.bundle, name: "Sample")
        let imposter = Installed(url: a.url, bundle: "other.bundle", name: "Other")
        try check("Перенос приложения отслеживается только при однозначном совпадении",
                  BoardApp(a).resolve(in: [moved.id: moved]) == moved &&
                  BoardApp(a).resolve(in: [moved.id: moved, second.id: second]) == nil &&
                  BoardApp(a).resolve(in: [a.id: imposter]) == nil)
        let movedDirectory = store.directory.appendingPathComponent("moved")
        let instance = Session(store: Store(directory: movedDirectory), catalog: [a], preferences: Preferences()) { _, _ in }
        instance.preferences.showBoards = true
        instance.editBoard(.application)
        instance.saveBoardEditor(app: a)
        instance.load([moved])
        instance.editBoard(.application)
        instance.saveBoardEditor(app: moved)
        try check("После переноса приложения дубликат не добавляется", instance.boardDraft?.problem == .boardDuplicate &&
                  instance.currentBoard?.shortcuts.count == 1)
        instance.cancelBoardEditor()
        let oldShortcut = instance.currentBoard!.shortcuts.first!.id
        instance.load([])
        instance.activateShortcut(oldShortcut)
        try check("Отсутствующее приложение сохраняет ярлык и сообщает о проблеме",
                  instance.boardIssue == .boardMissingApp && instance.currentBoard?.shortcuts.first?.id == oldShortcut)
        instance.load([moved])
        instance.editBoard(.group)
        instance.boardDraft?.name = "Другая"
        instance.saveBoardEditor()
        let extra = instance.currentBoard!.groups.last!.id
        instance.editBoard(.application, group: extra)
        instance.saveBoardEditor(app: moved)
        try check("Дубликат перенесённого приложения при перемещении не теряет источник",
                  !instance.moveShortcut(oldShortcut, to: extra) && instance.boardIssue == .boardDuplicate &&
                  instance.currentBoard?.groups.first?.items.first?.id == oldShortcut)
        let beforeLimit = instance.boardState!.book
        var tooMany = beforeLimit
        tooMany.pages[0].groups = (0...64).map { _ in BoardGroup() }
        do {
            try instance.store.saveBoards(tooMany)
            throw Issue("Превышение лимита групп проигнорировано")
        } catch let error as Issue where error.key == .boardLimit {}
        try check("Отказ по лимиту сохраняет последнюю целую версию", try instance.store.loadBoards() == beforeLimit)
        var duplicate = beforeLimit
        duplicate.pages.append(duplicate.pages[0])
        do {
            try instance.store.saveBoards(duplicate)
            throw Issue("Одинаковые UUID страниц разрешены")
        } catch let error as Issue where error.key == .boardUnreadable {}
        try check("Дубликат ID отвергнут до записи", try instance.store.loadBoards() == beforeLimit)
        let apps = [a, b]
        var requests: [URL] = []
        var sites: [URL] = []
        var hidden = 0
        let s = Session(store: store, catalog: apps, preferences: Preferences(from: defaults)) { app, done in
            requests.append(app.url)
            done(true)
        }
        s.openWebsite = { sites.append($0); return true }
        s.hide = { hidden += 1 }
        s.preferencesChanged = { _, next in next.save(to: defaults) }
        try check("При обновлении обычная сетка остаётся единственным стартовым экраном",
                  s.atHome && !s.preferences.showBoards && s.boardState == nil && !fm.fileExists(atPath: store.boardsFile.path))
        s.go(Session.boards)
        try check("При выключении вход на доски недоступен", s.atHome)
        s.pin(a.id)
        s.move(b.id, into: Layout.rare)
        let layout = try Data(contentsOf: store.file)
        s.preferences.language = .ru
        s.preferences.showBoards = true
        let initial = s.currentBoard!
        let group = initial.groups[0].id
        try check("Включение открывает чистую доску", s.onBoard && initial.shortcuts.isEmpty && initial.widgets.count == 3)
        s.editBoard(.website)
        s.boardDraft?.address = "file:///tmp/document"
        s.saveBoardEditor()
        try check("Неправильный адрес оставляет редактор открытым", s.boardDraft?.problem == .boardInvalidURL && sites.isEmpty)
        s.boardDraft?.address = "https://example.org/guide?x=3#intro"
        s.boardDraft?.name = "Документы"
        s.saveBoardEditor()
        let link = s.currentBoard!.shortcuts.first!
        try check("Сохранение не открывает ссылку", s.boardDraft == nil && sites.isEmpty && hidden == 0)
        s.editBoard(.website)
        s.boardDraft?.address = "https://example.org/guide?x=3#intro"
        s.saveBoardEditor()
        try check("Дубликат в одной группе запрещён", s.boardDraft?.problem == .boardDuplicate && s.currentBoard?.shortcuts.count == 1)
        s.back()
        s.editBoard(.application)
        s.boardDraft?.name = "Sam"
        s.saveBoardEditor()
        let appID = s.currentBoard!.shortcuts[1].id
        s.editBoard(.group)
        s.boardDraft?.name = "Личное"
        s.saveBoardEditor()
        let other = s.currentBoard!.groups.last!.id
        try check("Открытые группы без вложенности", s.currentBoard?.groups.count == 2 && group != other)
        try check("Перенос ярлыка не меняет сетку", s.moveShortcut(appID, to: other) && s.layout.favorites == [a.id])
        s.addToBoard(b, page: initial.id, group: other)
        try check("Значок из «Редко» сохраняет своё место", s.currentBoard?.groups.last?.items.count == 2 && s.parent(of: b.id) == Layout.rare)
        let otherApp = s.currentBoard!.groups.last!.items[1]
        try check("Изменение порядка", s.moveShortcut(otherApp.id, to: other, before: appID) && s.currentBoard?.groups.last?.items.first?.id == otherApp.id)
        s.boardCursor = nil
        s.navigate(1)
        s.navigate(s.columns)
        try check("Стрелка вниз переходит в следующую группу", s.boardCursor == otherApp.id)
        s.navigate(1)
        s.activate(nil)
        try check("Return открывает только выделенное приложение", requests == [a.url] && sites.isEmpty && hidden == 1)
        s.query = "example.org"
        try check("Глобальный поиск находит домен", s.grid == [link.searchID] && s.selection == link.searchID)
        s.locate(link.searchID)
        try check("Показ на доске возвращает к исходной группе", s.onBoard && s.boardCursor == link.id && s.query.isEmpty)
        s.activate(nil)
        try check("Ссылка передаётся обработчику целиком и один раз",
                  sites.map(\.absoluteString) == ["https://example.org/guide?x=3#intro"] && requests == [a.url] && hidden == 2)
        s.openWebsite = { _ in false }
        s.query = "докум"
        s.activate(s.selection)
        try check("Ошибка браузера не прячет окно", hidden == 2 && s.notice?.key == .launchFailed)
        s.go(Session.boards)
        s.editBoard(.website, group: group, target: link.id)
        s.boardDraft?.address = "example.org/new"
        s.boardDraft?.name = "Новая ссылка"
        s.saveBoardEditor()
        try check("После правки сохраняется идентификатор ссылки", s.currentBoard?.shortcuts.first?.id == link.id &&
                  s.boardState?.sites[link.searchID]?.site.address == "https://example.org/new")
        s.editBoard(.note)
        let longNote = String(repeating: "я", count: BoardPage.maxNoteLength + 1)
        s.boardDraft?.name = longNote
        s.saveBoardEditor()
        try check("Текст сверх лимита остаётся в черновике без обрезки", s.boardDraft?.name == longNote &&
                  s.boardDraft?.problem == .boardNoteLimit && s.currentBoard?.note == "")
        s.boardDraft?.name = "Личная заметка\nТест"
        s.saveBoardEditor()
        s.toggleWidget(.note)
        try check("Скрытие виджета сохраняет текст", s.currentBoard?.widgets.contains(.note) == false && s.currentBoard?.note.contains("Тест") == true)
        s.toggleWidget(.note)
        s.nudgeBoard(-1, widget: .note)
        try check("Порядок виджетов меняется независимо от значков", s.currentBoard?.widgets == [.clock, .note, .week])
        s.setCompactWidgets(true, on: initial.id)
        try check("Размер виджетов доски не меняет порядок и текст", s.currentBoard?.usesCompactWidgets == true &&
                  s.currentBoard?.widgets == [.clock, .note, .week] && s.currentBoard?.note.contains("Тест") == true)
        s.editBoard(.page)
        s.boardDraft?.name = "Studio"
        s.saveBoardEditor()
        let page = s.currentBoard!
        try check("Новая страница без копий чужих виджетов и заметок", s.boardNumber == 1 && page.name == "Studio" && page.note.isEmpty && page.widgets.isEmpty)
        s.setCompactWidgets(false, on: initial.id)
        try check("Размер хранится отдельно на каждой доске", !page.usesCompactWidgets &&
                  s.boardState?.book.pages.first?.usesCompactWidgets == true)
        s.toggleStartBoard()
        s.showPage(0)
        s.reset()
        try check("Запуск на выбранной доске", s.onBoard && s.currentBoard?.id == page.id)
        let startPresentation = s.presentation
        s.reset()
        try check("Повторный показ стартовой доски сохраняет её и не начинает новый переход",
                  s.onBoard && s.currentBoard?.id == page.id && s.presentation == startPresentation)
        s.preferences.windowMode = .appsOnly
        let gridStart = Session(store: store, catalog: apps, preferences: Preferences(from: defaults)) { _, _ in }
        gridStart.reset()
        try check("Только приложения начинает с сетки, сохраняя настройку доски",
                  s.atHome && gridStart.atHome && gridStart.boardState?.book.start == page.id)
        gridStart.go(Session.boards)
        try check("Доска доступна вручную даже в режиме сетки", gridStart.currentBoard?.id == page.id && gridStart.onBoard)
        s.preferences.windowMode = .standard
        s.reset()
        try check("Возврат к обычному виду снова открывает стартовую доску", s.onBoard && s.currentBoard?.id == page.id)
        s.nudgeBoard(-1)
        try check("Перестановка сохраняет выбор", s.currentBoard?.id == page.id && s.boardNumber == 0)
        s.showPage(1)
        s.moveShortcut(link.id, to: page.groups[0].id)
        try check("Перенос между досками", s.currentBoard?.id == page.id && s.currentBoard?.shortcuts.first?.id == link.id)
        s.editBoard(.deletePage, target: page.id)
        s.saveBoardEditor()
        try check("Удаление стартовой страницы снимает назначение", s.boardCount == 1 && s.boardState?.book.start == nil)
        s.history(redo: false)
        try check("Отмена возвращает страницу, значки и назначение", s.boardCount == 2 && s.currentBoard?.shortcuts.first?.id == link.id && s.boardState?.book.start == page.id)
        s.history(redo: true)
        try check("Повтор удаления", s.boardCount == 1)
        s.history(redo: false)
        s.preferences.desktop.locked = true
        let frozen = s.boardState!.book
        s.removeShortcut(link.id)
        s.toggleWidget(.note)
        s.editBoard(.group)
        try check("Блокировка защищает от изменений", s.boardState?.book == frozen && s.boardDraft == nil)
        s.preferences.desktop.locked = false
        let state = try Data(contentsOf: store.boardsFile)
        let transfer = String(decoding: try s.layout.backup(), as: UTF8.self)
        try check("В экспорте сетки нет ссылок и заметок", !transfer.contains("example.org") && !transfer.contains("Личная заметка"))
        s.preferences.language = .de
        try check("Пользовательские имена не переводятся", s.boardTitle(page.id) == "Studio" && s.boardTitle(initial.id) == "Heute")
        s.go(Layout.home)
        s.query = "example.org"
        s.preferences.showBoards = false
        try check("Выключение убирает результаты и ссылки из памяти",
                  s.boardState == nil && !s.onBoard && s.grid.isEmpty && s.selection == nil && !s.preferences.showBoards)
        let off = Session(store: store, catalog: apps, preferences: Preferences(from: defaults)) { _, _ in }
        try check("Холодный запуск при отключении", off.atHome && off.boardState == nil)
        s.preferences.showBoards = true
        let reloaded = Session(store: store, catalog: apps, preferences: Preferences(from: defaults)) { _, _ in }
        reloaded.reset()
        try check("Повторное включение и перезапуск возвращают группы и виджеты",
                  reloaded.onBoard && reloaded.boardState?.book == frozen && reloaded.currentBoard?.id == page.id)
        try check("Переключатели не переписывают ни один файл",
                  try Data(contentsOf: store.file) == layout && Data(contentsOf: store.boardsFile) == state)
        reloaded.go(Session.boards)
        reloaded.editBoard(.website)
        let test = reloaded.boardDraft!
        test.address = "https://example.org/path"
        test.loadIcon { _ in try await Task.sleep(for: .milliseconds(50)); throw Issue(.boardIconError) }
        test.address = "https://example.com/other"
        try await Task.sleep(for: .milliseconds(90))
        try check("Смена источника отменяет запрос значка", !test.loading && test.picture == nil && test.problem == nil)
        reloaded.cancelBoardEditor()
        try check("Отмена правки возвращает обычную навигацию", !reloaded.modal)
        let broken = Data("{".utf8)
        try broken.write(to: store.boardsFile)
        reloaded.loadBoards()
        reloaded.toggleWidget(.note)
        try check("Повреждённые доски не перезаписываются", try Data(contentsOf: store.boardsFile) == broken && reloaded.boardState == nil)
        reloaded.go(Layout.home)
        try check("Обычная сетка продолжает работать", reloaded.atHome && reloaded.apps.count == 2)
    }
}

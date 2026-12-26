import Foundation
import Combine
import os

extension CoreTests {
    static func performanceTests(in directory: URL) async throws {
        let store = Store(directory: directory)
        func app(_ name: String, _ id: String, _ names: [String: String] = [:]) -> Installed {
            Installed(url: URL(fileURLWithPath: "/Applications/\(name).app"), bundle: "mock.\(id)",
                      name: name, names: names)
        }
        let translated = app("Digital Color Meter", "measure", ["en": "Color Meter", "ru": "Колориметр",
                                                                  "es": "Medidor de Color", "de": "Farbmesser"])
        let coffee = app("Café", "coffee")
        let plain = app("Cafe", "plain")
        let catalog = [translated, coffee, plain, app("Режиссёр", "editor"), app("Straße", "street")]
        var prefs = Preferences()
        prefs.language = .en
        let s = Session(store: store, catalog: catalog, preferences: prefs) { _, _ in }
        let version = s.presentation
        var redraws = 0, viewportResets = 0
        let observer = s.objectWillChange.sink { redraws += 1 }
        let viewport = s.resetViewport.sink { viewportResets += 1 }
        for _ in 0..<12 { s.reset(checkForUpdates: true) }
        try check("Неизменная Главная не перестраивается при повторном вызове",
                  redraws == 0 && viewportResets == 12 && s.presentation == version && s.scanTask == nil)
        s.go(Session.all)
        s.query = "cafe"
        s.mark(coffee.id)
        s.reset()
        try check("Возврат из поиска очищает запрос и выделение без анимации перелистывания",
                  s.atHome && s.page == 0 && s.query.isEmpty && s.selection == nil && s.marked.isEmpty &&
                  s.presentation == version + 1 && viewportResets == 12)
        observer.cancel()
        viewport.cancel()
        s.query = "  cafe\n"
        try check("Точное написание выше совпадения без диакритики", s.items == [plain.id, coffee.id])
        s.query = "cafe\u{301}"
        try check("Составное ударение и единый символ дают один результат", s.selection == coffee.id)
        s.query = "режиссер"
        try check("Поиск по кириллице без точек над ё", s.items == [catalog[3].id])
        s.query = "STRASSE"
        try check("Сравнение с немецкой ß", s.items == [catalog[4].id])
        for term in ["COLOUR Meter", "digital colour", "Колориметр", "Medidor de", "farbmesser", "MOCK.MEAS"] {
            s.query = term
            try check("Поиск по имени, переводу или идентификатору — \(term)", s.items == [translated.id])
        }
        s.discardSearchCache()
        s.query = "COLOR"
        try check("После очистки кэша поиск восстанавливается", s.selection == translated.id)
        s.query = " "
        try check("Пробелы возвращают обычную сетку", !s.searching && s.selection == nil && s.atHome)
        s.query = ""
        s.begin(.create(parent: Layout.home, items: [coffee.id]))
        s.draft = "Студия"
        s.submit()
        guard let folder = s.selection else { throw Issue("Не создана тестовая папка") }
        s.begin(.create(parent: folder, items: []))
        s.draft = "Графика"
        s.submit()
        guard let child = s.selection else { throw Issue("Не создана вложенная папка") }
        s.move(translated.id, into: child)
        try check("Индекс родительских папок и запрет циклов",
                  s.path(to: translated.id) == s.layout.path(to: translated.id) &&
                  !s.canMove(folder, to: child) && s.canMove(child, to: Layout.home))
        s.query = "граф"
        try check("Поиск по вложенной папке", s.items == [child])
        s.begin(.rename(child))
        s.draft = "Макеты"
        s.submit()
        try check("После переименования старое имя исчезает из результатов", s.items.isEmpty)
        s.history(redo: false)
        try check("Отмена возвращает имя и путь", s.items == [child] && s.pathTitle(translated.id).contains("Графика"))
        s.history(redo: true)
        try check("Повтор восстанавливает путь и результаты", s.items.isEmpty && s.pathTitle(translated.id).contains("Макеты"))
        s.locate(coffee.id)
        s.pin(coffee.id)
        let saved = s.layout
        s.load(catalog.filter { $0.id != coffee.id })
        try check("Недоступный значок пропадает из сетки и избранного, место сохраняется",
                  !s.items.contains(coffee.id) && s.favoriteIDs.isEmpty && s.layout == saved)
        s.load(catalog)
        try check("Возврат приложения восстанавливает его место и избранное",
                  s.items.contains(coffee.id) && s.favoriteIDs == [coffee.id] && s.layout == saved)

        let calls = OSAllocatedUnfairLock(initialState: 0)
        let extra = app("Another", "new", ["en": "Another", "ru": "Добавлено"])
        s.rescan = {
            calls.withLock { $0 += 1 }
            return catalog + [extra]
        }
        s.refreshIfNeeded()
        try check("Свежий каталог остаётся в памяти", s.scanTask == nil)
        s.refreshIfNeeded(now: .distantFuture, afterPresentation: true)
        let pending = s.scanTask
        s.refreshIfNeeded(now: .distantFuture, afterPresentation: true)
        try check("При возврате после паузы несколько вызовов делят отложенное сканирование",
                  pending != nil && s.scanTask == pending && calls.withLock { $0 } == 0)
        s.load(catalog)
        await pending?.value
        try check("Новое чтение отменяет отложенный скан до обращения к диску",
                  calls.withLock { $0 } == 0 && s.scanTask == nil)
        s.refreshIfNeeded(now: .distantFuture)
        let job = s.scanTask
        s.refreshIfNeeded(now: .distantFuture)
        s.refresh()
        try check("Повторные запросы объединены, интерфейс доступен до публикации каталога",
                  job != nil && s.scanTask == job && s.apps[extra.id] == nil)
        s.move(plain.id, into: child)
        s.preferences.language = .ru
        s.query = "cafe"
        s.mark(coffee.id)
        s.begin(.rename(folder))
        s.draft = "Незавершённое имя"
        await job?.value
        try check("Один скан применяет актуальный язык и сохраняет изменения во время чтения",
                  calls.withLock { $0 } == 1 && s.scanTask == nil && s.label(extra.id) == "Добавлено" &&
                  s.parent(of: plain.id) == child && s.favoriteIDs == [coffee.id])
        try check("Сканирование сохраняет запрос, выделение и черновик редактора",
                  s.query == "cafe" && s.selection == coffee.id && s.marked == [coffee.id] &&
                  s.editing == .rename(folder) && s.draft == "Незавершённое имя")
        s.cancel()
        s.locate(plain.id)
        s.refresh()
        let stale = s.scanTask
        s.load(catalog)
        await stale?.value
        try check("Устаревший ответ не затирает более новый каталог",
                  s.apps[extra.id] == nil && s.scanTask == nil && s.parent(of: plain.id) == child)
        s.go(Session.all)
        s.query = "cafe"
        s.mark(coffee.id)
        let fewer = catalog.filter { $0.id != coffee.id }
        s.rescan = { fewer }
        s.refreshIfNeeded(now: .distantFuture, afterPresentation: true)
        await s.scanTask?.value
        try check("Удаление выделенного значка оставляет доступный результат поиска",
                  s.items == [plain.id] && s.selection == plain.id && s.marked.isEmpty)
    }
}

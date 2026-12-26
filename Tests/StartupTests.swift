import Foundation
import Combine

extension CoreTests {
    static func startupTests(in root: URL) async throws {
        func sample(_ name: String, _ id: String) -> Installed {
            Installed(url: root.appendingPathComponent(name + ".app", isDirectory: true),
                      bundle: "mock.\(id)", name: name, names: ["en":name, "ru":"Тест \(id)"])
        }
        let first = sample("Alpha", "one"), second = sample("Beta", "two")
        let third = sample("Gamma", "three")
        let catalog = [first, second]
        let store = Store(directory: root.appendingPathComponent("launches"))
        var replies = [@MainActor (Bool) -> Void]()
        var hidden = 0, restored = 0
        var prefs = Preferences()
        prefs.language = .en
        prefs.popularityDays = 7
        let s = Session(store: store, catalog: catalog, preferences: prefs) { _, done in replies.append(done) }
        s.openDocuments = { _, _, done in replies.append(done) }
        s.hide = { hidden += 1 }
        s.restoreAfterLaunchFailure = { restored += 1 }
        let layout = try Data(contentsOf: store.file)
        s.activate(first.id)
        s.activate(first.id)
        try check("Окно скрыто до ответа системы, двойной клик отправил один запрос",
                  hidden == 1 && s.busy && replies.count == 1 && s.lastOpenedIDs.isEmpty)
        s.reset()
        s.query = "Bet"
        try check("Повторный вызов не ждёт завершения предыдущего запуска",
                  !s.busy && s.selection == second.id)
        s.activate(second.id)
        try check("Вновь открытое окно отправило второй запрос", s.busy && replies.count == 2 && hidden == 2)
        replies[1](true)
        s.reset()
        s.begin(.create(parent: Layout.home, items: []))
        s.draft = "Сохранить этот текст"
        replies[0](true)
        replies[0](true)
        try check("Запоздалый ответ не скрывает новый редактор и не стирает черновик",
                  hidden == 2 && s.editing != nil && s.draft == "Сохранить этот текст" && !s.busy)
        try check("Успехи учитываются один раз, недавние упорядочены по запросам",
                  s.lastOpenedIDs == [second.id, first.id] && s.launchCount(first.id) == 1 && s.launchCount(second.id) == 1)
        s.cancel()
        s.activate(first.id)
        s.reset()
        s.query = "Beta"
        s.activate(second.id)
        replies[2](false)
        try check("Старая ошибка не возвращает окно и не снимает защиту от повторного клика",
                  restored == 0 && s.busy && s.notice == nil && replies.count == 4)
        replies[3](false)
        try check("Актуальная ошибка возвращает поиск без ложного запуска",
                  restored == 1 && !s.busy && s.query == "Beta" && s.selection == second.id &&
                  s.notice?.key == .launchFailed && s.launchCount(second.id) == 1)
        s.reset()
        let document = root.appendingPathComponent("dummy.txt")
        try check("Документ отправлен и окно сразу скрылось", s.documents([document], to: first.id) && hidden == 5)
        s.reset()
        s.query = "Beta"
        replies[4](true)
        try check("Поздний ответ документа сохраняет новое окно и поиск",
                  s.query == "Beta" && s.selection == second.id && hidden == 5 && s.launchCount(first.id) == 2)
        _ = s.documents([document], to: second.id)
        replies[5](false)
        try check("Ошибка при передаче файла восстанавливает контекст", restored == 2 && s.notice?.key == .dropFailed &&
                  s.query == "Beta" && s.launchCount(second.id) == 1)
        s.reset()
        s.activate(first.id)
        s.reset()
        s.editBoard(.group)
        s.boardDraft?.name = "Новая группа"
        replies[6](true)
        try check("Новая группа переживает ответ старого запуска", s.boardDraft?.name == "Новая группа" && hidden == 7)
        s.cancelBoardEditor()
        try check("Ответы не изменили ручную раскладку", try Data(contentsOf: store.file) == layout)

        let immediate = Session(store: store, catalog: catalog) { _, done in done(false) }
        immediate.hide = { hidden += 1 }
        immediate.query = "Alpha"
        immediate.activate(first.id)
        try check("Мгновенный отказ не вызывает мигания окна", hidden == 7 && immediate.query == "Alpha" &&
                  immediate.notice?.key == .launchFailed && !immediate.busy)
        let count = s.launchCount(first.id)
        s.preferences.popularityDays = 0
        s.activate(first.id)
        s.reset()
        s.preferences.popularityDays = 7
        replies[7](true)
        try check("Включение сортировки во время запуска не добавляет старое событие в счётчик",
                  s.launchCount(first.id) == count)
        s.activate(first.id)
        s.reset()
        s.preferences.popularityDays = 0
        replies[8](true)
        s.preferences.popularityDays = 7
        try check("Выключение сортировки прерывает учёт незавершённого запуска", s.launchCount(first.id) == count)

        let records = Store(directory: root.appendingPathComponent("records"))
        _ = try records.load(catalog)
        var dates = AppDates(store: records)
        let now = Date()
        dates.observe(catalog, now: now)
        for i in 0..<120 {
            dates.opened(first, at: now.addingTimeInterval(Double(i) - 125), count: true)
        }
        let otherCopy = sample("New Alpha", "one")
        dates.opened(otherCopy, at: now.addingTimeInterval(-1), count: true, now: now)
        dates.opened(first, at: now.addingTimeInterval(-3), count: true, now: now)
        AppDates.flush()
        let reloaded = AppDates(store: records)
        try check("При завершении очереди сохранены все 122 события",
                  reloaded.counts(days: 7, now: now)[first.bundle] == 122)
        try check("Медленный запуск старой копии не вытесняет новую",
                  reloaded.sections([first, otherCopy], layout: .initial([first, otherCopy]), preferences: prefs,
                                    now: now).lastOpened == [otherCopy.id])
        try await checkCatalogStart(in: root, catalog: catalog, extra: third)
    }

    private static func checkCatalogStart(in root: URL, catalog: [Installed], extra: Installed) async throws {
        let store = Store(directory: root.appendingPathComponent("cached"))
        let cache = CatalogCache(directory: root.appendingPathComponent("cache"))
        var prefs = Preferences()
        prefs.language = .en
        var scans = 0
        func start() -> CatalogCache.Start {
            cache.start(in: store) { scans += 1; return catalog }
        }
        let cold = start()
        try check("Без кеша выполняется один полный скан", cold.previewLayout == nil && scans == 1)
        let original = Session(store: store, catalog: cold.apps, preferences: prefs, cache: cache) { _, _ in }
        original.pin(catalog[0].id)
        original.move(catalog[1].id, into: Layout.rare)
        CatalogCache.flush()
        AppDates.flush()
        let bytes = try Data(contentsOf: cache.file)
        let layout = try Data(contentsOf: store.file)
        let dates = store.directory.appendingPathComponent("app-dates.json")
        let history = try Data(contentsOf: dates)
        let snapshot = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
        let entries = snapshot["entries"] as! [[String: Any]]
        try check("Кеш содержит только путь, идентификатор и названия",
                  entries.count == 2 && entries.allSatisfy { Set($0.keys) == ["path", "bundle", "name", "names"] })
        let warm = start()
        try check("Повторный старт читает кеш без ожидания сканирования",
                  warm.previewLayout == original.layout && warm.apps.count == 2 && scans == 1)
        let unchanged = Session(store: store, catalog: warm.apps, preferences: prefs,
                                cache: cache, previewLayout: warm.previewLayout) { _, _ in }
        let indexBefore = unchanged.appIndex
        let versionBefore = unchanged.contentVersion
        var redraws = 0
        let listener = unchanged.objectWillChange.sink { redraws += 1 }
        unchanged.rescan = { catalog }
        unchanged.refreshIfNeeded()
        await unchanged.scanTask?.value
        unchanged.refreshIfNeeded()
        listener.cancel()
        try check("Подтверждённый каталог сохраняет сетку, индекс и минутный интервал обновления",
                  unchanged.scanTask == nil && indexBefore === unchanged.appIndex &&
                  versionBefore == unchanged.contentVersion && redraws == 0)
        let s = Session(store: store, catalog: warm.apps, preferences: prefs,
                        cache: cache, previewLayout: warm.previewLayout) { _, _ in }
        try check("Предпросмотр сохраняет избранное, скрытые программы и оба файла",
                  try s.favoriteIDs == [catalog[0].id] && s.children(Layout.rare) == [catalog[1].id] &&
                  Data(contentsOf: store.file) == layout && Data(contentsOf: dates) == history)
        s.rescan = { [catalog[0], extra] }
        s.reset(checkForUpdates: true)
        let pending = s.scanTask
        try check("Проверка каталога отложена до отображения окна",
                  pending != nil && s.apps[extra.id] == nil && s.apps[catalog[1].id] != nil)
        s.query = "Alpha"
        s.begin(.create(parent: Layout.home, items: []))
        s.draft = "Черновик"
        await pending?.value
        try check("Скан заменяет устаревшие значки, сохраняя ввод, избранное и место удалённого",
                  s.apps[extra.id] != nil && s.apps[catalog[1].id] == nil &&
                  s.layout.contents[Layout.rare] == [catalog[1].id] && s.favoriteIDs == [catalog[0].id] &&
                  s.draft == "Черновик" && s.query == "Alpha" && s.selection == catalog[0].id)
        CatalogCache.flush()
        try check("Новый снимок включает установленное приложение", start().apps.map(\.id) == [catalog[0].id, extra.id])
        s.cancel()
        s.reset()
        let index = s.appIndex
        let version = s.contentVersion
        var changes = 0
        let observer = s.objectWillChange.sink { changes += 1 }
        s.rescan = {
            var changed = catalog[0]
            changed.lastUsed = Date()
            return [changed, extra]
        }
        s.refreshIfNeeded(now: .distantFuture)
        await s.scanTask?.value
        observer.cancel()
        try check("Обновление даты не перестраивает индекс и не перерисовывает Главную",
                  s.apps[catalog[0].id]?.lastUsed != nil && index === s.appIndex &&
                  s.contentVersion == version && changes == 0)
        s.query = "Gamma"
        s.rescan = {
            var renamed = extra
            renamed.names["es"] = "Prueba"
            return [catalog[0], renamed]
        }
        s.refreshIfNeeded(now: .distantFuture)
        await s.scanTask?.value
        s.query = "Prueba"
        try check("Новый перевод перестраивает индекс и сразу находится", s.appIndex !== index && s.selection == extra.id)
        let oldIndex = s.appIndex
        s.preferences.language = .ru
        try check("Смена языка пересчитывает приоритет названий", s.appIndex !== oldIndex && s.label(extra.id) == "Тест three")
        CatalogCache.flush()
        let savedLayout = try Data(contentsOf: store.file)
        var wrong = entries[0]
        wrong["bundle"] = "another.application"
        for (name, value) in [("дубликат", [entries[0],entries[0]]), ("подмена", [wrong]), ("пустой", [])] {
            var bad = snapshot
            bad["entries"] = value
            try JSONSerialization.data(withJSONObject: bad).write(to: cache.file)
            try check("Кеш · \(name) · переход на полное чтение", start().previewLayout == nil)
        }
        var incompatible = snapshot
        incompatible["version"] = 999
        try JSONSerialization.data(withJSONObject: incompatible).write(to: cache.file)
        try check("Неизвестный формат кеша игнорируется", start().previewLayout == nil)
        incompatible = snapshot
        incompatible["language"] = "invalid"
        try JSONSerialization.data(withJSONObject: incompatible).write(to: cache.file)
        try check("При изменении языка системы требуется повторное сканирование", start().previewLayout == nil)
        let linkTarget = root.appendingPathComponent("alternate.json")
        try bytes.write(to: linkTarget)
        try FileManager.default.removeItem(at: cache.file)
        try FileManager.default.createSymbolicLink(at: cache.file, withDestinationURL: linkTarget)
        try check("Символическая ссылка вместо кеша отклоняется", start().previewLayout == nil)
        try FileManager.default.removeItem(at: cache.file)
        try Data("invalid".utf8).write(to: cache.file)
        try check("Повреждённый кеш безопасно игнорируется", start().previewLayout == nil)
        try check("Непригодный кеш не переписывает пользовательскую раскладку",
                  try Data(contentsOf: store.file) == savedLayout)
    }
}

import Foundation

@MainActor @main
struct SmartTests {
    private static var total = 0

    static func check(_ message: String, _ condition: Bool) {
        precondition(condition, message)
        total += 1
        print("✓ \(message)")
    }

    static func main() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("apsio-smart-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = Store(directory: dir)
        let now = Date()
        func ago(_ days: Int) -> Date { now.addingTimeInterval(-Double(days) * 86_400) }
        func app(_ name: String, _ age: Int?, _ usage: Int?, root: String = "/Applications") -> Installed {
            Installed(url: URL(fileURLWithPath: "\(root)/\(name).app"), bundle: "org.test.\(name)",
                      name: name, added: age.map(ago), lastUsed: usage.map(ago))
        }
        let old = app("Old", 210, 125)
        let rare = app("Rare", 105, 37)
        let active = app("Running", 125, 100)
        let favorite = app("Favorite", 190, 110)
        let unknown = app("Unknown", 220, nil)
        let recent = app("New", 4, nil)
        let week = app("Week", 11, 103)
        let system = app("System", 3, nil, root: "/System/Applications")
        let current = app("Current", 110, 1)
        let apps = [old, rare, active, favorite, unknown, recent, week, system, current]
        var succeed = false
        let session = Session(store: store, catalog: apps) { _, done in done(succeed) }
        session.runningBundles = { [active.bundle] }
        session.pin(favorite.id)
        let layout = try Data(contentsOf: store.file)
        session.openSection(Layout.rare)
        check("Давно не открывались, самые старые первыми", session.items == [old.id, rare.id])
        check("Запущенная программа исключена даже со старой системной датой", !session.items.contains(active.id))
        check("Избранное со старой датой исключено", !session.items.contains(favorite.id))
        check("Дата неизвестна, подсказки нет", !session.items.contains(unknown.id) && session.dateLabel(unknown.id) == nil)
        check("Новые и недавно открытые в рекомендации не попадают",
              !session.items.contains(week.id) && !session.items.contains(current.id))
        session.preferences.rareDays = 90
        check("Порог в 90 дней", session.items == [old.id])
        session.preferences.rareDays = 30
        session.runningBundles = { [] }
        session.openSection(Layout.rare)
        check("После завершения можно вновь предложить программу", session.items == [old.id, active.id, rare.id])
        session.openSection(Session.recent)
        check("Установки по убыванию даты, системные исключены", session.items == [recent.id, week.id])
        session.preferences.recentDays = 7
        check("Период для новых независим", session.items == [recent.id] && session.preferences.rareDays == 30)
        session.activate(old.id)
        check("Ошибка запуска не меняет дату", session.suggestedIDs.contains(old.id))
        succeed = true
        session.activate(old.id)
        check("Успешный запуск обновляет подсказки", !session.suggestedIDs.contains(old.id))
        check("Раскладка и временные подборки независимы", try Data(contentsOf: store.file) == layout)
        let refreshed = Session(store: store, catalog: apps) { _, _ in }
        check("Запуск учтён после перезапуска", !refreshed.suggestedIDs.contains(old.id))
        refreshed.openDocuments = { _, _, done in done(true) }
        _ = refreshed.documents([dir.appendingPathComponent("note.txt")], to: rare.id)
        check("Успешная отправка документа учтена", !refreshed.suggestedIDs.contains(rare.id))
        var updated = apps
        updated[0].added = now
        updated[2] = app("Running", 1, 100, root: "/Applications/Tools")
        let fresh = app("JustInstalled", 200, nil)
        updated.append(fresh)
        refreshed.load(updated)
        check("Обновление и перенос не меняют дату, новая установка со старой датой файла обнаружена",
              refreshed.recentIDs == [fresh.id, recent.id, week.id])
        refreshed.move(fresh.id, into: Layout.rare)
        refreshed.move(updated[2].id, into: Layout.rare)
        check("Ручной список имеет приоритет над подборками",
              !refreshed.recentIDs.contains(fresh.id) && !refreshed.suggestedIDs.contains(updated[2].id))
        refreshed.go(Layout.rare)
        check("Ручной порядок доступен", refreshed.items == [fresh.id, updated[2].id])
        let suite = "local.projectresume.smart-tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        session.preferences.rareDays = 60
        session.preferences.save(to: defaults)
        let restored = Preferences(from: defaults)
        check("Оба периода сохранены", restored.recentDays == 7 && restored.rareDays == 60)
        defaults.set(-5, forKey: "rareDays")
        defaults.set(600, forKey: "recentDays")
        check("Невозможные периоды сбрасываются", Preferences(from: defaults) == Preferences())
        let historyStore = Store(directory: dir.appendingPathComponent("frequency"))
        let library = [active, current, old, favorite, rare]
        var accepted = false
        let live = Session(store: historyStore, catalog: library) { _, done in done(accepted) }
        live.insertSpace(before: current.id)
        live.begin(.create(parent: Layout.home, items: [favorite.id]))
        live.draft = "Pinned"
        live.submit()
        live.move(rare.id, into: Layout.rare)
        let manual = live.items
        let saved = try Data(contentsOf: historyStore.file)
        accepted = true
        live.activate(old.id)
        live.preferences.popularityDays = 7
        check("Включение не превращает старую дату в статистику", live.launchCount(old.id) == 0 && live.items == manual)
        accepted = false
        live.activate(old.id)
        check("Ошибка запуска не увеличивает частоту", live.launchCount(old.id) == 0)
        accepted = true
        let pair = manual.filter { live.apps[$0] != nil }
        guard let last = pair.last, let first = pair.first, pair.count == 3 else { throw Issue("Нет трёх значков на Главной") }
        live.activate(last)
        check("Популярное приложение передвинулось в первую ячейку приложения",
              live.items.first { live.apps[$0] != nil } == last && live.launchCount(last) == 1)
        live.activate(first)
        check("При равной частоте побеждает ручной порядок",
              live.items.filter { live.apps[$0] != nil } == [first, last, pair[1]])
        live.openDocuments = { _, _, done in done(true) }
        _ = live.documents([dir.appendingPathComponent("note.txt")], to: last)
        check("Успешная отправка документа считается одним открытием", live.launchCount(last) == 2)
        live.activate(rare.id)
        live.activate(favorite.id)
        check("Скрытые приложения и содержимое папок остаются там же",
              !live.items.contains(rare.id) && !live.items.contains(favorite.id) && !live.canArrange)
        check("Папки и пустые места не сдвигаются", manual.indices.allSatisfy {
            live.apps[manual[$0]] != nil || live.items[$0] == manual[$0]
        })
        live.preferences.save(to: defaults)
        let reload = Session(store: historyStore, catalog: library, preferences: Preferences(from: defaults)) { _, done in done(true) }
        check("Частота и окно времени сохранены", reload.items == live.items && reload.launchCount(last) == 2 &&
              reload.preferences.popularityDays == 7)
        reload.go(Session.all)
        check("Все приложения сохраняют алфавитный порядок", reload.items == reload.sorted.map(\.id))
        reload.go(Layout.home)
        reload.preferences.popularityDays = 0
        reload.activate(first)
        let after = try Data(contentsOf: historyStore.file)
        check("Отключение возвращает ручной порядок без перезаписи сетки", reload.items == manual && saved == after && reload.canArrange)
        reload.preferences.popularityDays = 14
        check("Когда сортировка выключена, запуски не добавляются", reload.launchCount(first) == 1)
        defaults.set(8, forKey: "popularityDays")
        check("Неизвестный период даёт ручной режим", Preferences(from: defaults).popularityDays == 0)

        // Use one unchanged history to verify that each rolling window elects a different app.
        let periods = Store(directory: dir.appendingPathComponent("periods"))
        let trio = [old, current, active]
        let seed = Session(store: periods, catalog: trio) { _, _ in }
        let trioManual = seed.items
        let baseline = try Data(contentsOf: periods.file)
        var events = AppDates(store: periods)
        for day in [26, 24, 21, 19] { events.opened(old, at: ago(day), count: true) }
        for day in [13, 11, 9] { events.opened(current, at: ago(day), count: true) }
        for day in [6, 2] { events.opened(active, at: ago(day), count: true) }
        let rankings = Session(store: periods, catalog: trio) { _, _ in }
        check("Сохранённые события не включают сортировку сами", !rankings.homeSorted && rankings.items == trioManual)
        for (window, winner) in [(7, active), (14, current), (30, old)] {
            rankings.preferences.popularityDays = window
            check("Лидер за \(window) дней — \(winner.name)", rankings.items.first == winner.id)
        }
        rankings.updatePopularity(now: now.addingTimeInterval(10 * 86_400))
        check("После сдвига окна лидер сменился без новых открытий", rankings.items.first == current.id)
        rankings.updatePopularity(now: now.addingTimeInterval(31 * 86_400))
        check("После истечения всех событий восстановлен ручной порядок", rankings.items == trioManual)
        let untouched = try Data(contentsOf: periods.file)
        check("Смена лидеров не меняет файл раскладки", untouched == baseline)
        rankings.go(Layout.home)
        rankings.move(old.id, into: Layout.rare)
        check("Убранное с Главной приложение исчезает из сортировки сразу",
              rankings.items.first == current.id && !rankings.items.contains(old.id) && rankings.launchCount(old.id) == 4)

        // Exercise the sliding cutoff precisely, including an event on its lower bound.
        var cache = AppDates(store: historyStore)
        let boundary = now.addingTimeInterval(60 * 86_400)
        for days in [31, 30, 20, 14, 9, 7, 5, 1, 0] {
            cache.opened(old, at: boundary.addingTimeInterval(-Double(days) * 86_400), count: true)
        }
        check("Точные границы окна 7, 14 и 30 дней",
              cache.counts(days: 7, now: boundary)[old.bundle] == 3 &&
              cache.counts(days: 14, now: boundary)[old.bundle] == 5 &&
              cache.counts(days: 30, now: boundary)[old.bundle] == 7)
        check("Сдвиг окна удаляет старые запуски без сброса всей статистики",
              cache.counts(days: 7, now: boundary.addingTimeInterval(2 * 86_400))[old.bundle] == 2 &&
              cache.counts(days: 7, now: boundary.addingTimeInterval(8 * 86_400)).isEmpty)
        let later = boundary.addingTimeInterval(31 * 86_400)
        cache.observe(library, now: later)
        check("Лишние записи удалены с диска", AppDates(store: historyStore).counts(days: 30, now: boundary).isEmpty)
        print("Smart OK — \(total)")
    }
}

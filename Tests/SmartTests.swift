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
        print("Smart OK — \(total)")
    }
}

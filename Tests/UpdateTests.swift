import Foundation

// No network. Supply a controlled GitHub response and a private preferences suite.
@main @MainActor
struct UpdateTests {
    private static var total = 0

    static func check(_ message: String, _ condition: @autoclosure () throws -> Bool) rethrows {
        let ok = try condition()
        precondition(ok, message)
        total += 1
        print("✓ \(message)")
    }

    private static func waitForResult(_ checker: UpdateChecker) async throws {
        for _ in 0..<100 where checker.status == .checking {
            try await Task.sleep(for: .milliseconds(5))
        }
        check("Проверка завершилась", checker.status != .checking)
    }

    static func main() async throws {
        let now = Date()
        let newer = Release("v0.10.0")!
        check("Числовое сравнение версий", newer.isNewer(than: "0.9.9") &&
              !newer.isNewer(than: "1.0") && !newer.isNewer(than: "0.10"))
        check("Совпадение и неизвестная локальная версия не создают уведомление",
              !newer.isNewer(than: "0.10.0") && !newer.isNewer(than: ""))
        check("Только числовые теги стабильных выпусков",
              ["", ".", "v", "1.2.3-beta", "+5", "1.0/../", "1.02", "1.2.", "1.2.3.4",
               "2.0?ref=test", "1.2%2F3", "１.０", "1.2.3456789012"].allSatisfy { Release($0) == nil })
        let json = #"{"tag_name":"v0.10.0","draft":false,"prerelease":false,"html_url":"https://github.com/rayout/apsio/releases/tag/v0.10.0"}"#
        try check("Ссылка ведёт на точную страницу официального релиза",
                  Release.decode(Data(json.utf8)).page.absoluteString == "https://github.com/rayout/apsio/releases/tag/v0.10.0")
        for (key, value) in [("draft", "true"), ("prerelease", "true")] {
            let replaced = json.replacingOccurrences(of: "\"\(key)\":false", with: "\"\(key)\":\(value)")
            check("Отклонён \(key)", (try? Release.decode(Data(replaced.utf8))) == nil)
        }
        check("Игнорируются посторонняя ссылка и битый JSON",
              (try? Release.decode(Data(json.replacingOccurrences(of: "github.com", with: "example.com").utf8))) == nil &&
              (try? Release.decode(Data("no".utf8))) == nil)
        check("Сутки между фоновыми запросами",
              UpdateChecker.delay(since: nil, now: now) == 0 &&
              UpdateChecker.delay(since: now.addingTimeInterval(-86399), now: now) == 1 &&
              UpdateChecker.delay(since: now.addingTimeInterval(-86400), now: now) == 0 &&
              UpdateChecker.delay(since: now.addingTimeInterval(3600), now: now) == 0)

        let suite = "local.projectresume.release-tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var requests = 0
        var response: Release? = newer
        func checker(_ version: String = "0.4.1") -> UpdateChecker {
            UpdateChecker(defaults: defaults, installed: version) {
                requests += 1
                guard let response else { throw URLError(.notConnectedToInternet) }
                return response
            }
        }
        let first = checker()
        first.setAutomatic(false)
        check("По умолчанию нет сетевых запросов", requests == 0 && first.status == .idle && !first.unread)
        first.setAutomatic(true)
        first.checkNow()
        try await waitForResult(first)
        check("Фоновая и одновременная ручная проверка не дублируют запрос",
              requests == 1 && first.available == newer && first.unread && first.lastChecked != nil)
        first.setAutomatic(false)
        let reopened = checker()
        reopened.setAutomatic(true)
        check("Перезапуск сохраняет точку и суточный интервал",
              reopened.unread && reopened.available == newer && reopened.status == .available && requests == 1)
        reopened.markSeen()
        check("После просмотра точка скрыта, ссылка осталась", !reopened.unread && checker().available == newer && !checker().unread)
        reopened.checkNow()
        try await waitForResult(reopened)
        check("Ручная проверка в тот же день не повторяет уведомление", requests == 2 && !reopened.unread)
        response = Release("v1.0.0")
        reopened.checkNow()
        try await waitForResult(reopened)
        check("Следующее обновление получает свою точку", reopened.unread && reopened.available == response)
        check("После установки сообщение исчезло", checker("1.0.0").available == nil && !checker("1.0.0").unread)
        reopened.setAutomatic(false)
        response = nil
        let last = reopened.lastChecked
        reopened.checkNow()
        try await waitForResult(reopened)
        check("Проверка вручную без автоматики и без сети сохраняет известный релиз",
              reopened.status == .failed && reopened.lastChecked == last && reopened.available?.version == "1.0.0")
        response = Release("v0.4.1")
        reopened.checkNow()
        try await waitForResult(reopened)
        check("Нет точки для текущей версии", reopened.status == .current && !reopened.unread && reopened.available == nil)
        defaults.set(now.addingTimeInterval(-90_000), forKey: "releaseAttempt")
        let cancelling = checker()
        response = newer
        cancelling.setAutomatic(true)
        check("Просроченная проверка запущена", cancelling.status == .checking)
        cancelling.setAutomatic(false)
        await Task.yield()
        check("Выключение отменяет незавершённый запрос", cancelling.status != .checking && checker().available == nil)
        print("Updates OK — \(total)")
    }
}

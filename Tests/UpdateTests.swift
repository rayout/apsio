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

    private static func checkNotes(_ release: Release) throws -> Data {
        let info = try Data(contentsOf: URL(fileURLWithPath: "Resources/Info.plist"))
        let plist = try PropertyListSerialization.propertyList(from: info, format: nil) as! [String: Any]
        let current = Release(plist["CFBundleShortVersionString"] as! String)!
        let path = "ReleaseNotes/\(current.version).json"
        let file = try Data(contentsOf: URL(fileURLWithPath: path))
        check("У текущей сборки есть корректные описания на всех языках в \(path)",
              ReleaseNotes.decode(file, for: current)?.complete == true)
        check("Описания берём только из официального репозитория без параметров языка",
              release.notesURL.absoluteString == "https://raw.githubusercontent.com/rayout/apsio/main/ReleaseNotes/0.10.0.json")
        let translations = ["ru": ["Поиск стал быстрее.", "Добавлены группы."], "en": ["Faster search."],
                            "es": ["Búsqueda más rápida."], "de": ["Schnellere Suche."]]
        let encoded = try JSONEncoder().encode(ReleaseNotes(version: release.version, highlights: translations))
        check("Разобраны все переводы", ReleaseNotes.decode(encoded, for: release)?.highlights == translations)
        let mixedTypes = Data(#"{"version":"0.10.0","highlights":{"de":42,"en":["Faster search."]}}"#.utf8)
        check("Некорректный тип одного перевода не ломает остальные",
              ReleaseNotes.decode(mixedTypes, for: release)?.highlights == ["en": ["Faster search."]])
        check("Нельзя подменить версию или показать повреждённый файл",
              ReleaseNotes.decode(encoded, for: Release("v0.9.9")!) == nil &&
              ReleaseNotes.decode(Data("not json".utf8), for: release) == nil &&
              ReleaseNotes.decode(encoded + Data(repeating: 32, count: ReleaseNotes.byteLimit), for: release) == nil)
        for invalid in [[], [""], ["  "], ["a","b","c","d"], ["a","a"], ["a\nb"], ["a\u{202e}b"],
                        [String(repeating: "а", count: 97)]] {
            let mixed = ReleaseNotes(version: release.version, highlights: ["ru": invalid, "en": ["OK"], "xx": ["x"]])
            let partial = ReleaseNotes.decode(try JSONEncoder().encode(mixed), for: release)
            check("Ошибочный перевод не скрывает корректный", partial?.highlights == ["en": ["OK"]] && partial?.complete == false)
        }
        return encoded
    }

    static func main() async throws {
        let now = Date()
        let newer = Release("v0.10.0")!
        let translations = try checkNotes(newer)
        let reset = Int(now.timeIntervalSince1970) + 600
        let headers = ["x-ratelimit-remaining": "0", "x-ratelimit-reset": String(reset)]
        let limited = HTTPURLResponse(url: newer.page, statusCode: 403, httpVersion: nil, headerFields: headers)!
        let forbidden = HTTPURLResponse(url: newer.page, statusCode: 403, httpVersion: nil, headerFields: nil)!
        let limitedError = GitHubReleases.RateLimit(limited, now: now)!
        check("Лимит GitHub отличим от обычного запрета и устаревшей даты",
              limitedError.reset.timeIntervalSince1970 == Double(reset) &&
              GitHubReleases.RateLimit(forbidden) == nil &&
              GitHubReleases.RateLimit(limited, now: now.addingTimeInterval(601)) == nil)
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
        var summaryRequests = 0
        var nextSummary: Data? = translations
        var response: Release? = newer
        func checker(_ version: String = "0.4.1") -> UpdateChecker {
            UpdateChecker(defaults: defaults, installed: version, fetch: {
                requests += 1
                guard let response else { throw URLError(.notConnectedToInternet) }
                return response
            }, fetchNotes: { _ in
                summaryRequests += 1
                guard let nextSummary else { throw URLError(.fileDoesNotExist) }
                return nextSummary
            })
        }
        let first = checker()
        first.setAutomatic(false)
        check("По умолчанию нет сетевых запросов", requests == 0 && summaryRequests == 0 && first.status == .idle && !first.unread)
        first.setAutomatic(true)
        first.checkNow()
        try await waitForResult(first)
        check("Фоновая и одновременная ручная проверка не дублируют запрос",
              requests == 1 && summaryRequests == 1 && first.available == newer && first.unread && first.lastChecked != nil)
        check("Переключение языка не требует сети и не подставляет чужой перевод",
              first.highlights(in: "ru").count == 2 && first.highlights(in: "de") == ["Schnellere Suche."] &&
              first.highlights(in: "fr").isEmpty && summaryRequests == 1)
        first.setAutomatic(false)
        let reopened = checker()
        reopened.setAutomatic(true)
        check("Перезапуск сохраняет точку и суточный интервал",
              reopened.unread && reopened.available == newer && reopened.status == .available && requests == 1 &&
              reopened.highlights(in: "es") == ["Búsqueda más rápida."] && summaryRequests == 1)
        reopened.markSeen()
        check("После просмотра точка скрыта, ссылка осталась", !reopened.unread && checker().available == newer && !checker().unread)
        reopened.checkNow()
        try await waitForResult(reopened)
        check("Ручная проверка не повторяет уведомление и не загружает описание заново",
              requests == 2 && summaryRequests == 1 && !reopened.unread)
        response = nil
        reopened.checkNow()
        try await waitForResult(reopened)
        check("Без сети доступны все сохранённые переводы", reopened.status == .failed &&
              reopened.notes == first.notes && checker().notes?.complete == true && summaryRequests == 1)
        let throttled = UpdateChecker(defaults: defaults, installed: "0.4.1", fetch: {
            throw limitedError
        }, fetchNotes: { _ in fatalError("Запрос описания при исчерпанном лимите") })
        throttled.checkNow()
        try await waitForResult(throttled)
        check("Лимит GitHub не скрывает сохранённые пункты",
              throttled.status == .rateLimited(limitedError.reset) && throttled.notes == first.notes && !throttled.unread)
        response = Release("v1.0.0")
        nextSummary = nil
        reopened.checkNow()
        try await waitForResult(reopened)
        check("Следующее обновление получает свою точку", reopened.unread && reopened.available == response)
        check("Нет файла перевода — есть ссылка, старые тексты очищены",
              reopened.status == .available && reopened.notes == nil && checker().notes == nil &&
              defaults.data(forKey: "releaseNotes") == nil && summaryRequests == 2)
        reopened.markSeen()
        nextSummary = try JSONEncoder().encode(ReleaseNotes(version: "1.0.0", highlights: ["ru": ["Новые папки."]]))
        reopened.checkNow()
        try await waitForResult(reopened)
        check("Появившийся перевод виден без новой точки и без подмены другого языка",
              reopened.highlights(in: "ru") == ["Новые папки."] && reopened.highlights(in: "es").isEmpty &&
              !reopened.unread && summaryRequests == 3)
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
        check("Для текущей версии нет точки и запроса описания", reopened.status == .current &&
              !reopened.unread && reopened.available == nil && reopened.notes == nil && summaryRequests == 3)
        defaults.set(now.addingTimeInterval(-90_000), forKey: "releaseAttempt")
        let cancelling = checker()
        response = newer
        cancelling.setAutomatic(true)
        check("Просроченная проверка запущена", cancelling.status == .checking)
        cancelling.setAutomatic(false)
        await Task.yield()
        check("Выключение отменяет незавершённый запрос", cancelling.status != .checking && checker().available == nil)

        var delayed: CheckedContinuation<Data, Never>?
        defaults.removeObject(forKey: "releaseAttempt")
        let pending = UpdateChecker(defaults: defaults, installed: "0.4.1", fetch: {
            newer
        }, fetchNotes: { _ in
            await withCheckedContinuation { delayed = $0 }
        })
        pending.setAutomatic(true)
        for _ in 0..<100 where delayed == nil { try await Task.sleep(for: .milliseconds(5)) }
        check("Пока загружается описание, уже видна ссылка на официальный релиз",
              delayed != nil && pending.available == newer && pending.notes == nil)
        pending.setAutomatic(false)
        delayed?.resume(returning: translations)
        await Task.yield()
        check("Отменённая загрузка описания не записывает запоздалый результат",
              pending.status == .available && pending.notes == nil && checker().notes == nil)
        print("Updates OK — \(total)")
    }
}

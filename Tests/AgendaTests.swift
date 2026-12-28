import Foundation

@MainActor
private final class FakeAgenda: CalendarProviding, AgendaReading {
    var status = CalendarAccess.notDetermined
    var grantedRequests = 0
    var readers = 0
    var calls: [DateInterval] = []
    var failing = false
    var paused = false
    var continuation: CheckedContinuation<Void, Never>?

    func access() -> CalendarAccess { status }
    func requestAccess() async throws { grantedRequests += 1 }
    func makeReader() -> any AgendaReading { readers += 1; return self }
    func load(in interval: DateInterval, calendar: Calendar) async throws -> CalendarAgenda {
        calls.append(interval)
        if paused { await withCheckedContinuation { continuation = $0 } }
        if failing { throw Issue("fixture") }
        return CalendarAgenda(events: [], in: interval, calendar: calendar)
    }
}

extension CoreTests {
    static func agendaTests() async throws {
        let suite = "local.projectresume.tests.agenda." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var prefs = Preferences(from: defaults)
        try check("Показ событий по умолчанию выключен", !prefs.showCalendarEvents)
        prefs.showCalendarEvents = true
        prefs.save(to: defaults)
        try check("После перезапуска сохраняется только выбор пользователя", Preferences(from: defaults) == prefs)
        Preferences().save(to: defaults)
        try check("Сброс отключает события", !Preferences(from: defaults).showCalendarEvents)

        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich")!
        let locale = Locale(identifier: "ru")
        func date(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour, minute: minute))!
        }
        let march = CalendarMonth(containing: date(3, 10), today: date(3, 10), locale: locale, calendar: calendar)!
        let april = CalendarMonth(containing: date(4, 12), today: date(3, 10), locale: locale, calendar: calendar)!
        let range = march.visibleInterval!
        try check("Запрос охватывает только видимые даты и включает 29 февраля", range.start == date(2, 26) &&
                  range.end == date(4, 1) && march.date(at: 3) == date(2, 29) && march.date(at: -1) == nil &&
                  march.date(at: 35) == nil && march.date(at: 34) == date(3, 31))
        func event(_ title: String, _ a: Date, _ b: Date, _ color: Int? = nil, allDay: Bool = false) -> AgendaEvent {
            AgendaEvent(title: title, start: a, end: b, allDay: allDay, rgb: color)
        }
        let overnight = event("Ночь", date(3, 30, 21), date(3, 31, 4), 1)
        let long = event("Поездка", date(3, 28), date(3, 31), 2, allDay: true)
        let single = event("Один день", date(3, 31), date(4, 1), 2, allDay: true)
        let meeting = event("Встреча", date(3, 31, 9), date(3, 31, 10), 1)
        let brief = event("Точка", date(3, 31, 12), date(3, 31, 12), 3)
        let latest = event("До полуночи", date(3, 31, 21), date(4, 1), 4)
        let sample = [brief, latest, long, single, overnight, meeting,
                      event("Отрицательная длина", date(3, 31, 20), date(3, 31, 19)),
                      event("До", date(2, 20), range.start),
                      event("После", range.end, date(4, 3)),
                      event("Граница", range.start, range.start)]
        let data = CalendarAgenda(events: sample, in: range, calendar: calendar)
        let last = data.days[date(3, 31)]!
        try check("Однодневные, ночные и мгновенные события упорядочены, весь день первым",
                  last.events == [single, overnight, meeting, brief, latest])
        try check("Дни перевода часов считаются по местным датам, конечная полночь исключена",
                  data.days[date(3, 30)]?.events == [long, overnight] && data.days[date(4, 1)] == nil &&
                  data.days[date(3, 28)]?.events == [long] && data.days[date(3, 29)]?.events == [long] &&
                  date(4, 1).timeIntervalSince(date(3, 31)) == 23 * 3600)
        try check("Границы выборки не добавляют соседних встреч",
                  data.days[range.start]?.events.map(\.title) == ["Граница"] && data.days.count == 5)
        try check("Не больше трёх точек разных цветов, список без потерь", last.dots == [2, 1, 3] && last.events.count == 5)
        try check("Текущая встреча подсвечивается ровно до её окончания",
                  meeting.isCurrent(at: meeting.start) && !meeting.isCurrent(at: meeting.end) &&
                  !single.isCurrent(at: date(3, 31, 5)))
        let autumn = CalendarMonth(containing: date(10, 4), today: date(10, 4), locale: locale, calendar: calendar)!
        let fall = CalendarAgenda(events: [event("Осень", date(10, 27), date(10, 28), nil, allDay: true)],
                                  in: autumn.visibleInterval!, calendar: calendar)
        try check("День длительностью 25 часов не удваивает событие", fall.days.count == 1 &&
                  fall.days[date(10, 27)]?.events.count == 1 && fall.days[date(10, 27)]?.dots.count == 1)
        for lang in [Language.ru, .en, .es, .de] {
            let strings = Strings(lang)
            try check("Подписи ночных событий и событий на весь день · " + lang.rawValue,
                      single.timeLabel(day: date(3, 31), calendar: calendar, strings: strings) == strings.text(.agendaAllDay) &&
                      overnight.timeLabel(day: date(3, 31), calendar: calendar, strings: strings).hasPrefix(strings.text(.agendaUntil)) &&
                      overnight.timeLabel(day: date(3, 30), calendar: calendar, strings: strings).hasPrefix(strings.text(.agendaFrom)))
        }
        let fixture = FakeAgenda()
        let model = AgendaModel(provider: fixture)
        for state in [CalendarAccess.notDetermined, .writeOnly, .denied, .restricted] {
            fixture.status = state
            model.load(march)
        }
        try check("Без полного доступа нет запроса, чтения или создания хранилища",
                  fixture.calls.isEmpty && fixture.readers == 0 && fixture.grantedRequests == 0)
        func wait(_ done: () -> Bool) async throws {
            for _ in 0..<100 {
                if done() { return }
                try await Task.sleep(for: .milliseconds(5))
            }
            throw Issue("Истекло время ожидания тестового календаря")
        }
        fixture.status = .full
        fixture.paused = true
        model.load(march)
        try await wait { fixture.continuation != nil }
        fixture.paused = false
        model.load(april)
        try await wait { if case .ready = model.phase { return true }; return false }
        fixture.continuation?.resume()
        fixture.continuation = nil
        await Task.yield()
        guard case .ready(let page) = model.phase else { throw Issue("Нет расписания") }
        try check("Поздний ответ марта не перезаписывает апрель", page.interval == april.visibleInterval &&
                  fixture.readers == 1 && fixture.calls == [range, april.visibleInterval!])
        for _ in 0..<5 { model.load(april, coalesce: true) }
        try await wait { fixture.calls.count > 2 }
        try check("Серия изменений приводит к одному обновлению", fixture.calls.count == 3)
        fixture.failing = true
        model.load(march)
        try await wait { if case .failed = model.phase { return true }; return false }
        try check("Ошибка чтения отличается от пустого дня", fixture.calls.count == 4)
        fixture.failing = false
        fixture.paused = true
        model.load(march)
        try await wait { fixture.continuation != nil }
        fixture.status = .denied
        fixture.continuation?.resume()
        fixture.continuation = nil
        try await wait { if case .inactive = model.phase { return true }; return false }
        try check("Отзыв разрешения во время загрузки очищает результат", fixture.calls.count == 5)
        fixture.status = .full
        model.load(march)
        try await wait { fixture.continuation != nil }
        model.clear()
        fixture.continuation?.resume()
        fixture.continuation = nil
        await Task.yield()
        guard case .inactive = model.phase else { throw Issue("После закрытия остались события") }
        try check("Закрытие отменяет публикацию результата и освобождает источник", fixture.readers == 2)
    }
}

import AppKit
import EventKit
import SwiftUI
import Carbon.HIToolbox

// A synthetic reader is compiled only into the isolated testing bundle.
// No test code queries the user's real calendars or displays a TCC prompt.
@MainActor
final class CalendarFixture: CalendarProviding, AgendaReading {
    var status = CalendarAccess.notDetermined
    var decision = CalendarAccess.full
    var requests = 0
    var reads = 0
    var failed = false
    var extra = false
    var current = Date()
    func access() -> CalendarAccess { status }
    func requestAccess() async throws {
        requests += 1
        status = decision
    }
    func makeReader() -> any AgendaReading { self }

    func load(in interval: DateInterval, calendar: Calendar) async throws -> CalendarAgenda {
        reads += 1
        if failed { throw Issue("Unavailable test calendar") }
        let today = calendar.startOfDay(for: current)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }
        func time(_ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: today)!
        }
        let blue = 0x59ADFF, lilac = 0xBD8AFE, peach = 0xFF935C
        var sample: [AgendaEvent] = [
            AgendaEvent(title: "Выставка дизайна", start: today, end: day(1), allDay: true, rgb: lilac),
            AgendaEvent(title: "План на неделю", start: time(9, 30), end: time(10), allDay: false, rgb: blue),
            AgendaEvent(title: "Обед с друзьями", start: time(13), end: time(14), allDay: false, rgb: peach),
            AgendaEvent(title: "Обсуждение макетов", start: time(15, 30), end: time(16, 30), allDay: false, rgb: blue)
        ]
        for offset in [-25, -23, -22, -19, -15, -12, -9, -8, -5, -4, -2, 1, 4, 5, 9, 11, 16, 19, 21, 22, 24] {
            let color = [lilac, peach, blue][abs(offset) % 3]
            sample.append(AgendaEvent(title: "Прогулка", start: day(offset).addingTimeInterval(36000),
                                      end: day(offset).addingTimeInterval(39600), allDay: false, rgb: color))
            if offset % 4 == 0 {
                sample.append(AgendaEvent(title: "Билеты в театр", start: day(offset).addingTimeInterval(68400),
                                          end: day(offset).addingTimeInterval(75600), allDay: false, rgb: peach))
            }
        }
        if extra {
            for hour in 17...23 {
                sample.append(AgendaEvent(title: "Обсуждение нового макета интерфейса и прототипа приложения",
                                          start: time(hour), end: time(hour, 35), allDay: false, rgb: peach))
            }
        }
        return CalendarAgenda(events: sample, in: interval, calendar: calendar)
    }
}

struct CalendarProbe: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        WindowTests.popoverView = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) { WindowTests.popoverView = nsView }
}

extension WindowTests {
    static weak var popoverView: NSView?
    static var calendarRow: CGRect?
    static var eventSwitch: CGRect?
    static var connectEvents: CGRect?
    static var selectedDay: Date?
    static var agendaGear: CGRect?
    static var agendaRetry: CGRect?
    static var dayButtons: [Date: CGRect] = [:]
    static var visibleEvents: [AgendaEvent] = []
    static weak var presentedModel: AgendaModel?

    private static func popupKey(_ code: Int, character: String) async throws {
        guard let panel = popoverView?.window, panel.isVisible, !(panel is LauncherWindow),
              let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                        timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: panel.windowNumber, context: nil,
                                        characters: character, charactersIgnoringModifiers: character,
                                        isARepeat: false, keyCode: UInt16(code))
        else { throw Issue("Нет окна для проверки клавиш календаря") }
        panel.sendEvent(key)
        await settle()
    }

    private static func popupClick(_ frame: CGRect?, line: Int = #line) async throws {
        guard let view = popoverView, let window = view.window, let frame, !frame.isEmpty,
              window.isVisible, !(window is LauncherWindow) else { throw Issue("Нет цели календаря · \(line)") }
        let point = view.convert(CGPoint(x: frame.midX, y: view.isFlipped ? frame.midY : view.bounds.height - frame.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let input = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                                timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil,
                                                eventNumber: 1, clickCount: 1, pressure: 1) else { throw Issue("Нет клика") }
            window.sendEvent(input)
        }
        await settle()
    }

    static func checkCalendarWindow(_ delegate: AppDelegate) async throws {
        let session = delegate.session!
        let window = delegate.window!
        let source = CalendarService.provider
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: source.current)
        let grid = session.layout
        session.preferences.motion.speed = .off
        session.preferences.desktop.accent = .lime
        session.preferences.compactHeader = true
        session.preferences.desktop.rows = 3
        session.preferences.theme = .dark
        session.go(Layout.home)
        for widget in [BoardWidget.week, .folders, .disks] { session.toggleWidget(widget) }
        guard let page = session.homePage else { throw Issue("Нет Главной") }
        session.setCompactWidgets(true, on: page.id)
        let home = try Data(contentsOf: store.homeFile)
        await settle()

        func popup(_ name: String) throws {
            guard let panel = popoverView?.window, panel.isVisible, panel !== window else { throw Issue("Нет поповера") }
            try snapshot(panel, name)
        }
        func open() async throws {
            guard let button = compactDate else { throw Issue("Не найдена кнопка даты") }
            try await click(button.midX, button.midY, in: window)
            await waitForWindow { monthPresented && popoverView?.window?.isVisible == true }
            try check("Дата открывает всплывающее окно", monthPresented && window.isVisible && requests.isEmpty)
        }
        func close() async throws {
            session.dismissCalendar.send()
            await waitForWindow { !monthPresented && window.isKeyWindow }
            try check("Закрытие календаря возвращает фокус", !monthPresented && window.isKeyWindow)
        }
        func toggle() async throws {
            guard let field = eventSwitch else { throw Issue("Нет переключателя прав") }
            try await click(field.midX, field.midY, in: window)
        }
        func change() async {
            NotificationCenter.default.post(name: .EKEventStoreChanged, object: nil)
            await settle()
        }

        try check("Права до выбора пользователя не запрашиваются", !session.preferences.showCalendarEvents &&
                  source.requests == 0 && source.reads == 0)
        try openCalendarInfo()
        try await open()
        try popup("AgendaOff")
        try check("Обычный месяц не обращается к событиям", source.requests == 0 && source.reads == 0 &&
                  (popoverView?.bounds.width ?? 999) < 300)
        try await popupClick(connectEvents)
        await waitForWindow { session.showingSettings && session.pane == .calendarEvents &&
                              eventSwitch != nil && !monthPresented && window.isKeyWindow }
        try check("Ссылка открывает объяснение прав до системного запроса",
                  session.settingsDetail && session.pane == .calendarEvents && source.requests == 0 && !monthPresented)
        try snapshot(window, "AgendaConsent")
        source.decision = .denied
        try await toggle()
        try check("Отказ не включает чтение", !session.preferences.showCalendarEvents && source.requests == 1 && source.reads == 0)
        try snapshot(window, "AgendaDenied")
        try await toggle()
        try check("Повторного запроса после отказа нет", source.requests == 1 && source.reads == 0)
        source.status = .notDetermined
        source.decision = .full
        await change()
        try await toggle()
        try check("Явное включение запоминает выбор, календарь пока не читается",
                  session.preferences.showCalendarEvents && Preferences(from: defaults).showCalendarEvents &&
                  source.requests == 2 && source.reads == 0)
        session.toggleSettings()
        await settle()
        try await open()
        await waitForWindow { visibleEvents.count == 4 }
        try popup("AgendaDark")
        try check("Открыты сегодняшние события, все четыре видны в расписании", selectedDay == today &&
                  visibleEvents.count == 4 && visibleEvents.first?.allDay == true && source.reads == 1 &&
                  (popoverView?.bounds.width ?? 0) > 500)
        let month = calendar.dateInterval(of: .month, for: today)!
        let empty = calendar.date(byAdding: .day, value: calendar.component(.day, from: today) > 4 ? -3 : 3, to: today)!
        try await popupClick(dayButtons[empty])
        try check("Щелчок по свободному дню меняет правую панель без запроса и запуска",
                  selectedDay == empty && visibleEvents.isEmpty && source.reads == 1 && requests.isEmpty)
        try popup("AgendaEmpty")
        try await popupKey(kVK_RightArrow, character: "\u{F703}")
        try check("Правая стрелка выбирает соседний день в календаре",
                  selectedDay == calendar.date(byAdding: .day, value: 1, to: empty) && requests.isEmpty)
        try await popupClick(monthButtons[1])
        try check("Следующий месяц загружает собственный диапазон", calendarStart == month.end && source.reads == 2)
        try await popupClick(monthButtons[0])
        try check("Сегодня возвращает события текущего месяца", selectedDay == today && visibleEvents.count == 4)
        source.extra = true
        await change()
        try check("Изменения календаря обновляют открытый день", visibleEvents.count == 11)
        try popup("AgendaBusy")
        source.failed = true
        await change()
        try check("При сбое показан повтор, старых событий нет", agendaRetry != nil && visibleEvents.isEmpty)
        source.failed = false
        source.extra = false
        try await popupClick(agendaRetry)
        try check("Повтор загрузки восстанавливает список", visibleEvents.count == 4)
        let reads = source.reads
        source.status = .denied
        await change()
        try check("После отзыва прав панель и данные скрыты без повторного запроса",
                  visibleEvents.isEmpty && source.reads == reads && source.requests == 2 &&
                  (popoverView?.bounds.width ?? 999) < 300)
        try await close()
        source.status = .full
        session.preferences.theme = .light
        session.preferences.language = .en
        await settle()
        try await open()
        try popup("AgendaLight")
        try check("Повторное открытие выбирает сегодня и использует уже выданное разрешение",
                  visibleEvents.count == 4 && selectedDay == today && source.requests == 2)
        try await popupClick(agendaGear)
        await waitForWindow { !monthPresented && window.isKeyWindow }
        try check("Шестерёнка ведёт к настройке", session.showingSettings && session.pane == .calendarEvents)
        try await toggle()
        let after = source.reads
        try check("Выключение действует даже при выданных правах", !session.preferences.showCalendarEvents &&
                  !Preferences(from: defaults).showCalendarEvents && source.status == .full)
        session.toggleSettings()
        await settle()
        try await open()
        try check("После отключения нет чтения, точек или списка", source.reads == after && visibleEvents.isEmpty &&
                  (popoverView?.bounds.width ?? 999) < 300)
        try await close()
        session.toggleSettings()
        await settle()
        try snapshot(window, "AgendaGeneral")
        guard let row = calendarRow else { throw Issue("Нет строки в основных настройках") }
        try await click(row.midX, row.midY, in: window)
        try check("Путь через основные настройки работает", session.pane == .calendarEvents)
        try await toggle()
        try check("Повторное включение использует выданное разрешение", session.preferences.showCalendarEvents &&
                  source.requests == 2 && source.reads == after)
        session.toggleSettings()
        await settle()
        let sameFile = try Data(contentsOf: store.homeFile) == home
        try check("События не меняют сетку, данные виджетов и историю запуска",
                  session.layout == grid && sameFile && requests.isEmpty)
        session.setCompactWidgets(false, on: page.id)
        await settle()
        guard let frame = calendarFrame else { throw Issue("Нет сетки в развернутом календаре") }
        try await click(frame.midX, frame.midY, in: window)
        await waitForWindow { monthPresented && visibleEvents.count == 4 }
        try check("Обычный виджет открывает то же расписание", monthPresented && visibleEvents.count == 4 && requests.isEmpty)
        let panel = popoverView?.window
        delegate.toggleLauncher()
        await waitForWindow { !monthPresented && visibleEvents.isEmpty }
        let cleared: Bool
        if let presentedModel, case .inactive = presentedModel.phase { cleared = true }
        else { cleared = presentedModel == nil }
        try check("Скрытие Apsio закрывает расписание и убирает данные",
                  cleared && panel?.isVisible != true && !window.isVisible)
        let previousReads = source.reads
        await change()
        try check("Скрытое окно не читает календарь после уведомлений", source.reads == previousReads)
        delegate.show()
        await waitForWindow { window.isKeyWindow && window.isVisible }
        await settle()
        await waitForWindow { !monthPresented && visibleEvents.isEmpty }
        try check("При следующем вызове Apsio список не всплывает сам",
                  !monthPresented && visibleEvents.isEmpty && source.reads == previousReads)
        try await click(frame.midX, frame.midY, in: window)
        await waitForWindow { monthPresented && visibleEvents.count == 4 }
        try check("После скрытия повторный клик открывает актуальное расписание",
                  monthPresented && visibleEvents.count == 4 && selectedDay == today && source.reads == previousReads + 1)
        try await popupKey(kVK_Escape, character: "\u{1B}")
        await waitForWindow { !monthPresented && window.isKeyWindow && !session.presentingCalendar }
        if monthPresented || !window.isKeyWindow || session.presentingCalendar {
            print("After Escape", monthPresented, window.isKeyWindow, session.presentingCalendar)
        }
        try check("Escape закрывает только календарь",
                  !monthPresented && window.isVisible && window.isKeyWindow && !session.presentingCalendar)
    }

    private static func openCalendarInfo() throws {
        try check("Строка объяснения прав присутствует в пакете",
                  Bundle.main.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") as? String != nil)
    }
}

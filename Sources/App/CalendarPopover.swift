import AppKit
import EventKit
import SwiftUI

struct InlineCalendar: View {
    @ObservedObject var session: Session
    let openCalendar: () -> Void
    @ViewState private var showing = false
    @ViewState private var start: Date?

    var body: some View {
        MonthWidget(session: session, strings: session.strings, tint: session.tint, framed: false,
                    showAgenda: session.preferences.showCalendarEvents ? show : nil,
                    openCalendar: openCalendar)
            .calendarPopover(session: session, presented: $showing, initial: start, openCalendar: openCalendar)
    }

    private func show(_ date: Date?) {
        start = date
        showing = true
    }
}

extension View {
    @MainActor
    func calendarPopover(session: Session, presented: Binding<Bool>, initial: Date? = nil,
                         openCalendar: @escaping () -> Void) -> some View {
        self.popover(isPresented: presented, arrowEdge: .bottom) {
            CalendarPopover(session: session, initial: initial, close: { presented.wrappedValue = false },
                            openCalendar: openCalendar)
                .environment(\.locale, Locale(identifier: session.strings.language.rawValue))
                .foregroundStyle(Theme.text).tint(session.tint)
                .onExitCommand { presented.wrappedValue = false }
                .onAppear { session.presentingCalendar = true }
                .onDisappear {
                    session.presentingCalendar = false
                    session.applyDeferredProfile()
                }
                #if WINDOW_TESTS
                .background(CalendarProbe().allowsHitTesting(false))
                .coordinateSpace(name: "AgendaPopup")
                #endif
        }
        .onReceive(session.dismissCalendar) { _ in
            session.presentingCalendar = false
            presented.wrappedValue = false
        }
        .onReceive(session.resetViewport) { _ in presented.wrappedValue = false }
        .onChange(of: session.presentation) { _, _ in presented.wrappedValue = false }
        .onChange(of: session.modal) { _, modal in if modal { presented.wrappedValue = false } }
    }
}

private struct CalendarPopover: View {
    @ObservedObject var session: Session
    let initial: Date?
    let close: () -> Void
    let openCalendar: () -> Void
    @ViewState private var permission: CalendarAccess?
    @ViewState private var revision = 0
    @ViewState private var closing = false

    private var allowed: Bool {
        session.preferences.showCalendarEvents && (permission ?? CalendarService.provider.access()) == .full
    }

    var body: some View {
        Group {
            if allowed {
                AgendaCalendar(session: session, initial: initial, revision: revision,
                               openCalendar: launch, settings: settings)
            } else {
                VStack(spacing: 4) {
                    MonthWidget(session: session, strings: session.strings, tint: session.tint, openCalendar: launch)
                        .frame(width: 270, height: 228)
                    Button(action: settings) {
                        HStack(spacing: 6) {
                            Image(systemName: "calendar.badge.clock")
                            Text(session.t(session.preferences.showCalendarEvents ? .calendarEvents : .calendarConnect))
                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                        }
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(session.tint)
                        .frame(width: 270, height: 28)
                    }
                    .buttonStyle(Press(radius: 9))
                    #if WINDOW_TESTS
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("AgendaPopup")) } action: { WindowTests.connectEvents = $0 }
                    #endif
                }
                .padding(6)
            }
        }
        .background(Theme.panel)
        .onAppear {
            closing = false
            if session.preferences.showCalendarEvents { permission = CalendarService.provider.access() }
        }
        .onReceive(session.dismissCalendar) { _ in closing = true }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged).receive(on: RunLoop.main)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in refresh() }
    }

    private func refresh() {
        guard !closing, session.preferences.showCalendarEvents else { return }
        permission = CalendarService.provider.access()
        revision &+= 1
    }

    private func launch() { close(); openCalendar() }

    private func settings() {
        close()
        // Let AppKit return focus from the popover before installing the editor.
        DispatchQueue.main.async { session.showCalendarSettings() }
    }
}

private struct AgendaCalendar: View {
    @ObservedObject var session: Session
    let initial: Date?
    let revision: Int
    let openCalendar: () -> Void
    let settings: () -> Void
    @StateObject private var model = AgendaModel(provider: CalendarService.provider)
    @ViewState private var chosen: Date?
    @ViewState private var useInitial = true
    @FocusState private var focused: Bool
    private var locale: Locale { Locale(identifier: session.strings.language.rawValue) }

    private struct Refresh: Equatable {
        let visible: DateInterval?
        let revision: Int
    }

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let now = tick.date
            let date = chosen ?? (useInitial ? initial : nil) ?? now
            if let month = CalendarMonth(containing: date, today: now, locale: locale) {
                let selected = month.calendar.startOfDay(for: date)
                HStack(spacing: 0) {
                    monthGrid(month, selected: selected, now: now)
                    Rectangle().fill(Theme.line).frame(width: 1)
                    AgendaList(session: session, month: month, selected: selected, now: now,
                               phase: model.phase, settings: settings, retry: { model.load(month) })
                        .frame(width: 256)
                        .background(Theme.surface.opacity(0.033))
                }
                .onChange(of: Refresh(visible: month.visibleInterval, revision: revision), initial: true) { old, new in
                    model.load(month, coalesce: old.visible == new.visible && old.revision != new.revision)
                }
                #if WINDOW_TESTS
                .onChange(of: selected, initial: true) { _, value in WindowTests.selectedDay = value }
                .onChange(of: month.start, initial: true) { _, value in WindowTests.calendarStart = value }
                #endif
            }
        }
        .frame(width: 543, height: 290)
        // SwiftUI can defer onDisappear when the host window is ordered out.
        // Release the reader immediately even if the dismissal is still animating.
        .onReceive(session.dismissCalendar) { _ in model.clear() }
        .onDisappear { model.clear() }
        #if WINDOW_TESTS
        .onAppear { WindowTests.presentedModel = model }
        #endif
    }

    private func monthGrid(_ month: CalendarMonth, selected: Date, now: Date) -> some View {
        VStack(spacing: 6) {
            MonthHeader(month: month, strings: session.strings, tint: session.tint, large: true,
                        openCalendar: openCalendar) { step in
                useInitial = false
                if step == 0 { chosen = nil }
                else if let target = month.shifted(by: step) {
                    chosen = month.calendar.isDate(target, equalTo: now, toGranularity: .month) ? nil : target
                }
            }
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(month.weekdays[i]).font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.muted).frame(maxWidth: .infinity)
                }
            }
            .frame(height: 17)
            VStack(spacing: 0) {
                ForEach(0..<month.rows, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            let i = row * 7 + column
                            if let date = month.date(at: i) {
                                cell(month.days[i], date: date, selected: date == selected, now: now)
                            }
                        }
                    }
                }
            }
            .focusable().focusEffectDisabled().focused($focused)
            .onAppear { focused = true }
            .onMoveCommand { direction in
                let step: Int
                switch direction {
                case .left: step = -1
                case .right: step = 1
                case .down: step = 7
                case .up: step = -7
                default: return
                }
                if let target = month.calendar.date(byAdding: .day, value: step, to: selected) { select(target, now: now) }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 13)
        .frame(width: 286)
    }

    private func select(_ date: Date, now: Date) {
        useInitial = false
        chosen = Calendar.current.isDate(date, inSameDayAs: now) ? nil : date
        focused = true
    }

    private func cell(_ day: CalendarMonth.Day, date: Date, selected: Bool, now: Date) -> some View {
        let data: AgendaDay? = {
            if case .ready(let agenda) = model.phase { return agenda.days[date] }
            return nil
        }()
        let dots = data?.dots ?? []
        return Button { select(date, now: now) } label: {
            VStack(spacing: 2) {
                Text(String(day.number))
                    .font(.system(size: 13, weight: day.today || selected ? .bold : .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(selected ? Theme.base : (day.inMonth ? Theme.text : Theme.muted.opacity(0.57)))
                    .frame(width: 26, height: 25)
                    .background(selected ? session.tint : .clear, in: RoundedRectangle(cornerRadius: 9))
                    .overlay {
                        if day.today && !selected {
                            RoundedRectangle(cornerRadius: 9).strokeBorder(session.tint, lineWidth: 1.3)
                        }
                    }
                HStack(spacing: 2) {
                    ForEach(dots.indices, id: \.self) { i in
                        Circle().fill(agendaColor(dots[i], fallback: session.tint)).frame(width: 4, height: 4)
                    }
                }
                .frame(height: 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(Press(radius: 9))
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(locale)))
        .accessibilityValue(session.t(.agendaCount, String(data?.events.count ?? 0)))
        .accessibilityAddTraits(selected ? .isSelected : [])
        #if WINDOW_TESTS
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("AgendaPopup")) } action: { WindowTests.dayButtons[date] = $0 }
        #endif
    }
}

func agendaColor(_ rgb: Int?, fallback: Color) -> Color {
    guard let rgb else { return fallback }
    // Preserve each calendar's hue, with enough contrast in both appearances.
    let red = (rgb >> 16) & 255, green = (rgb >> 8) & 255, blue = rgb & 255
    let luminance = (red * 299 + green * 587 + blue * 114) / 1000
    func adjusted(_ component: Int, dark: Bool) -> Int {
        if dark && luminance < 115 { return min(255, component + 115 - luminance) }
        if !dark && luminance > 155 { return max(0, component - (luminance - 155)) }
        return component
    }
    func variant(_ dark: Bool) -> Int {
        (adjusted(red, dark: dark) << 16) | (adjusted(green, dark: dark) << 8) | adjusted(blue, dark: dark)
    }
    return Theme.color(dark: variant(true), light: variant(false))
}

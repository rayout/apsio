import SwiftUI

/// The inline month remains cheap and never loads events. Only its explicit
/// popover can read the calendar after the user has opted in.
struct MonthWidget: View {
    let session: Session
    let strings: Strings
    let tint: Color
    var framed = true
    var showAgenda: ((Date?) -> Void)? = nil
    let openCalendar: () -> Void
    @ViewState private var browsing: Date?
    private var locale: Locale { Locale(identifier: strings.language.rawValue) }

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let today = tick.date
            if let month = CalendarMonth(containing: browsing ?? today, today: today, locale: locale) {
                GeometryReader { proxy in
                    HStack(spacing: 0) {
                        if proxy.size.width > 488 {
                            todaySummary(today)
                            Rectangle().fill(Theme.line).frame(width: 1, height: 126)
                            Spacer(minLength: 0)
                        }
                        calendar(month, today: today)
                            .frame(maxWidth: 322)
                        if proxy.size.width > 488 { Spacer(minLength: 0) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                #if WINDOW_TESTS
                .onChange(of: month.start, initial: true) { _, value in WindowTests.calendarStart = value }
                #endif
            } else {
                Button(strings.text(.openCalendar), action: openCalendar)
            }
        }
        .background {
            if framed {
                let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
                shape.fill(Theme.surface.opacity(0.055)).overlay(shape.strokeBorder(Theme.line))
            }
        }
        .onReceive(session.resetViewport) { _ in browsing = nil }
        .onChange(of: session.presentation) { _, _ in browsing = nil }
    }

    private func calendar(_ month: CalendarMonth, today: Date) -> some View {
        VStack(spacing: 3) {
            MonthHeader(month: month, strings: strings, tint: tint, openCalendar: openCalendar) { step in
                if step == 0 { browsing = nil }
                else if let target = month.shifted(by: step) {
                    browsing = Calendar.current.isDate(target, equalTo: today, toGranularity: .month) ? nil : target
                }
            }
            Button {
                if let showAgenda { showAgenda(browsing) }
                else { openCalendar() }
            } label: {
                MonthDates(weekdays: month.weekdays, days: month.days, tint: tint)
                    .equatable()
            }
            .buttonStyle(Press(radius: 10))
            .accessibilityLabel(strings.text(showAgenda == nil ? .openCalendar : .calendarEvents))
            .accessibilityValue(month.title)
            .help(strings.text(showAgenda == nil ? .openCalendar : .calendarEvents))
            #if WINDOW_TESTS
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.calendarFrame = $0 }
            #endif
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
    }

    private func todaySummary(_ today: Date) -> some View {
        Button(action: openCalendar) {
            VStack(alignment: .leading, spacing: 5) {
                Text(today, format: .dateTime.weekday(.wide).locale(locale))
                    .textCase(.uppercase).tracking(1).font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                Text(today, format: .dateTime.day().month(.wide).locale(locale))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .font(.system(size: 30, weight: .medium, design: .rounded))
                Label(strings.text(.boardWeek), systemImage: "arrow.up.right")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(Press(radius: 19)).help(strings.text(.openCalendar))
    }
}

struct MonthHeader: View {
    let month: CalendarMonth
    let strings: Strings
    let tint: Color
    var large = false
    let openCalendar: () -> Void
    let navigate: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: openCalendar) {
                HStack(spacing: 4) {
                    Text(month.title).font(.system(size: large ? 15 : 13, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.82)
                    Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                }
                .padding(.leading, 4)
                .frame(height: large ? 28 : 24)
            }
            .buttonStyle(Press(radius: 6))
            .accessibilityLabel(strings.text(.openCalendar))
            .accessibilityValue(month.title)
            .help(strings.text(.openCalendar))
            Spacer(minLength: 2)
            control(-1, key: .previousMonth, icon: "chevron.left")
            control(0, key: .boardToday, icon: "scope")
            control(1, key: .nextMonth, icon: "chevron.right")
        }
    }

    private func control(_ step: Int, key: Phrase, icon: String) -> some View {
        Button { navigate(step) } label: {
            Image(systemName: icon)
                .font(.system(size: step == 0 ? 13 : 11, weight: .semibold))
                .foregroundStyle(step == 0 && month.isCurrent ? Theme.muted : tint)
                .frame(width: large ? 28 : 23, height: large ? 28 : 24)
        }
        .buttonStyle(Press(radius: 7))
        .accessibilityLabel(strings.text(key))
        .help(strings.text(key))
        #if WINDOW_TESTS
        .onGeometryChange(for: CGRect.self) { large ? $0.frame(in: .named("AgendaPopup")) : $0.frame(in: .global) }
            action: { WindowTests.monthButtons[step] = $0 }
        #endif
    }
}

/// A single drawing surface keeps all 42 date cells out of the launcher's
/// hover and focus handling. The dates share one action.
private struct MonthDates: View, Equatable {
    let weekdays: [String]
    let days: [CalendarMonth.Day]
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let width = size.width / 7
            let header: CGFloat = 17
            let height = (size.height - header) / CGFloat(days.count / 7)
            for (index, label) in weekdays.enumerated() {
                let text = Text(label).font(.system(size: 10, weight: .medium)).foregroundColor(Theme.muted)
                context.draw(text, at: CGPoint(x: (CGFloat(index) + 0.5) * width, y: 7))
            }
            for (index, day) in days.enumerated() {
                let p = CGPoint(x: (CGFloat(index % 7) + 0.5) * width,
                                y: header + (CGFloat(index / 7) + 0.5) * height)
                if day.today {
                    let d = min(22, width - 1, height)
                    context.fill(Path(ellipseIn: CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d)), with: .color(tint))
                }
                let color = day.today ? Theme.base : day.inMonth ? Theme.text : Theme.muted.opacity(0.52)
                let text = Text(String(day.number))
                    .font(.system(size: 12, weight: day.today ? .bold : .medium, design: .rounded).monospacedDigit())
                    .foregroundColor(color)
                context.draw(text, at: p)
            }
        }
    }
}

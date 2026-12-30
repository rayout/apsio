import SwiftUI

struct BoardWidgets: View {
    @ObservedObject var session: Session
    let page: BoardPage
    private var compact: Bool { session.atHome && page.widgets.count == 1 }
    private var narrow: Bool { page.widgets.count == 4 }

    var body: some View {
        let widgets = page.widgets
        if page.usesCompactWidgets {
            GeometryReader { proxy in
                let gap: CGFloat = 9
                let usable = max(0, proxy.size.width - gap * CGFloat(widgets.count - 1))
                let total = widgets.reduce(CGFloat.zero) { $0 + weight($1) }
                HStack(spacing: gap) {
                    ForEach(widgets, id: \.self) { widget in
                        card(widget).frame(width: total > 0 ? usable * weight(widget) / total : 0)
                    }
                }
            }
            .frame(height: 64)
        } else if widgets.count > 4 {
            VStack(spacing: 12) {
                row(Array(widgets.prefix(3)))
                row(Array(widgets.dropFirst(3)))
            }
        } else {
            row(widgets)
        }
    }

    private func weight(_ widget: BoardWidget) -> CGFloat {
        switch widget {
        case .folders: return 1.45
        case .clock: return 0.78
        case .week: return 1.04
        default: return 1
        }
    }

    private func row(_ widgets: [BoardWidget]) -> some View {
        HStack(spacing: 13) {
            ForEach(widgets, id: \.self) { widget in
                card(widget)
            }
        }
        .frame(height: widgets.contains(.week) ? 176 : (compact ? 84 : 136))
    }

    private func card(_ widget: BoardWidget) -> some View {
        widgetView(widget)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if session.preferences.elements.cards {
                    if session.preferences.liquidGlass {
                        GlassSurface(tint: session.tint, radius: 18)
                    } else { cardBackground(widget) }
                }
            }
            .overlay(alignment: .topTrailing) {
                if session.editingLayout && session.canEditSurface {
                    HStack(spacing: 1) {
                        if page.widgets.first != widget {
                            layoutButton("chevron.left", .shiftLeft) { session.nudgeBoard(-1, widget: widget) }
                        }
                        if page.widgets.last != widget {
                            layoutButton("chevron.right", .shiftRight) { session.nudgeBoard(1, widget: widget) }
                        }
                        layoutButton("minus", .boardHideWidget) { session.toggleWidget(widget) }
                    }
                    .background(Theme.panel, in: Capsule())
                    .overlay(Capsule().strokeBorder(session.tint.opacity(0.6)).allowsHitTesting(false))
                    .offset(y: -5)
                }
            }
            .contentShape(Rectangle())
            .contextMenu {
                if widget == .week {
                    Button { session.showCalendarSettings() } label: {
                        Label(session.t(.calendarEvents) + "…", systemImage: "calendar")
                    }
                    if session.canEditSurface { Divider() }
                }
                if session.canEditSurface {
                    WidgetSizeToggle(session: session, page: page)
                    Divider()
                    if page.widgets.first != widget {
                        Button(session.t(.shiftLeft)) { session.nudgeBoard(-1, widget: widget) }
                    }
                    if page.widgets.last != widget {
                        Button(session.t(.shiftRight)) { session.nudgeBoard(1, widget: widget) }
                    }
                    Button(session.t(.boardHideWidget)) { session.toggleWidget(widget) }
                }
            }
    }

    private func layoutButton(_ symbol: String, _ key: Phrase, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(session.tint)
                .frame(width: 24, height: 24)
        }.buttonStyle(Press(radius: 12)).help(session.t(key)).accessibilityLabel(session.t(key))
    }

    // Keep controls, popovers and hit regions identical with or without cards.
    private func cardBackground(_ widget: BoardWidget) -> some View {
        let small = page.usesCompactWidgets
        let shape = RoundedRectangle(cornerRadius: small ? 15 : 19, style: .continuous)
        return shape.fill(Theme.surface.opacity(small ? 0.048 : 0.055))
            .overlay {
                if widget == .disks || widget == .folders {
                    let disk = widget == .disks
                    shape.fill(RadialGradient(colors: [session.tint.opacity(disk ? 0.12 : 0.09), .clear],
                                              center: disk ? .topTrailing : .bottom,
                                              startRadius: 0, endRadius: disk ? 166 : 154))
                } else if !small && widget == .note {
                    shape.fill(LinearGradient(colors: [session.tint.opacity(0.075), .clear],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                } else if !small && widget == .clock {
                    shape.fill(RadialGradient(colors: [session.tint.opacity(0.24), session.tint.opacity(0.04), .clear],
                                              center: .trailing, startRadius: 6, endRadius: 205))
                }
            }
            .overlay(shape.strokeBorder(Theme.line))
            .allowsHitTesting(false)
    }

    @ViewBuilder private func widgetView(_ widget: BoardWidget) -> some View {
        if widget == .disks {
            DiskWidget(session: session, page: page, compact: compact).id(page.id)
        } else if widget == .folders {
            FolderWidget(session: session, page: page, compact: compact).id(page.id)
        } else if page.usesCompactWidgets {
            CompactWidget(session: session, page: page, widget: widget, launch: launch)
                .id(page.id)
        } else if widget == .clock {
            TimelineView(.everyMinute) { time in
                BoardClock(date: time.date, tint: session.tint, language: session.strings.language,
                           compact: compact, narrow: narrow, clockTitle: session.t(.boardClock),
                           calendarTitle: session.t(.boardWeek), launch: launch)
            }
        } else if widget == .week {
            InlineCalendar(session: session) { launch(.week) }.id(page.id)
        } else {
            note
        }
    }

    private func launch(_ widget: BoardWidget) {
        let bundle = widget == .clock ? "com.apple.clock" : "com.apple.iCal"
        if let app = session.sorted.first(where: { $0.bundle == bundle }) {
            session.activate(app.id)
        } else {
            session.boardIssue = .boardMissingApp
        }
    }

    private var note: some View {
        let title = session.t(.boardNote)
        return Button {
            if session.canEditSurface { session.editBoard(.note) }
        } label: {
            BoardNote(text: page.note, title: title, empty: session.t(.boardEmptyNote),
                      tint: session.tint, readOnly: session.readOnly, compact: compact)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        }
        .buttonStyle(Press(radius: 19))
        .disabled(session.readOnly)
        .help(page.note.isEmpty ? session.t(.boardEmptyNote) : page.note)
        .accessibilityLabel(title).accessibilityValue(page.note)
    }
}

private struct BoardClock: View {
    let date: Date
    let tint: Color
    let language: Language

    let compact: Bool
    let narrow: Bool
    let clockTitle: String
    let calendarTitle: String
    let launch: (BoardWidget) -> Void
    private var locale: Locale { Locale(identifier: language.rawValue) }

    var body: some View {
        ZStack(alignment: .leading) {
            Button { launch(.clock) } label: {
                Color.clear
                    .overlay(alignment: .trailing) {
                        OrbitDial(date: date, tint: tint)
                            .frame(width: 124, height: 136)
                            .scaleEffect(narrow ? 0.63 : (compact ? 0.78 : 1))
                            .frame(width: narrow ? 78 : 124)
                            .accessibilityHidden(true)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
            }
            .buttonStyle(Press(radius: 19))
            .help(clockTitle).accessibilityLabel(clockTitle)
            .accessibilityValue(date.formatted(date: .omitted, time: .shortened))
            Group {
                if compact {
                    HStack(spacing: 19) {
                        digital
                        Rectangle().fill(Theme.line).frame(width: 1, height: 34).allowsHitTesting(false)
                        VStack(alignment: .leading, spacing: 5) { weekday; day }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) { weekday; digital; day }
                }
            }
            .padding(.leading, narrow ? 13 : 19).padding(.trailing, narrow ? 75 : 112)
        }
    }

    private var weekday: some View {
        Text(date, format: .dateTime.weekday(narrow ? .abbreviated : .wide).locale(locale))
            .allowsHitTesting(false).accessibilityHidden(true)
            .textCase(.uppercase).tracking(1.05).foregroundStyle(tint)
            .font(.system(size: 11, weight: .semibold)).lineLimit(1)
    }

    private var digital: some View {
        Text(String(format: "%02d:%02d", Calendar.current.component(.hour, from: date),
                    Calendar.current.component(.minute, from: date)))
            .allowsHitTesting(false).accessibilityHidden(true)
            .font(.system(size: narrow ? 32 : 40, weight: .medium, design: .rounded)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.78)
    }

    private var day: some View {
        Button { launch(.week) } label: {
            HStack(spacing: 4) {
                Text(date, format: .dateTime.day().month(narrow ? .abbreviated : .wide).locale(locale))
                    .font(.system(size: 14, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
            }.foregroundStyle(Theme.muted).padding(.vertical, 3).contentShape(Rectangle())
        }
        .buttonStyle(Press(radius: 5)).help(calendarTitle).accessibilityLabel(calendarTitle)
        .accessibilityValue(date.formatted(date: .long, time: .omitted))
        #if WINDOW_TESTS
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.clockDateFrame = $0 }
        #endif
    }
}

/// A tiny live dial with the launcher icon's elliptical orbit.
private struct OrbitDial: View {
    let date: Date
    let tint: Color

    var body: some View {
        Canvas { context, size in
            context.translateBy(x: size.width * 0.48, y: size.height * 0.50)
            let circle = Path(ellipseIn: CGRect(x: -41, y: -41, width: 82, height: 82))
            context.rotate(by: .degrees(-31))
            let orbit = Path(ellipseIn: CGRect(x: -74, y: -23, width: 148, height: 46))
            context.stroke(orbit, with: .color(tint.opacity(0.48)), lineWidth: 1.1)
            context.fill(Path(ellipseIn: CGRect(x: 58, y: -15, width: 6, height: 6)), with: .color(tint))
            context.rotate(by: .degrees(31))
            context.fill(circle, with: .color(Theme.base))
            context.fill(circle, with: .radialGradient(Gradient(colors: [tint.opacity(0.50), tint.opacity(0.17), .clear]),
                                                       center: CGPoint(x: -21, y: -23), startRadius: 1, endRadius: 73))
            context.stroke(circle, with: .color(tint.opacity(0.36)), lineWidth: 1)
            for i in 0..<12 {
                let r: CGFloat = i.isMultiple(of: 3) ? 2 : 1
                context.fill(Path(ellipseIn: CGRect(x: -r, y: -33 - r, width: r * 2, height: r * 2)),
                             with: .color(tint.opacity(i.isMultiple(of: 3) ? 1 : 0.60)))
                context.rotate(by: .degrees(30))
            }
            func hand(_ angle: Double, length: CGFloat, width: CGFloat, color: Color) {
                var ctx = context
                ctx.rotate(by: .degrees(angle))
                var path = Path()
                path.move(to: .zero)
                path.addLine(to: CGPoint(x: 0, y: -length))
                ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            let minute = Double(Calendar.current.component(.minute, from: date))
            let hour = Double(Calendar.current.component(.hour, from: date))
            hand(30 * hour + 0.5 * minute, length: 18, width: 3.8, color: Theme.text)
            hand(6 * minute, length: 26, width: 2.5, color: tint)
            context.fill(Path(ellipseIn: CGRect(x: -3, y: -3, width: 6, height: 6)), with: .color(tint))
        }
    }
}

private struct BoardNote: View {
    let text: String
    let title: String
    let empty: String
    let tint: Color
    let readOnly: Bool
    let compact: Bool

    var body: some View {
        let layout = compact ? AnyLayout(HStackLayout(spacing: 19)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        layout {
            HStack(spacing: 7) {
                Image(systemName: "note.text").foregroundStyle(tint)
                Text(title)
                if !compact { Spacer(); indicator }
            }
            .font(.system(size: 15, weight: .semibold))
            .fixedSize(horizontal: compact, vertical: false)
            if compact { Rectangle().fill(Theme.line).frame(width: 1, height: 34) }
            Text(text.isEmpty ? empty : text)
                .font(.system(size: 14)).foregroundStyle(text.isEmpty ? Theme.muted : Theme.text)
                .lineSpacing(3).lineLimit(3).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            if compact { indicator } else { Spacer(minLength: 0) }
        }
        .padding(.horizontal, 19).padding(.vertical, compact ? 10 : 19)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var indicator: some View {
        Image(systemName: readOnly ? "lock" : "pencil")
            .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.muted)
    }
}

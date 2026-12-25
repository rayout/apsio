import SwiftUI

struct BoardWidgets: View {
    @ObservedObject var session: Session
    let page: BoardPage
    private var compact: Bool { session.atHome && page.widgets.count == 1 }
    private var narrow: Bool { page.widgets.count > 3 }

    var body: some View {
        HStack(spacing: 13) {
            ForEach(page.widgets, id: \.self) { widget in
                widgetView(widget)
                    .frame(maxWidth: .infinity)
                    .contextMenu {
                        if session.canEditSurface {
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
        }
        .frame(height: compact ? 84 : 136)
    }

    @ViewBuilder private func widgetView(_ widget: BoardWidget) -> some View {
        if widget == .disks {
            DiskWidget(session: session, page: page, compact: compact).id(page.id)
        } else {
            standardWidget(widget)
        }
    }

    private func standardWidget(_ widget: BoardWidget) -> some View {
        let bundle = widget == .clock ? "com.apple.clock" : "com.apple.iCal"
        let app = widget == .note ? nil : session.sorted.first { $0.bundle == bundle }
        let title = session.t(widget.title)
        return Button {
            if widget == .note {
                if session.canEditSurface { session.editBoard(.note) }
            } else if let app {
                session.activate(app.id)
            } else {
                session.boardIssue = .boardMissingApp
            }
        } label: {
            ZStack {
                switch widget {
                case .clock:
                    TimelineView(.everyMinute) { time in
                        BoardClock(date: time.date, tint: session.tint, language: session.strings.language,
                                   compact: compact, narrow: narrow)
                    }
                case .week:
                    TimelineView(.everyMinute) { time in
                        BoardWeek(date: time.date, tint: session.tint, language: session.strings.language,
                                  compact: compact, narrow: narrow)
                    }
                case .note:
                    BoardNote(text: page.note, title: title, empty: session.t(.boardEmptyNote),
                              tint: session.tint, readOnly: session.readOnly, compact: compact)
                case .disks:
                    EmptyView() // Interactive controls live outside this single-action button.
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        }
        .buttonStyle(Press(fill: Theme.surface.opacity(0.055), radius: 19, border: Theme.line))
        .disabled(widget == .note && session.readOnly)
        .help(widget == .note ? (page.note.isEmpty ? session.t(.boardEmptyNote) : page.note) : app?.name ?? title)
        .accessibilityLabel(title)
        .accessibilityValue(widget == .note ? page.note : Date().formatted(widget == .clock
            ? Date.FormatStyle(date: .omitted, time: .shortened) : Date.FormatStyle(date: .long, time: .omitted)))
    }
}

private struct BoardClock: View {
    let date: Date
    let tint: Color
    let language: Language

    let compact: Bool
    let narrow: Bool
    private var locale: Locale { Locale(identifier: language.rawValue) }

    var body: some View {
        ZStack(alignment: .leading) {
            RadialGradient(colors: [tint.opacity(0.24), tint.opacity(0.04), .clear],
                           center: .trailing, startRadius: 6, endRadius: 205)
            OrbitDial(date: date, tint: tint)
                .frame(width: 124, height: 136)
                .scaleEffect(narrow ? 0.63 : (compact ? 0.78 : 1))
                .frame(width: narrow ? 78 : 124)
                .frame(height: compact ? 84 : 136)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityHidden(true)
            Group {
                if compact {
                    HStack(spacing: 19) {
                        digital
                        Rectangle().fill(Theme.line).frame(width: 1, height: 34)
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
            .textCase(.uppercase).tracking(1.05).foregroundStyle(tint)
            .font(.system(size: 11, weight: .semibold)).lineLimit(1)
    }

    private var digital: some View {
        Text(String(format: "%02d:%02d", Calendar.current.component(.hour, from: date),
                    Calendar.current.component(.minute, from: date)))
            .font(.system(size: narrow ? 32 : 40, weight: .medium, design: .rounded)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.78)
    }

    private var day: some View {
        Text(date, format: .dateTime.day().month(narrow ? .abbreviated : .wide).locale(locale))
            .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.muted)
            .lineLimit(1).minimumScaleFactor(0.8)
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

private struct BoardWeek: View {
    let date: Date
    let tint: Color
    let language: Language
    let compact: Bool
    let narrow: Bool

    var body: some View {
        let locale = Locale(identifier: language.rawValue)
        let calendar = Calendar.autoupdatingCurrent
        let first = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date
        let layout = compact ? AnyLayout(HStackLayout(spacing: 32)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 15))
        layout {
            HStack(spacing: 6) {
                Image(systemName: "calendar").font(.system(size: 14, weight: .semibold)).foregroundStyle(tint)
                Text(date.formatted(.dateTime.month(.wide).year().locale(locale)).capitalized(with: locale))
                    .font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.82)
                if !compact { Spacer() }
            }
            .fixedSize(horizontal: compact, vertical: false)
            .padding(.leading, 3)
            HStack(spacing: 1) {
                ForEach(0..<7, id: \.self) { index in
                    let day = calendar.date(byAdding: .day, value: index, to: first) ?? date
                    let today = calendar.isDate(day, inSameDayAs: date)
                    VStack(spacing: 5) {
                        Text(day.formatted(.dateTime.weekday(.short).locale(locale))
                            .trimmingCharacters(in: CharacterSet(charactersIn: ".")))
                            .font(.system(size: narrow ? 10 : 11, weight: .medium)).lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .foregroundStyle(today ? tint : Theme.muted)
                        Text(day, format: .dateTime.day().locale(locale))
                            .monospacedDigit().font(.system(size: 13, weight: today ? .bold : .medium))
                            .foregroundStyle(today ? Theme.base : Theme.text)
                            .frame(width: narrow ? 22 : 28, height: narrow ? 22 : 28)
                            .background(today ? tint : .clear, in: Circle())
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.horizontal, narrow ? 10 : 15)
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
        .background(LinearGradient(colors: [tint.opacity(0.075), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private var indicator: some View {
        Image(systemName: readOnly ? "lock" : "pencil")
            .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.muted)
    }
}

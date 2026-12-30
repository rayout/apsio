import SwiftUI

struct GridWidgetMenu: View {
    @ObservedObject var session: Session
    var slot: Int?

    var body: some View {
        Menu {
            ForEach(GridWidget.Kind.allCases, id: \.self) { kind in
                Button {
                    if !session.preferences.elements.widgets { session.preferences.elements.widgets = true }
                    if kind == .note { session.beginGridNote(at: slot) }
                    else { session.addGridWidget(kind, at: slot) }
                } label: {
                    Label(session.t(kind.title) + "   " + kind.dimensions, systemImage: kind.symbol)
                }
            }
        } label: { Label(session.t(.gridWidgets), systemImage: "square.grid.3x3.topleft.filled") }
        .disabled(session.readOnly)
    }
}

struct GridWidgetTile: View {
    @ObservedObject var session: Session
    let widget: GridWidget
    let cell: CGFloat
    let rows: GridRows
    let leaving: Bool
    @ViewState private var hovered = false
    @EnvironmentObject private var pointer: GridPointer
    private var offset: CGSize {
        guard let drag = pointer.widgetOffset, drag.id == widget.id else { return .zero }
        return drag.shift
    }
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private var width: CGFloat { max(48, cell * CGFloat(widget.kind.width) - 12) }
    private var height: CGFloat {
        let bottom = rows.top(widget.row + widget.kind.height - 1) + rows.height
        return max(28, bottom - rows.top(widget.row) - 10)
    }

    var body: some View {
        // Keep the calendar's month and navigation buttons usable on hover.
        let editing = !leaving && !session.readOnly &&
            ((hovered && widget.kind != .calendar) || session.editingLayout || voiceOver || offset != .zero)
        let shape = RoundedRectangle(cornerRadius: min(21, height * 0.26), style: .continuous)
        surface
            .frame(width: width, height: height)
            .background {
                if session.preferences.elements.cards || editing {
                    if session.preferences.liquidGlass {
                        GlassSurface(tint: session.tint, radius: 19)
                    } else {
                        shape.fill(Theme.surface.opacity(0.055))
                            .overlay(shape.fill(LinearGradient(colors: [session.tint.opacity(0.075), .clear],
                                                               startPoint: .topLeading, endPoint: .bottomTrailing)))
                    }
                }
            }
            .clipShape(shape)
            .overlay {
                if session.preferences.elements.cards || editing {
                    shape.strokeBorder(editing ? session.tint.opacity(0.55) : Theme.line).allowsHitTesting(false)
                }
            }
            .contentShape(shape)
            .contextMenu { commands }
            .overlay(alignment: .topTrailing) {
                if editing {
                    HStack(spacing: 0) {
                        Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(session.tint)
                            .frame(width: 26, height: 24).contentShape(Rectangle())
                            .background(GeometryReader { proxy in
                                let grip = WidgetGrip(frame: proxy.frame(in: .named("ApsioGrid")),
                                                      widget: widget, cell: cell, tops: (0..<session.rows).map(rows.top))
                                Color.clear.preference(key: WidgetGrips.self, value: [widget.id: grip])
                            })
                            .accessibilityLabel(session.t(.tileMove)).help(session.t(.tileMove))
                            #if WINDOW_TESTS
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                                WindowTests.widgetGrips[widget.id] = $0
                            }
                            #endif
                        Menu { commands } label: {
                            Image(systemName: "ellipsis").frame(width: 23, height: 24)
                        }.fixedSize().menuStyle(.borderlessButton).menuIndicator(.hidden)
                            .accessibilityLabel(session.t(.actions))
                    }
                    .background(Theme.panel, in: Capsule())
                    .overlay(Capsule().strokeBorder(session.tint.opacity(0.48)).allowsHitTesting(false))
                    .offset(x: widget.kind == .calendar ? -76 : 0, y: -4)
                }
            }
            .onHover { hovered = $0 }
            .allowsHitTesting(!leaving)
            .accessibilityHidden(leaving)
            #if WINDOW_TESTS
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                WindowTests.widgetBounds[widget.id] = $0
            }
            #endif
            .position(x: (CGFloat(widget.column) + CGFloat(widget.kind.width) / 2) * cell,
                      y: rows.top(widget.row) + 5 + height / 2)
            .offset(offset)
            .zIndex(offset == .zero ? 1 : 3)
    }

    @ViewBuilder private var commands: some View {
        if widget.kind == .calendar {
            Button(session.t(.openCalendar)) { openCalendar() }
            Button(session.t(.calendarEvents)) { session.showCalendarSettings() }
        }
        if !session.readOnly {
            if widget.kind == .note {
                Button(session.t(.edit)) { session.begin(.tileNote(widget.id)) }
            }
            Menu(session.t(.moveTo)) {
                direction(-1, 0, .shiftLeft, "arrow.left")
                direction(1, 0, .shiftRight, "arrow.right")
                direction(0, -1, .tileUp, "arrow.up")
                direction(0, 1, .tileDown, "arrow.down")
                if session.pageCount > 1 {
                    Divider()
                    ForEach(0..<session.pageCount, id: \.self) { page in
                        Button(session.pageTitle(page)) {
                            session.moveGridWidget(widget.id, to: page, row: widget.row, column: widget.column)
                        }.disabled(page == session.page)
                    }
                }
            }
            Divider()
            Button(session.t(.removeTile)) { session.removeGridWidget(widget.id) }
        }
    }

    private func direction(_ x: Int, _ y: Int, _ title: Phrase, _ icon: String) -> some View {
        Button {
            session.moveGridWidget(widget.id, to: widget.page, row: widget.row + y, column: widget.column + x)
        } label: { Label(session.t(title), systemImage: icon) }
            .disabled(widget.column + x < 0 || widget.row + y < 0 ||
                      widget.column + x + widget.kind.width > session.columns ||
                      widget.row + y + widget.kind.height > session.rows)
    }

    @ViewBuilder private var surface: some View {
        switch widget.kind {
        case .calendar:
            if height > 147 && width >= 195 {
                InlineCalendar(session: session, openCalendar: openCalendar)
            } else {
                SmallCalendar(session: session, openCalendar: openCalendar)
            }
        case .note:
            Button { session.begin(.tileNote(widget.id)) } label: {
                VStack(alignment: .leading, spacing: 5) {
                    if height > 66 {
                        Label(session.t(.tileNote), systemImage: "note.text")
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(session.tint)
                    }
                    Text(widget.note.isEmpty ? session.t(.tileNotePlaceholder) : widget.note)
                        .font(.system(size: height > 80 ? 14 : 12, weight: .medium))
                        .foregroundStyle(widget.note.isEmpty ? Theme.muted : Theme.text)
                        .lineLimit(max(1, Int((height - (height > 66 ? 38 : 10)) / 18)))
                        .multilineTextAlignment(.leading)
                }
                .padding(.horizontal, 13).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .buttonStyle(Press(radius: 17)).disabled(session.readOnly)
            .help(widget.note.isEmpty ? session.t(.tileNotePlaceholder) : widget.note)
        case .disk:
            GridDisk(session: session, height: height)
        }
    }

    private func openCalendar() {
        if let app = session.sorted.first(where: { $0.bundle == "com.apple.iCal" }) { session.activate(app.id) }
        else { session.boardIssue = .boardMissingApp }
    }
}

private struct SmallCalendar: View {
    @ObservedObject var session: Session
    let openCalendar: () -> Void
    @ViewState private var shown = false

    var body: some View {
        TimelineView(.everyMinute) { time in
            let locale = Locale(identifier: session.strings.language.rawValue)
            Button { shown = true } label: {
                VStack(spacing: 2) {
                    Text(time.date, format: .dateTime.weekday(.wide).locale(locale)).lineLimit(1)
                        .font(.caption.bold()).foregroundStyle(session.tint)
                    Text(time.date, format: .dateTime.day().locale(locale))
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                    Text(time.date, format: .dateTime.month(.wide).year().locale(locale)).lineLimit(1)
                        .font(.callout).foregroundStyle(Theme.muted)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(Press(radius: 17))
        }
        .calendarPopover(session: session, presented: $shown, openCalendar: openCalendar)
    }
}

private struct GridDisk: View {
    @ObservedObject var session: Session
    let height: CGFloat
    @ViewState private var disk: DiskVolume?
    @ViewState private var loading = true
    @ViewState private var revision = 0

    var body: some View {
        let free = disk?.available.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
        Button { reveal() } label: {
            VStack(spacing: 4) {
                if height > 70 {
                    let side = min(58, height - 46)
                    ZStack {
                        Circle().stroke(Theme.surface.opacity(0.15), lineWidth: 3)
                        Circle().trim(from: 0, to: CGFloat(disk?.fractionFree ?? 0))
                            .stroke(session.tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Image(systemName: "internaldrive.fill").font(.system(size: side * 0.37))
                    }.frame(width: side, height: side)
                }
                VStack(spacing: 0) {
                    Text(free ?? (loading ? "…" : "—")).font(.system(size: 12, weight: .bold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.72)
                    if height > 44 {
                        Text(session.t(.diskFree)).font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.muted)
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }
                }
            }
            .padding(.horizontal, 5).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(Press(radius: 17))
        .help(disk.map { session.t(.diskOpen, $0.name) } ?? session.t(loading ? .diskLoading : .diskUnavailable))
        .task(id: revision) {
            let disks = await DiskWidget.service.snapshot()
            if !Task.isCancelled {
                disk = disks.first(where: { $0.id == "startup" })
                loading = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            revision &+= 1
        }
    }

    private func reveal() {
        guard let disk else { session.boardIssue = .diskUnavailable; return }
        Task { @MainActor in
            guard let current = await DiskWidget.service.current(disk) else { session.boardIssue = .diskUnavailable; return }
            if session.openFolder(current.url) { session.hide(); session.reset() }
            else { session.boardIssue = .diskOpenFailed }
        }
    }
}

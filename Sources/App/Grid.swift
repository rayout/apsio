import SwiftUI

private struct TileFrames: PreferenceKey {
    static let defaultValue: [Destination: CGRect] = [:]
    static func reduce(value: inout [Destination: CGRect], nextValue: () -> [Destination: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

// Pinned and recent shortcuts never overlap each other, but either may also
// be visible in the grid. Their drag source must be independent of that tile.
private struct ShortcutFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct PageAreas: PreferenceKey {
    static let defaultValue: [UUID: PageScrollArea] = [:]
    static func reduce(value: inout [UUID: PageScrollArea], nextValue: () -> [UUID: PageScrollArea]) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct WidgetGrip: Equatable {
    let frame: CGRect
    let widget: GridWidget
    let cell: CGFloat
    let tops: [CGFloat]
}

struct WidgetGrips: PreferenceKey {
    static let defaultValue: [UUID: WidgetGrip] = [:]
    static func reduce(value: inout [UUID: WidgetGrip], nextValue: () -> [UUID: WidgetGrip]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    func pageScrollArea(_ id: UUID, in viewport: CGRect) -> some View {
        background(GeometryReader { proxy in
            let area = PageScrollArea(id: id, viewport: viewport, content: proxy.frame(in: .named("ApsioGrid")))
            Color.clear.preference(key: PageAreas.self, value: [id: area])
        })
    }

    func gridTarget(_ target: Destination, within viewport: CGRect? = nil) -> some View {
        background(GeometryReader { proxy in
            let frame = proxy.frame(in: .named("ApsioGrid"))
            let visible = viewport.map(frame.intersection) ?? frame
            Color.clear.preference(key: TileFrames.self, value: visible.isEmpty ? [:] : [target: visible])
        })
    }

    func shortcutSource(_ id: String) -> some View {
        background(GeometryReader { proxy in
            Color.clear.preference(key: ShortcutFrames.self, value: [id: proxy.frame(in: .named("ApsioGrid"))])
        })
    }

    func gridSurface(_ pointer: GridPointer) -> some View {
        coordinateSpace(name: "ApsioGrid")
            .environmentObject(pointer)
            .onPreferenceChange(WidgetGrips.self) { pointer.grips = $0 }
            .onPreferenceChange(TileFrames.self) { pointer.frames = $0 }
            .onPreferenceChange(ShortcutFrames.self) { pointer.shortcutFrames = $0 }
            .onPreferenceChange(PageAreas.self) { pointer.scrollAreas = $0 }
    }
}

// Internal reordering stays local. External documents use a separate drop destination.
@MainActor
final class GridPointer: ObservableObject {
    var frames: [Destination: CGRect] = [:]
    var shortcutFrames: [String: CGRect] = [:]
    var scrollAreas: [UUID: PageScrollArea] = [:]
    var grips: [UUID: WidgetGrip] = [:]
    private var widgetPress: (grip: WidgetGrip, origin: CGPoint)?
    @Published private(set) var widgetOffset: (id: UUID, shift: CGSize)?
    var folderFrame = CGRect.null
    var searchFrame = CGRect.null
    var editingSearch = false
    private enum Source { case grid, recent, favorite }
    private var press: (id: String, origin: CGPoint, flags: NSEvent.ModifierFlags, source: Source)?
    @Published private(set) var preview: (id: String, point: CGPoint, count: Int)?
    var tracking: Bool { press != nil || widgetPress != nil }

    func cancel(_ session: Session) {
        press = nil
        widgetPress = nil
        if session.deferredProfileLink != nil {
            Task { @MainActor [weak session] in session?.applyDeferredProfile() }
        }
        if widgetOffset != nil { widgetOffset = nil }
        if preview != nil { preview = nil }
        if session.hovering != nil { session.hovering = nil }
        if session.offeringFavorites { session.offeringFavorites = false }
        if session.movingFavorite != nil { session.movingFavorite = nil }
    }

    // Crossing another icon's midpoint leaves the marker just beyond it.
    // Only the visible grid can remove a pin. Widgets, Recents, chrome and
    // releases outside the window cancel instead of moving the underlying app.
    private func favoriteTarget(_ point: CGPoint, id: String, session: Session) -> Destination? {
        guard session.showsQuickStrip, let origin = shortcutFrames[id],
              session.favoriteIDs.contains(id), let bar = frames[.favorites] else { return nil }
        if bar.contains(point) {
            var anchor: String?
            let after = point.x > origin.midX
            for other in session.favoriteIDs {
                guard let frame = shortcutFrames[other], bar.contains(CGPoint(x: frame.midX, y: frame.midY)) else { continue }
                if after && frame.midX > origin.midX && point.x >= frame.midX - 2 { anchor = other }
                if !after && frame.midX < origin.midX && point.x <= frame.midX + 2 {
                    anchor = other
                    break
                }
            }
            return anchor.map { .moveFavorite(anchor: $0, after: after) }
        }
        for (target, frame) in frames where frame.contains(point) {
            switch target {
            case .center, .slot: return .removeFavorite
            default: continue
            }
        }
        return nil
    }

    private func target(at point: CGPoint, moving item: String, in session: Session) -> Destination? {
        guard !session.readOnly, !session.modal, !session.onBoard else { return nil }
        if press?.source == .favorite { return favoriteTarget(point, id: item, session: session) }
        if frames[.favorites]?.contains(point) == true {
            return session.offeringFavorites ? .favorites : nil
        }
        if press?.source == .recent { return nil }
        for (target, frame) in frames where frame.contains(point) {
            switch target {
            case .homeGroup:
                return session.atHome && session.apps[item] != nil && session.marked.isEmpty ? target : nil
            case .slot: return session.canArrange ? target : nil
            case .center(let other):
                guard item != other, !session.marked.contains(item) || !session.marked.contains(other) else { return nil }
                if session.canArrange {
                    let x = (point.x - frame.minX) / frame.width
                    if x < 0.30 { return .before(other) }
                    if x > 0.70 { return .after(other) }
                    if session.layout.titles[item] != nil && session.apps[other] != nil { return .before(other) }
                    return target
                }
                if session.layout.titles[other] != nil { return target }
            case .group(let group):
                if session.parent(of: item) != group && session.canMove(item, to: group) { return target }
            case .page(let number), .pageArrow(let number):
                if session.canArrange && number != session.page && (0..<session.pageCount).contains(number) {
                    return .page(number)
                }
            default: break
            }
        }
        return nil
    }

    func track(_ event: NSEvent, in session: Session, height: CGFloat) -> Bool {
        let p = CGPoint(x: event.locationInWindow.x, y: height - event.locationInWindow.y)
        if event.type == .leftMouseDown {
            // A second click in an already focused editor does not change FocusState.
            editingSearch = !session.modal && searchFrame.contains(p)
            guard !event.modifierFlags.contains(.control), !session.modal, !session.onBoard else { return false }
            if session.atHome, !session.readOnly, let grip = grips.values.first(where: { $0.frame.contains(p) }) {
                widgetPress = (grip, p)
                return true
            }
            if session.folderPanel, !folderFrame.isNull, !folderFrame.contains(p),
               p.y > 32 || p.x > 82 {
                // Consume the down event before the grid reappears. A click
                // outside the panel must never open the application behind it.
                cancel(session)
                session.back()
                return true
            }
            if session.showsQuickStrip && session.preferences.elements.favorites && !session.readOnly,
               let id = shortcutFrames.first(where: { $0.value.contains(p) })?.key {
                if session.favoriteIDs.contains(id) && frames[.favorites]?.contains(p) == true {
                    press = (id, p, event.modifierFlags, .favorite)
                    return true
                }
                if session.atHome && session.preferences.showRecents &&
                    (session.lastOpenedIDs.contains(id) || session.starterIDs.contains(id)) {
                    press = (id, p, event.modifierFlags, .recent)
                    return true
                }
            }
            guard let id = session.grid.first(where: { frames[.center($0)]?.contains(p) == true }),
                  session.website(id) == nil else { return false }
            press = (id, p, event.modifierFlags, .grid)
            return true
        }
        guard event.type == .leftMouseDragged || event.type == .leftMouseUp else { return false }
        if let (grip, start) = widgetPress {
            let widget = grip.widget
            let shift = CGSize(width: p.x - start.x, height: p.y - start.y)
            if event.type == .leftMouseDragged {
                widgetOffset = (widget.id, shift)
            } else {
                cancel(session)
                let expectedY = grip.tops[widget.row] + shift.height
                let destination = grip.tops.indices.min {
                    abs(grip.tops[$0] - expectedY) < abs(grip.tops[$1] - expectedY)
                } ?? widget.row
                let step = Int((shift.width / max(grip.cell, 1)).rounded())
                guard session.page == widget.page, destination != widget.row || step != 0,
                      event.window?.contentView?.bounds.contains(event.locationInWindow) == true else { return true }
                session.moveGridWidget(widget.id, to: widget.page, row: destination, column: widget.column + step)
            }
            return true
        }
        guard let press else { return false }
        let moved = preview != nil || hypot(p.x - press.origin.x, p.y - press.origin.y) > 5
        if moved && preview == nil && !session.readOnly {
            let ids = press.source == .grid ? session.batch(press.id) : [press.id]
            if press.source == .favorite { session.movingFavorite = press.id }
            else if session.preferences.elements.favorites && session.canAddFavorites(ids) { session.offeringFavorites = true }
            preview = (press.id, p, ids.count)
        }
        let destination = moved ? target(at: p, moving: press.id, in: session) : nil
        if event.type == .leftMouseDragged {
            if let current = preview {
                if current.point != p { preview = (press.id, p, current.count) }
                if session.hovering != destination { session.hovering = destination }
            }
        } else {
            cancel(session)
            if press.source != .grid {
                if let destination {
                    if press.source == .favorite { session.drop(press.id, on: destination) }
                    else if destination == .favorites { session.addFavorites([press.id]) }
                } else if !moved && shortcutFrames[press.id]?.contains(p) == true && !session.modal {
                    session.activate(press.id)
                }
            } else if let destination { session.drop(press.id, on: destination) }
            else if !moved && frames[.center(press.id)]?.contains(p) == true {
                if session.editingLayout && press.flags.contains(.option) {
                    session.selectForEditing(press.id)
                } else if press.flags.contains(.command) || press.flags.contains(.shift) {
                    session.mark(press.id, range: press.flags.contains(.shift))
                } else if !session.marked.isEmpty { session.mark(press.id) }
                else { session.activate(press.id) }
            }
        }
        return true
    }
}

struct DragPreview: View {
    @ObservedObject var pointer: GridPointer
    let session: Session
    var body: some View {
        if let preview = pointer.preview {
            let pinning = session.hovering == .favorites
            let moving = session.movingFavorite != nil
            let removing = session.hovering == .removeFavorite
            let side = pinning || moving ? 37 : session.preferences.iconSize
            Group {
                if let app = session.apps[preview.id] {
                    Image(nsImage: Icons.image(app)).resizable().interpolation(.high)
                } else {
                    FolderBadge(session: session, style: session.layout.styles?[preview.id] ?? FolderStyle(),
                                children: session.children(preview.id).filter { !Layout.isGap($0) },
                                side: session.preferences.iconSize * 62 / 76)
                }
            }
            .frame(width: side, height: side)
            .overlay(alignment: .topTrailing) {
                if preview.count > 1 {
                    Text(String(preview.count)).font(.headline).foregroundStyle(Theme.base)
                        .padding(6).background(session.tint, in: Circle())
                } else if pinning || removing {
                    Image(systemName: removing ? "minus.circle.fill" : "plus.circle.fill").font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.base, session.tint)
                        .offset(x: 4, y: -3)
                }
            }
            .opacity(0.90)
            .shadow(color: .black.opacity(0.65), radius: 11, y: 7)
            // Leave the star and the label under the pointer readable.
            .position(x: preview.point.x, y: preview.point.y + (pinning || (moving && !removing) ? 35 : 0))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Drawing, drag hit testing and keyboard scrolling must agree on every row,
/// including the non-interactive space between the app cells.
struct GridRows {
    static let caption: CGFloat = 22
    let height: CGFloat
    private let dividers: [Int: String]

    init(height: CGFloat, rows: Int, dividers: [Int: String]) {
        self.dividers = dividers
        self.height = max(0, height - CGFloat(dividers.count) * Self.caption) / CGFloat(rows)
    }

    func top(_ row: Int) -> CGFloat {
        let included = dividers.keys.reduce(0) { $0 + ($1 <= row ? 1 : 0) }
        return CGFloat(row) * height + CGFloat(included) * Self.caption
    }

    func extent(_ row: Int) -> CGFloat { height + (dividers[row] == nil ? 0 : Self.caption) }
}

private struct RowCaption: View {
    let session: Session
    let localRow: Int
    let title: String
    @ViewState private var hovered = false

    private var line: some View {
        HStack(spacing: 9) {
            Capsule().fill(session.tint).frame(width: 14, height: 3)
            Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1).layoutPriority(1)
            Rectangle().fill(Theme.line).frame(height: 1)
            if (hovered || session.editingLayout) && session.canArrange {
                Image(systemName: "pencil").font(.system(size: 12)).foregroundStyle(session.tint)
            }
        }
        .padding(.horizontal, 9)
        .frame(height: GridRows.caption)
        .contentShape(Rectangle())
    }

    var body: some View {
        if session.canArrange {
            Button { session.editDivider(above: localRow) } label: { line }
                .buttonStyle(Press(radius: 6))
                .onHover { hovered = $0 }
                .help(session.t(.editDivider))
                .accessibilityLabel(title).accessibilityAddTraits(.isHeader)
                .contextMenu {
                    Button(session.t(.editDivider)) { session.editDivider(above: localRow) }
                    Button(session.t(.removeDivider)) { session.removeDivider(session.page * session.rows + localRow) }
                }
        } else {
            line.accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
        }
    }
}

/// A page owns its whole scroll surface, including the space above the icons.
/// Keep its contents stable while the live session is already on the next page.
struct GridScreen: Equatable, Identifiable {
    struct ID: Hashable {
        let group: String
        let number: Int
    }

    let id: ID
    let presentation: Int
    let query: String
    let items: [String]
    let dividers: [Int: String]
    let home: BoardPage?
    let widgets: [GridWidget]
    let covered: Set<Int>

    func dividerSpan(above row: Int, columns: Int) -> Range<Int> {
        let crossing = widgets.filter { $0.row < row && row < $0.row + $0.kind.height }
        guard !crossing.isEmpty else { return 0..<columns }
        var best = 0..<0
        var start = 0
        for tile in crossing.sorted(by: { $0.column < $1.column }) {
            if tile.column - start > best.count { best = start..<tile.column }
            start = tile.column + tile.kind.width
        }
        return columns - start > best.count ? start..<columns : best
    }

    @MainActor init(_ session: Session) {
        id = ID(group: session.group, number: session.page)
        presentation = session.presentation
        query = session.query
        items = session.grid
        dividers = session.pageDividers
        home = session.visibleHomePage
        let placed = session.pageWidgets
        widgets = placed
        let columns = session.columns
        var blocked = Set<Int>()
        for tile in placed {
            for row in tile.row..<(tile.row + tile.kind.height) {
                for column in tile.column..<(tile.column + tile.kind.width) {
                    blocked.insert(row * columns + column)
                }
            }
        }
        covered = blocked
    }
}

struct ApplicationGrid: View {
    @ObservedObject var session: Session
    let pointer: GridPointer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Turn {
        let id = UUID()
        let from: GridScreen
        let direction: CGFloat
        let scale: CGFloat
        let animation: Animation
    }

    @ViewState private var displayed: GridScreen?
    @ViewState private var turn: Turn?
    @ViewState private var arrived: UUID?

    var body: some View {
        let target = GridScreen(session)
        // Edits, search and reordering on the same screen update in place.
        // Keep the old surface mounted only while preparing a different one.
        let page = displayed.flatMap { $0.id == target.id ? nil : $0 } ?? target
        let screens = turn.map { [$0.from, page] } ?? [page]
        GeometryReader { proxy in
            let distance = (turn?.direction ?? 0) * proxy.size.width
            let entering = turn != nil && arrived != turn?.id
            ZStack {
                // Stable identity keeps a scrolled page at its current vertical
                // offset until it has left the viewport, including on reversal.
                ForEach(screens) { screen in
                    let leaving = screen.id != page.id
                    let outside = leaving ? !entering : entering
                    surface(screen, leaving: leaving)
                        .accessibilityHidden(leaving)
                        .transformPreference(PageAreas.self) { if leaving { $0 = [:] } }
                        #if WINDOW_TESTS
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                            WindowTests.pageLocations[screen.id.number, default: []].append($0)
                        }
                        #endif
                        .offset(x: outside ? (leaving ? -distance : distance) : 0)
                        .scaleEffect(!leaving && entering ? (turn?.scale ?? 1) : 1)
                        .opacity(outside && distance == 0 ? 0 : 1)
                }
            }
            .allowsHitTesting(turn == nil)
            .transformPreference(TileFrames.self) { if turn != nil { $0 = [:] } }
        }
        .clipped()
        .onChange(of: target, initial: true) { old, new in
            displayed = new
            if old.id != new.id || turn != nil { turn = transition(from: old, to: new) }
        }
        .onChange(of: turn?.id) { _, _ in
            guard let turn else { return }
            withAnimation(turn.animation, completionCriteria: .removed) {
                arrived = turn.id
            } completion: {
                if self.turn?.id == turn.id { self.turn = nil }
            }
        }
        .onChange(of: reduceMotion) { _, reduced in if reduced { turn = nil } }
        .onChange(of: session.preferences.motion) { _, _ in turn = nil }
        .onChange(of: session.modal) { _, modal in if modal { turn = nil } }
        .onReceive(session.resetViewport) { _ in
            if turn != nil { turn = nil }
        }
    }

    @ViewBuilder private func surface(_ screen: GridScreen, leaving: Bool) -> some View {
        if let home = screen.home {
            HomeGrid(session: session, cursor: session.cursor, page: home, pointer: pointer,
                     screen: screen, leaving: leaving)
        } else {
            GridPage(session: session, screen: screen, leaving: leaving)
        }
    }

    private func transition(from old: GridScreen, to new: GridScreen) -> Turn? {
        let paging = old.id.group == new.id.group
        guard !session.modal, old.presentation == new.presentation, old.query == new.query, old.id != new.id,
              let animation = session.preferences.motion.animation(paging ? .pages : .folders, reduceMotion: reduceMotion)
        else { return nil }
        if paging {
            return Turn(from: old, direction: new.id.number > old.id.number ? 1 : -1, scale: 1, animation: animation)
        }
        let depth = session.path(to: new.id.group).count - session.path(to: old.id.group).count
        let scale: CGFloat = depth == 0 ? 1 : (depth > 0 ? 0.94 : 1.05)
        return Turn(from: old, direction: 0, scale: scale, animation: animation)
    }
}

struct GridPage: View {
    @ObservedObject var session: Session
    @ObservedObject private var cursor: Session.Cursor
    let screen: GridScreen
    let leaving: Bool
    let viewport: CGRect?

    init(session: Session, screen: GridScreen, leaving: Bool, viewport: CGRect? = nil) {
        self.session = session
        self.cursor = session.cursor
        self.screen = screen
        self.leaving = leaving
        self.viewport = viewport
    }

    private func targets(in bounds: CGRect) -> [Destination: CGRect] {
        let width = bounds.width / CGFloat(session.columns)
        let rows = GridRows(height: bounds.height, rows: session.rows, dividers: screen.dividers)
        var targets: [Destination: CGRect] = [:]
        for index in 0..<session.pageSize {
            if screen.covered.contains(index) { continue }
            let item = screen.items.indices.contains(index) ? screen.items[index] : ""
            let target: Destination = item.isEmpty || Layout.isGap(item)
                ? .slot(screen.id.number * session.pageSize + index) : .center(item)
            let frame = CGRect(x: bounds.minX + CGFloat(index % session.columns) * width,
                               y: bounds.minY + rows.top(index / session.columns),
                               width: width, height: rows.height)
            let visible = viewport.map(frame.intersection) ?? frame
            if !visible.isEmpty { targets[target] = visible }
        }
        return targets
    }

    var body: some View {
        let grid = screen.items
        let dividers = screen.dividers
        GeometryReader { proxy in
            let cell = proxy.size.width / CGFloat(session.columns)
            let rows = GridRows(height: proxy.size.height, rows: session.rows, dividers: dividers)
            ZStack {
                ForEach(dividers.keys.sorted(), id: \.self) { row in
                    if let title = dividers[row] {
                        let span = screen.dividerSpan(above: row, columns: session.columns)
                        RowCaption(session: session, localRow: row, title: title)
                            .frame(width: max(1, cell * CGFloat(span.count) - 12), height: GridRows.caption)
                            .position(x: cell * CGFloat(span.lowerBound + span.upperBound) / 2,
                                      y: rows.top(row) - GridRows.caption / 2)
                    }
                }
                ForEach(0..<session.pageSize, id: \.self) { index in
                    let id = grid.indices.contains(index) ? grid[index] : ""
                    if !screen.covered.contains(index) {
                        IconTile(session: session, id: id, index: index, cell: cell, row: rows.height,
                                 current: cursor.id == id, leaving: leaving)
                            .equatable()
                            .position(x: (CGFloat(index % session.columns) + 0.5) * cell,
                                      y: rows.top(index / session.columns) + rows.height / 2)
                    }
                }
                ForEach(screen.widgets) { widget in
                    GridWidgetTile(session: session, widget: widget, cell: cell, rows: rows, leaving: leaving)
                }
                if screen.widgets.isEmpty && grid.allSatisfy(Layout.isGap) {
                    VStack(spacing: 13) {
                        Image(systemName: session.searching ? "magnifyingglass" : "folder")
                            .font(.system(size: 36, weight: .light)).foregroundStyle(session.tint)
                        Text(session.t(emptyMessage.0)).font(.title2.weight(.medium))
                        Text(session.t(emptyMessage.1)).foregroundStyle(Theme.muted)
                    }.allowsHitTesting(false)
                }
            }
            .preference(key: TileFrames.self, value: leaving ? [:] : targets(in: proxy.frame(in: .named("ApsioGrid"))))
        }
    }

    private var emptyMessage: (Phrase, Phrase) {
        if session.searching { return (.noResults, .tryAgain) }
        switch session.group {
        case Session.recent: return (.noRecent, .recentHint)
        case Session.suggestions: return (.noSuggestions, .rareEmptyHint)
        case Layout.home: return (.empty, .emptyPage)
        default: return (.empty, .emptyHint)
        }
    }
}

// The page observes Session. Reuse each slot's native controls and update only the tiles
// affected by a selection change, drag or edit. Never compare two live Session values.
private struct IconTile: View, Equatable {
    let session: Session
    let id: String
    let index: Int
    let cell: CGFloat
    let row: CGFloat
    let leaving: Bool
    let blank: Bool
    let selected: Bool
    let marked: Bool
    let hover: Destination?
    let version: Int
    let group: String
    let searching: Bool
    let page: Int
    let editingLayout: Bool
    @ViewState private var documentTarget: String?

    init(session: Session, id: String, index: Int, cell: CGFloat, row: CGFloat, current: Bool, leaving: Bool) {
        self.session = session
        self.id = id
        self.index = index
        self.cell = cell
        self.row = row
        self.leaving = leaving
        blank = id.isEmpty || Layout.isGap(id)
        marked = session.marked.contains(id)
        selected = current || marked
        switch session.hovering {
        case .before(id), .after(id), .center(id): hover = session.hovering
        case .slot(let slot) where blank && slot == session.page * session.pageSize + index: hover = session.hovering
        default: hover = nil
        }
        version = session.contentVersion
        group = session.group
        searching = session.searching
        page = session.page
        editingLayout = session.editingLayout
    }

    nonisolated static func == (lhs: IconTile, rhs: IconTile) -> Bool {
        lhs.session === rhs.session && lhs.id == rhs.id && lhs.index == rhs.index && lhs.version == rhs.version &&
        lhs.selected == rhs.selected && lhs.marked == rhs.marked && lhs.hover == rhs.hover &&
        lhs.group == rhs.group && lhs.searching == rhs.searching && lhs.page == rhs.page &&
        lhs.cell == rhs.cell && lhs.row == rhs.row && lhs.leaving == rhs.leaving && lhs.editingLayout == rhs.editingLayout
    }
    private var size: CGFloat {
        min(session.preferences.iconSize, cell - 6, max(16, row - (session.preferences.showLabels ? labelHeight + 4 : 4)))
    }
    private var labelHeight: CGFloat { row < 87 ? 17 : 30 }
    private var style: FolderStyle { session.layout.styles?[id] ?? FolderStyle() }
    private var folder: Bool { session.layout.titles[id] != nil }
    private var collecting: Bool { hover == .center(id) || documentTarget == id }

    @ViewState private var hovered = false

    private var nameVisible: Bool {
        folder || hovered || selected || marked || editingLayout || searching || collecting ||
            session.preferences.labelStyle != .smart
    }

    @ViewBuilder var body: some View {
        let name = blank ? "" : session.label(id)
        let date = blank ? nil : session.dateLabel(id)
        if leaving {
            if !blank { face(name: name, date: date) }
        } else {
            tile(name: name, date: date)
        }
    }

    private func face(name: String, date: String?) -> some View {
        VStack(spacing: 1) {
            symbol
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.25), radius: 4, y: 3)
            if session.preferences.showLabels {
                VStack(spacing: 0) {
                    Text(name)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(date != nil || row < 87 || (!name.contains(" ") && name.count < 18) ? 1 : 2)
                        .minimumScaleFactor(0.86)
                        .allowsTightening(true)
                        .truncationMode(.tail)
                        .multilineTextAlignment(.center)
                    if let date, labelHeight >= 30 {
                        Text(date).font(.system(size: 11)).foregroundStyle(Theme.muted)
                            .lineLimit(1).minimumScaleFactor(0.82)
                    }
                }
                .frame(width: cell - 6, height: labelHeight, alignment: .top)
                .opacity(nameVisible ? 1 : 0)
            }
        }
        .frame(width: cell - 4, height: max(0, row - 3))
    }

    private func tile(name: String, date: String?) -> some View {
        Button {
            if !blank { session.activate(id) }
        } label: {
            ZStack {
                if blank {
                    Color.clear
                } else {
                    face(name: name, date: date)
                }
            }
            .frame(width: cell - 4, height: max(0, row - 3))
            .contentShape(RoundedRectangle(cornerRadius: 15))
            .background {
                if blank && hover != nil {
                    RoundedRectangle(cornerRadius: 13).fill(session.tint.opacity(0.15))
                        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(session.tint,
                                  style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                        .padding(2)
                } else if collecting || selected {
                    RoundedRectangle(cornerRadius: 15)
                        .fill(collecting ? session.tint.opacity(0.19) : Theme.surface.opacity(0.10))
                        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(session.tint.opacity(0.74)))
                }
            }
            .overlay {
                if hovered && !blank {
                    RoundedRectangle(cornerRadius: 15).fill(Theme.surface.opacity(0.075)).allowsHitTesting(false)
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .frame(width: cell, height: row)
        .overlay {
            if hover == .before(id) || hover == .after(id) {
                Capsule().fill(session.tint).frame(width: 3, height: min(80, max(0, row - 6)))
                    .offset(x: (hover == .before(id) ? -1 : 1) * (cell / 2 - 1))
                    .allowsHitTesting(false)
            }
        }
        .accessibilityHidden(blank)
        .accessibilityLabel((folder ? session.t(.folder) + " " : "") + name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(date ?? "")
        .help(blank ? "" : session.pathTitle(id) + (date.map { "  ·  " + $0 } ?? "") +
              (session.apps[id].map { "\n" + $0.url.path } ?? ""))
        .overlay(alignment: .topTrailing) {
            if marked {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.base, session.tint)
                    .padding(5).allowsHitTesting(false)
            }
        }
        .contextMenu {
            if let match = session.website(id) {
                Button(session.t(.open)) { session.activate(id) }
                Button(session.t(session.locateTitle(id))) { session.locate(id) }
                Button(session.t(.copy)) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(match.site.address, forType: .string)
                }
            } else if !blank { actions }
            else if session.canArrange {
                if session.atHome && session.preferences.elements.widgets {
                    GridWidgetMenu(session: session, slot: index)
                }
                if !id.isEmpty && !GridProjection.placeholder(id) {
                    Button(session.t(.removeGap)) { session.removeSpace(id) }
                    Button(session.t(.compact)) { session.pack() }
                }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            session.documents(urls, to: id)
        } isTargeted: { hit in documentTarget = hit && session.apps[id] != nil && !session.modal ? id : nil }
    }

    @ViewBuilder private var symbol: some View {
        if let match = session.website(id) {
            WebsiteBadge(site: match.site, tint: session.tint, side: size * 0.81)
        } else if let app = session.apps[id] {
            Image(nsImage: Icons.image(app)).resizable().interpolation(.high).scaledToFit()
        } else {
            FolderBadge(session: session, style: style,
                        children: session.children(id).filter { !Layout.isGap($0) }, side: 62 * size / 76)
        }
    }

    @ViewBuilder private var actions: some View {
        let parent = session.parent(of: id) ?? Layout.home
        Button(session.t(.open)) { session.activate(id) }
        if let app = session.apps[id] { AppCommands(session: session, app: app) }
        if session.searching || session.catalogView {
            Button(session.t(.locate)) { session.locate(id) }
        }
        if !session.readOnly {
            if !folder {
                Button(session.t(session.favoriteIDs.contains(id) ? .unfavorite : .favorite)) { session.pin(id) }
                if session.atHome, session.preferences.elements.groups, session.canEditSurface, let app = session.apps[id] {
                    HomeShortcutMenu(session: session, app: app)
                }
                if session.canEditBoards, let app = session.apps[id] {
                    BoardDestinationMenu(session: session, action: .add(app))
                }
            }
            Button(session.t(marked ? .clearMarks : .select)) {
                if session.marked.contains(id) { session.clearSelection() } else { session.mark(id) }
            }
            Divider()
            if !session.preferences.rankByLaunches {
                Button(session.t(.homeFirst)) { session.move(id, into: Layout.home, at: .first) }
            }
            if parent != Layout.home {
                Button(session.t(.toHome)) { session.move(id, into: Layout.home) }
            }
            if parent != Layout.rare {
                Button(session.t(.toRare)) { session.move(id, into: Layout.rare) }
            }
            Menu(session.t(.moveTo)) {
                ForEach([Layout.home, Layout.rare] + session.folders, id: \.self) { group in
                    if session.canMove(id, to: group) {
                        Button(session.pathTitle(group)) { session.move(id, into: group) }
                            .disabled(group == parent)
                    }
                }
                Divider()
                Button(session.t(.toNew)) { session.begin(.create(parent: parent, items: session.batch(id))) }
            }
            if session.canArrange {
                Divider()
                Button(session.t(.shiftLeft)) { session.selectAndShift(id, by: -1) }.disabled(session.items.first == id)
                Button(session.t(.shiftRight)) { session.selectAndShift(id, by: 1) }.disabled(session.items.last == id)
                Button(session.t(.insertGap)) { session.insertSpace(before: id) }
                let localRow = index / session.columns
                Button(session.t(session.pageDividers[localRow] == nil ? .addDivider : .editDivider)) {
                    session.editDivider(above: localRow)
                }
                if session.pageCount > 1 {
                    Menu(session.t(.toPage)) {
                        ForEach(0..<session.pageCount, id: \.self) { page in
                            Button(session.pageTitle(page)) { session.drop(id, on: .page(page)) }.disabled(page == session.page)
                        }
                    }
                }
            }
            if folder {
                Divider()
                Button(session.t(.styleFolder)) { session.begin(.rename(id)) }
                Button(session.t(.dissolveMenu)) { session.begin(.dissolve(id)) }
            }
        }
    }
}

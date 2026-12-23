import SwiftUI

private struct TileFrames: PreferenceKey {
    static let defaultValue: [Destination: CGRect] = [:]
    static func reduce(value: inout [Destination: CGRect], nextValue: () -> [Destination: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    func gridTarget(_ target: Destination) -> some View {
        background(GeometryReader { proxy in
            Color.clear.preference(key: TileFrames.self, value: [target: proxy.frame(in: .named("ApsioGrid"))])
        })
    }

    func gridSurface(_ pointer: GridPointer) -> some View {
        coordinateSpace(name: "ApsioGrid")
            .onPreferenceChange(TileFrames.self) { pointer.frames = $0 }
    }
}

// Internal reordering stays local. External documents use a separate drop destination.
@MainActor
final class GridPointer: ObservableObject {
    var frames: [Destination: CGRect] = [:]
    private var press: (id: String, origin: CGPoint, flags: NSEvent.ModifierFlags)?
    @Published private(set) var preview: (id: String, point: CGPoint)?
    var tracking: Bool { press != nil }

    func cancel(_ session: Session) {
        press = nil
        preview = nil
        session.hovering = nil
    }

    private func target(at point: CGPoint, moving item: String, in session: Session) -> Destination? {
        guard !session.readOnly else { return nil }
        for (target, frame) in frames where frame.contains(point) {
            switch target {
            case .slot: return session.canArrange ? target : nil
            case .center(let other):
                guard !session.batch(item).contains(other) else { return nil }
                if session.canArrange {
                    let x = (point.x - frame.minX) / frame.width
                    if x < 0.30 { return .before(other) }
                    if x > 0.70 { return .after(other) }
                    if session.layout.titles[item] != nil && session.apps[other] != nil { return .before(other) }
                    return target
                }
                if session.layout.titles[other] != nil { return target }
            case .group(let group):
                if session.layout.parent(of: item) != group && session.layout.canMove(item, to: group) { return target }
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
            guard !event.modifierFlags.contains(.control), !session.modal,
                  let id = session.grid.first(where: { frames[.center($0)]?.contains(p) == true }) else { return false }
            press = (id, p, event.modifierFlags)
            return true
        }
        guard let press, event.type == .leftMouseDragged || event.type == .leftMouseUp else { return false }
        let moved = preview != nil || hypot(p.x - press.origin.x, p.y - press.origin.y) > 5
        let destination = moved ? target(at: p, moving: press.id, in: session) : nil
        if event.type == .leftMouseDragged {
            if moved && !session.readOnly {
                preview = (press.id, p)
                if session.hovering != destination { session.hovering = destination }
            }
        } else {
            cancel(session)
            if let destination { session.drop(press.id, on: destination) }
            else if !moved && frames[.center(press.id)]?.contains(p) == true {
                if press.flags.contains(.command) || press.flags.contains(.shift) {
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
            Group {
                if let app = session.apps[preview.id] {
                    Image(nsImage: Icons.image(app)).resizable().interpolation(.high)
                } else {
                    Image(systemName: "folder.fill").font(.system(size: 50)).foregroundStyle(session.tint)
                }
            }
            .frame(width: session.preferences.iconSize, height: session.preferences.iconSize)
            .overlay(alignment: .topTrailing) {
                if session.batch(preview.id).count > 1 {
                    Text(String(session.batch(preview.id).count)).font(.headline).foregroundStyle(Theme.base)
                        .padding(6).background(session.tint, in: Circle())
                }
            }
            .opacity(0.90)
            .shadow(color: .black.opacity(0.65), radius: 11, y: 7)
            .position(preview.point)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

struct ApplicationGrid: View {
    @ObservedObject var session: Session

    var body: some View {
        let grid = session.grid
        GeometryReader { proxy in
            let cell = proxy.size.width / CGFloat(session.columns)
            let row = proxy.size.height / CGFloat(session.rows)
            ZStack {
                VStack(spacing: 0) {
                    ForEach(0..<session.rows, id: \.self) { r in
                        HStack(spacing: 0) {
                            ForEach(0..<session.columns, id: \.self) { c in
                                let index = r * session.columns + c
                                let id = grid.indices.contains(index) ? grid[index] : ""
                                if !id.isEmpty && !Layout.isGap(id) {
                                    IconTile(session: session, id: id, cell: cell, row: row).id(id)
                                } else {
                                    emptySlot(id, index).frame(width: cell, height: row)
                                }
                            }
                        }
                    }
                }
                if grid.allSatisfy(Layout.isGap) {
                    VStack(spacing: 13) {
                        Image(systemName: session.searching ? "magnifyingglass" : "folder")
                            .font(.system(size: 36, weight: .light)).foregroundStyle(session.tint)
                        Text(session.t(session.searching ? .noResults : .empty)).font(.title2.weight(.medium))
                        Text(session.t(session.searching ? .tryAgain : session.group == Session.recent ? .recentHint :
                                        session.atHome ? .emptyPage : .emptyHint)).foregroundStyle(Theme.muted)
                    }.allowsHitTesting(false)
                }
            }
        }
    }

    private func emptySlot(_ id: String, _ index: Int) -> some View {
        let slot = session.page * session.pageSize + index
        let hit = session.hovering == .slot(slot)
        return RoundedRectangle(cornerRadius: 13)
            .fill(hit ? session.tint.opacity(0.15) : Color.clear)
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(hit ? session.tint : Color.clear,
                        style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
            .padding(4).contentShape(Rectangle())
            .contextMenu {
                if session.canArrange && !id.isEmpty {
                    Button(session.t(.removeGap)) { session.removeSpace(id) }
                    Button(session.t(.compact)) { session.pack() }
                }
            }
            .gridTarget(.slot(slot))
    }
}

private struct IconTile: View {
    @ObservedObject var session: Session
    let id: String

    let cell: CGFloat
    let row: CGFloat
    @ViewState private var documentTarget = false
    private var size: CGFloat {
        min(session.preferences.iconSize, cell - 6, max(28, row - (session.preferences.showLabels ? labelHeight + 4 : 4)))
    }
    private var labelHeight: CGFloat { row < 87 ? 17 : 30 }
    private var style: FolderStyle { session.layout.styles?[id] ?? FolderStyle() }
    private var folder: Bool { session.layout.titles[id] != nil }
    private var selected: Bool { session.selection == id || session.marked.contains(id) }
    private var collecting: Bool { session.hovering == .center(id) || documentTarget }

    var body: some View {
        Button { session.activate(id) } label: {
            VStack(spacing: 1) {
                symbol
                    .frame(width: size, height: size)
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 3)
                if session.preferences.showLabels {
                    let name = session.label(id)
                    Text(name)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(row < 87 || (!name.contains(" ") && name.count < 18) ? 1 : 2)
                        .minimumScaleFactor(0.86)
                        .allowsTightening(true)
                        .truncationMode(.tail)
                        .multilineTextAlignment(.center)
                        .frame(width: cell - 6, height: labelHeight, alignment: .top)
                }
            }
            .frame(width: cell - 4, height: row - 3)
        }
        .buttonStyle(Press(fill: collecting ? session.tint.opacity(0.19) : (selected ? Theme.surface.opacity(0.10) : .clear),
                           radius: 15, border: collecting || selected ? session.tint.opacity(0.74) : .clear))
        .frame(width: cell, height: row)
        .overlay {
            if session.hovering == .before(id) || session.hovering == .after(id) {
                Capsule().fill(session.tint).frame(width: 3, height: 80)
                    .offset(x: (session.hovering == .before(id) ? -1 : 1) * (cell / 2 - 1))
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel((folder ? session.t(.folder) + " " : "") + session.label(id))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(session.pathTitle(id) + (session.apps[id].map { "\n" + $0.url.path } ?? ""))
        .overlay(alignment: .topTrailing) {
            if session.marked.contains(id) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.base, session.tint)
                    .padding(5).allowsHitTesting(false)
            }
        }
        .contextMenu { actions }
        .dropDestination(for: URL.self) { urls, _ in
            session.documents(urls, to: id)
        } isTargeted: { hit in documentTarget = hit && !folder && !session.modal }
        .gridTarget(.center(id))
    }

    @ViewBuilder private var symbol: some View {
        if let app = session.apps[id] {
            Image(nsImage: Icons.image(app)).resizable().interpolation(.high).scaledToFit()
        } else {
            let children = session.children(id).filter { !Layout.isGap($0) }
            let color = style.color?.swatch ?? Theme.surface
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(LinearGradient(colors: [color.opacity(style.color == nil ? 0.21 : 0.69), color.opacity(style.color == nil ? 0.075 : 0.28)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.line)
                if !style.symbol.isEmpty {
                    Text(style.symbol).font(.system(size: 32, weight: .medium))
                } else if children.isEmpty {
                    Image(systemName: "folder").font(.system(size: 27)).foregroundStyle(session.tint)
                } else {
                    VStack(spacing: 0) {
                        ForEach(0..<2, id: \.self) { row in
                            HStack(spacing: 0) {
                                ForEach(0..<2, id: \.self) { column in
                                    let index = row * 2 + column
                                    Group {
                                        if !children.indices.contains(index) {
                                            Color.clear
                                        } else if let app = session.apps[children[index]] {
                                            Image(nsImage: Icons.image(app)).resizable().interpolation(.high)
                                        } else {
                                            Image(systemName: "folder.fill").foregroundStyle(session.tint)
                                        }
                                    }.frame(width: 26, height: 26)
                                }
                            }
                        }
                    }
                }
            }
            .frame(width: 62, height: 62)
            .scaleEffect(size / 76)
        }
    }

    @ViewBuilder private var actions: some View {
        let parent = session.layout.parent(of: id) ?? Layout.home
        Button(session.t(.open)) { session.activate(id) }
        if session.searching || session.catalogView {
            Button(session.t(.locate)) { session.locate(id) }
        }
        if !session.readOnly {
            if !folder {
                Button(session.t(session.favoriteIDs.contains(id) ? .unfavorite : .favorite)) { session.pin(id) }
            }
            Button(session.t(session.marked.contains(id) ? .clearMarks : .select)) {
                if session.marked.contains(id) { session.clearSelection() } else { session.mark(id) }
            }
            Divider()
            Button(session.t(.homeFirst)) { session.move(id, into: Layout.home, at: .first) }
            if parent != Layout.home {
                Button(session.t(.toHome)) { session.move(id, into: Layout.home) }
            }
            if parent != Layout.rare {
                Button(session.t(.toRare)) { session.move(id, into: Layout.rare) }
            }
            Menu(session.t(.moveTo)) {
                ForEach([Layout.home, Layout.rare] + session.folders, id: \.self) { group in
                    if session.layout.canMove(id, to: group) {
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

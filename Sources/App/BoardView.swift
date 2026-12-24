import SwiftUI
import UniformTypeIdentifiers

struct BoardView: View {
    @ObservedObject var session: Session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let state = session.boardState {
                BoardCanvas(session: session, page: state.page)
                    .id(state.page.id)
                    .transition(.push(from: state.movingForward ? .trailing : .leading))
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(session.tint)
                    Text(session.t(.boardUnreadable)).foregroundStyle(Theme.muted)
                    Button(session.t(.tryAgain), action: session.loadBoards)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .animation(session.preferences.motion.animation(.pages, reduceMotion: reduceMotion), value: session.surfacePage?.id)
        .clipped()
    }
}

private struct BoardCanvas: View {
    @ObservedObject var session: Session
    let page: BoardPage

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if !page.widgets.isEmpty {
                        BoardWidgets(session: session, page: page)
                            .padding(.horizontal, 3).padding(.bottom, 3)
                    }
                    ForEach(page.groups) { group in
                        BoardSection(session: session, page: page, group: group).id(group.id)
                    }
                }
                .padding(.vertical, 3)
            }
            .onChange(of: session.boardCursor, initial: true) { _, id in
                if let id { reader.scrollTo(id) }
            }
            .onChange(of: page.groups.count) { old, new in
                if new > old, let id = page.groups.last?.id { reader.scrollTo(id, anchor: .bottom) }
            }
        }
    }
}

/// Home keeps its normal page capacity and manual icon slots, even on a short screen.
/// Only pages with user-added content need a vertical scroll view.
struct HomeGrid: View {
    @ObservedObject var session: Session
    @ObservedObject var cursor: Session.Cursor
    let page: BoardPage
    private enum Anchor: Hashable { case top, row(Int) }

    var body: some View {
        GeometryReader { proxy in
            let viewport = proxy.frame(in: .named("ApsioGrid"))
            let rows = session.rows
            let gridHeight = max(proxy.size.height, CGFloat(rows) * (session.preferences.iconSize + 33))
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 15) {
                        if !page.widgets.isEmpty {
                            BoardWidgets(session: session, page: page)
                                .padding(.horizontal, 3).padding(.bottom, 3)
                        }
                        if page.hasHomeGroups {
                            ForEach(page.groups) { group in
                                BoardSection(session: session, page: page, group: group)
                                    .gridTarget(.homeGroup(group.id), within: viewport)
                                    .id(group.id)
                            }
                        }
                        if !session.grid.isEmpty {
                            VStack(spacing: 5) {
                                if page.hasHomeGroups {
                                    HStack(spacing: 10) {
                                        Text(session.t(.homeApps)).font(.system(size: 16, weight: .semibold))
                                        Rectangle().fill(Theme.line).frame(height: 1)
                                    }
                                    .padding(.horizontal, 6).frame(height: 28)
                                }
                                ApplicationGrid(session: session, viewport: viewport)
                                    .frame(height: gridHeight)
                                    .background {
                                        VStack(spacing: 0) {
                                            ForEach(0..<rows, id: \.self) { i in
                                                Color.clear.frame(height: gridHeight / CGFloat(rows)).id(Anchor.row(i))
                                            }
                                        }.allowsHitTesting(false)
                                    }
                            }
                        }
                    }
                    .padding(.vertical, 3).id(Anchor.top)
                }
                .onChange(of: session.page) { _, _ in reader.scrollTo(Anchor.top, anchor: .top) }
                .onChange(of: session.presentation) { _, _ in reader.scrollTo(Anchor.top, anchor: .top) }
                .onChange(of: session.boardCursor, initial: true) { _, id in
                    if let id { reader.scrollTo(id) }
                }
                .onChange(of: cursor.id, initial: true) { _, id in
                    if let id, let index = session.grid.firstIndex(of: id) {
                        reader.scrollTo(Anchor.row(index / session.columns))
                    }
                }
                .onChange(of: page.groups.count) { old, new in
                    if new > old, let id = page.groups.last?.id { reader.scrollTo(id, anchor: .bottom) }
                }
                .onChange(of: page.widgets) { _, _ in reader.scrollTo(Anchor.top, anchor: .top) }
            }
        }
    }
}

private struct BoardSection: View {
    @ObservedObject var session: Session
    let page: BoardPage
    let group: BoardGroup

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 10) {
                Text(session.groupTitle(group)).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    .truncationMode(.middle).layoutPriority(1)
                Rectangle().fill(Theme.line).frame(height: 1)
                if session.canEditSurface {
                    Menu {
                        BoardAddItems(session: session, group: group.id)
                    } label: { actionIcon("plus") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(session.t(.boardAdd) + " · " + session.groupTitle(group))
                    .help(session.t(.boardAdd))
                    Menu {
                        groupActions
                    } label: { actionIcon("ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(session.t(.actions) + " · " + session.groupTitle(group))
                    .help(session.t(.actions))
                }
            }
            .frame(height: 28).padding(.horizontal, 6)
            .contextMenu { if session.canEditSurface { groupActions } }
            if group.items.isEmpty {
                emptyGroup
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 32), spacing: 0),
                                         count: session.columns), spacing: 4) {
                    ForEach(group.items) { item in
                        BoardShortcut(session: session, item: item, group: group.id)
                            .id(item.id)
                    }
                }
            }
        }
        .padding(.bottom, 6)
        .background(session.hovering == .homeGroup(group.id) ? session.tint.opacity(0.13) : .clear,
                    in: RoundedRectangle(cornerRadius: 16))
        .modifier(BoardDrop(session: session, group: group.id, anchor: nil))
    }

    private func actionIcon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.muted).frame(width: 26, height: 26)
            .background(Theme.surface.opacity(0.055), in: Circle())
    }

    @ViewBuilder private var groupActions: some View {
        Button(session.t(.boardRenameGroup)) { session.editBoard(.group, target: group.id) }
        if page.groups.count > 1 {
            Button(session.t(.boardUp)) { session.nudgeBoard(-1, group: group.id) }
                .disabled(page.groups.first?.id == group.id)
            Button(session.t(.boardDown)) { session.nudgeBoard(1, group: group.id) }
                .disabled(page.groups.last?.id == group.id)
        }
        if page.groups.count > 1 || session.atHome {
            Divider()
            Button(session.t(.boardDeleteGroup), role: .destructive) {
                session.editBoard(.deleteGroup, target: group.id)
            }
        }
    }

    private var emptyGroup: some View {
        VStack(spacing: 15) {
            if session.canEditSurface {
                Text(session.t(.boardEmpty)).foregroundStyle(Theme.muted).font(.system(size: 14))
                HStack(spacing: 10) {
                    Button { session.editBoard(.website, group: group.id) } label: {
                        Label(session.t(.boardAddSite), systemImage: "globe").foregroundStyle(Theme.base)
                            .padding(.horizontal, 15).frame(height: 34)
                    }
                    .buttonStyle(Press(fill: session.tint))
                    Button { session.editBoard(.application, group: group.id) } label: {
                        Label(session.t(.boardAddApp), systemImage: "app.dashed")
                            .padding(.horizontal, 15).frame(height: 34)
                    }
                    .buttonStyle(Press(fill: Theme.surface.opacity(0.07), border: Theme.line))
                }.font(.system(size: 13, weight: .semibold))
            } else {
                Text(session.t(.empty)).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 128)
        .background(Theme.surface.opacity(0.025), in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [4, 5]))
        }
        .padding(4)
    }
}

private struct BoardShortcut: View {
    @ObservedObject var session: Session
    let item: BoardItem
    let group: UUID

    private var app: Installed? {
        guard case .app(let bookmark) = item.target else { return nil }
        return bookmark.resolve(in: session.apps)
    }

    private var name: String {
        switch item.target {
        case .app(let bookmark): return app?.name ?? bookmark.fallback
        case .site(let site): return site.name
        }
    }

    private var hint: String {
        if case .site(let site) = item.target { return name + "\n" + site.address }
        return app == nil ? session.t(.boardMissingApp) : name
    }

    var body: some View {
        let side = CGFloat(session.preferences.iconSize)
        let selected = session.boardCursor == item.id
        Button { session.activateShortcut(item.id) } label: {
            VStack(spacing: 0) {
                symbol(side)
                    .frame(width: side, height: side)
                    .shadow(color: .black.opacity(0.2), radius: 3, y: 2)
                if session.preferences.showLabels {
                    Text(name).font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1).minimumScaleFactor(0.86).padding(.horizontal, 3)
                        .frame(maxWidth: .infinity, minHeight: 18)
                }
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(Press(fill: selected ? session.tint.opacity(0.12) : .clear,
                           radius: 14, border: selected ? session.tint.opacity(0.68) : .clear))
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(hint)
        .contextMenu { actions }
        .modifier(BoardDrop(session: session, group: group, anchor: item.id))
    }

    @ViewBuilder private func symbol(_ side: CGFloat) -> some View {
        if case .site(let site) = item.target {
            WebsiteBadge(site: site, tint: session.tint, side: side * 0.81)
        } else if let app {
            Image(nsImage: Icons.image(app)).resizable().interpolation(.high).scaledToFit()
        } else {
            Image(systemName: "questionmark.app.dashed").font(.system(size: side * 0.63)).foregroundStyle(Theme.muted)
        }
    }

    @ViewBuilder private var actions: some View {
        Button(session.t(.open)) { session.activateShortcut(item.id) }
        if case .site(let site) = item.target {
            Button(session.t(.copy)) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(site.address, forType: .string)
            }
            if session.canEditSurface {
                Button(session.t(.boardEditSite)) { session.editBoard(.website, group: group, target: item.id) }
            }
        } else if let app {
            Button(session.t(.locate)) { session.locate(app.id) }
        }
        if session.canEditSurface {
            Divider()
            if let items = session.surfacePage?.groups.first(where: { $0.id == group })?.items,
               let index = items.firstIndex(where: { $0.id == item.id }), items.count > 1 {
                Button(session.t(.shiftLeft)) {
                    if index > 0 { session.moveShortcut(item.id, to: group, before: items[index - 1].id) }
                }.disabled(index == 0)
                Button(session.t(.shiftRight)) {
                    let next = index + 2 < items.count ? items[index + 2].id : nil
                    session.moveShortcut(item.id, to: group, before: next)
                }.disabled(index + 1 == items.count)
            }
            if (session.onBoard && session.boardCount > 1) || (session.surfacePage?.groups.count ?? 0) > 1 {
                BoardDestinationMenu(session: session, action: .move(id: item.id, from: group))
            }
            Button(session.t(.boardRemove), role: .destructive) { session.removeShortcut(item.id) }
        }
    }
}

/// Keep drag identities inside Apsio. Dropping a website from a browser opens a draft.
private struct BoardDrop: ViewModifier {
    let session: Session
    let group: UUID
    let anchor: UUID?
    @ViewState private var hovering = false
    private static let internalID = "local.projectresume.board-shortcut"

    @ViewBuilder func body(content: Content) -> some View {
        if !session.canEditSurface { content }
        else if let anchor {
            content.onDrag {
                let provider = NSItemProvider()
                provider.registerDataRepresentation(forTypeIdentifier: Self.internalID, visibility: .ownProcess) { done in
                    done(Data(anchor.uuidString.utf8), nil)
                    return nil
                }
                return provider
            }
            .onDrop(of: [Self.internalID], isTargeted: $hovering, perform: receive)
            .overlay(alignment: .leading) {
                if hovering { Capsule().fill(session.tint).frame(width: 3).padding(.vertical, 8).allowsHitTesting(false) }
            }
        } else {
            content.contentShape(Rectangle())
                .onDrop(of: [Self.internalID, UTType.url.identifier], isTargeted: $hovering, perform: receive)
                .background(hovering ? session.tint.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func receive(_ providers: [NSItemProvider]) -> Bool {
        guard let source = providers.first, providers.count == 1, !session.modal, session.canEditSurface else { return false }
        let page = session.surfacePage?.id
        if source.hasItemConformingToTypeIdentifier(Self.internalID) {
            source.loadDataRepresentation(forTypeIdentifier: Self.internalID) { data, _ in
                guard let data, let id = UUID(uuidString: String(decoding: data, as: UTF8.self)) else { return }
                Task { @MainActor in
                    if session.surfacePage?.id == page { session.moveShortcut(id, to: group, before: anchor) }
                }
            }
            return true
        }
        guard source.hasItemConformingToTypeIdentifier(UTType.url.identifier) else { return false }
        _ = source.loadTransferable(type: URL.self) { result in
            Task { @MainActor in
                guard (session.atHome || session.onBoard), session.surfacePage?.id == page, !session.modal else { return }
                guard let url = try? result.get(), BoardSite.url(url.absoluteString) != nil else {
                    session.boardIssue = .boardInvalidURL
                    return
                }
                session.editBoard(.website, group: group, url: url)
            }
        }
        return true
    }
}

struct WebsiteBadge: View {
    let site: BoardSite
    let tint: Color
    let side: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
        ZStack {
            if let photo = site.picture, let image = FolderImages.image(photo) {
                shape.fill(Color(white: 0.97))
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                    .frame(width: side * 0.74, height: side * 0.74).clipShape(shape)
            } else {
                shape.fill(Theme.panel)
                shape.fill(LinearGradient(colors: [tint.opacity(0.33), tint.opacity(0.05)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                Text(String(site.name.prefix(1)).uppercased())
                    .font(.system(size: side * 0.56, weight: .semibold, design: .rounded))
                    .foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
        .frame(width: side, height: side)
        .overlay(shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.45), Theme.line],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing)))
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "arrow.up.right").font(.system(size: side * 0.175, weight: .heavy))
                .foregroundStyle(Theme.base).frame(width: side * 0.34, height: side * 0.34)
                .background(tint, in: Circle())
                .overlay(Circle().strokeBorder(Theme.base, lineWidth: 1.6))
                .offset(x: side * 0.045, y: side * 0.045)
        }
        .accessibilityHidden(true)
    }
}

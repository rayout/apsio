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
        GeometryReader { proxy in
            let viewport = proxy.frame(in: .named("ApsioGrid"))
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
                    .pageScrollArea(page.id, in: viewport)
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: session.boardCursor, initial: true) { _, id in
                    if let id { reader.scrollTo(id) }
                }
                .onChange(of: page.groups.count) { old, new in
                    if new > old, let id = page.groups.last?.id { reader.scrollTo(id, anchor: .bottom) }
                }
            }
        }
    }
}

/// Measure the extras at their natural height, then give remaining space to the
/// existing icon slots. Overflow only when the rows would become hard to read.
private struct HomeLayout: SwiftUI.Layout {
    let viewport: CGSize
    let minimumGrid: CGFloat
    let rows: Int
    let occupiedRows: Int
    let captionSpace: CGFloat

    private func heights(_ subviews: Subviews) -> (top: CGFloat, grid: CGFloat, content: CGFloat) {
        let top = subviews[0].sizeThatFits(.init(width: viewport.width, height: nil)).height.rounded(.up)
        guard subviews.count == 2 else { return (top, 0, top) }
        let remaining = viewport.height - top
        if remaining >= minimumGrid { return (top, remaining, viewport.height) }
        // A short final page may still fit below the widgets. Size its occupied
        // rows to the space left, without making empty slots consume wheel events.
        // GridPage divides the proposed height by the configured row count.
        if occupiedRows > 0, occupiedRows < rows {
            let fitted = (remaining - captionSpace) * CGFloat(rows) / CGFloat(occupiedRows) + captionSpace
            if fitted >= minimumGrid { return (top, min(fitted, viewport.height), viewport.height) }
        }
        // At the bottom, one full grid should fit exactly. Size all slots as on a
        // regular page but do not require scrolling past unused trailing rows.
        let occupied = ((viewport.height - captionSpace) * CGFloat(occupiedRows) / CGFloat(rows) + captionSpace).rounded(.up)
        return (top, viewport.height, max(viewport.height, top + occupied))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = heights(subviews)
        return CGSize(width: viewport.width, height: result.content)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = heights(subviews)
        subviews[0].place(at: bounds.origin, anchor: .topLeading,
                          proposal: .init(width: bounds.width, height: result.top))
        if subviews.count == 2 {
            subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY + result.top), anchor: .topLeading,
                              proposal: .init(width: bounds.width, height: result.grid))
        }
    }
}

struct HomeGrid: View {
    @ObservedObject var session: Session
    @ObservedObject var cursor: Session.Cursor
    let page: BoardPage
    let pointer: GridPointer
    let screen: GridScreen
    let leaving: Bool
    private enum Anchor: Hashable { case top, row(Int) }

    var body: some View {
        GeometryReader { proxy in
            let viewport = proxy.frame(in: .named("ApsioGrid"))
            let rows = session.rows
            let minimum = min(session.preferences.showLabels ? 60.0 : 48.0, viewport.height / CGFloat(rows) * 0.8)
            let occupiedRows = (screen.items.count + session.columns - 1) / session.columns
            let dividers = screen.dividers
            let captionSpace = CGFloat(dividers.count) * GridRows.caption
            let hasGrid = occupiedRows > 0
            ScrollViewReader { reader in
                ScrollView {
                    HomeLayout(viewport: proxy.size, minimumGrid: minimum * CGFloat(rows) + captionSpace,
                               rows: rows, occupiedRows: occupiedRows, captionSpace: captionSpace) {
                        VStack(alignment: .leading, spacing: 8) {
                            if !page.widgets.isEmpty {
                                BoardWidgets(session: session, page: page)
                                    .padding(.horizontal, 3)
                            }
                            if page.hasHomeGroups {
                                ForEach(page.groups) { group in
                                    BoardSection(session: session, page: page, group: group, home: true)
                                        .gridTarget(.homeGroup(group.id), within: viewport)
                                        .id(group.id)
                                }
                                if hasGrid {
                                    Rectangle().fill(Theme.line).frame(height: 1)
                                        .padding(.horizontal, 6)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 3).padding(.bottom, 6)
                        .id(Anchor.top)
                        if hasGrid {
                            GridPage(session: session, screen: screen, leaving: leaving, viewport: viewport)
                                .background {
                                    GeometryReader { grid in
                                        let metrics = GridRows(height: grid.size.height, rows: rows, dividers: dividers)
                                        VStack(spacing: 0) {
                                            ForEach(0..<rows, id: \.self) { i in
                                                Color.clear.frame(height: metrics.extent(i)).id(Anchor.row(i))
                                            }
                                        }
                                    }.allowsHitTesting(false)
                                }
                                .accessibilityElement(children: .contain)
                                .accessibilityLabel(session.t(.homeApps))
                        }
                    }
                    .pageScrollArea(page.id, in: viewport)
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: session.presentation) { _, _ in reader.scrollTo(Anchor.top, anchor: .top) }
                .onReceive(session.resetViewport) { _ in
                    if pointer.scrollAreas[page.id]?.canScrollUp == true {
                        reader.scrollTo(Anchor.top, anchor: .top)
                    }
                }
                .onChange(of: session.boardCursor, initial: true) { _, id in
                    if !leaving, let id { reader.scrollTo(id) }
                }
                .onChange(of: cursor.id, initial: true) { _, id in
                    if !leaving, let id, let index = screen.items.firstIndex(of: id) {
                        reader.scrollTo(Anchor.row(index / session.columns))
                    }
                }
                .onChange(of: page.groups.count) { old, new in
                    if new > old, let id = page.groups.last?.id { reader.scrollTo(id, anchor: .bottom) }
                }
                .onChange(of: page.widgets) { _, _ in reader.scrollTo(Anchor.top, anchor: .top) }
                .onChange(of: page.usesCompactWidgets) { _, _ in reader.scrollTo(Anchor.top, anchor: .top) }
            }
        }
    }
}

private struct BoardSection: View {
    @ObservedObject var session: Session
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @ViewState private var hovered = false
    let page: BoardPage
    let group: BoardGroup
    var home = false

    var body: some View {
        Group {
            if home && group.items.count <= 3 {
                inlineGroup
            } else {
                VStack(spacing: home ? 1 : 5) {
                    HStack(spacing: 10) {
                        title
                        Rectangle().fill(Theme.line).frame(height: 1)
                        controls
                    }
                    .frame(height: 28).padding(.horizontal, 6)
                    .contextMenu { if session.canEditSurface { groupActions } }
                    if group.items.isEmpty {
                        emptyGroup
                    } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 32), spacing: 0),
                                                 count: session.columns), spacing: 4) {
                            ForEach(group.items) { item in
                                BoardShortcut(session: session, item: item, group: group.id,
                                              style: home ? .compact : .regular)
                                    .id(item.id)
                            }
                        }
                    }
                }
                .padding(.bottom, home ? 0 : 6)
            }
        }
        .background(session.hovering == .homeGroup(group.id) ? session.tint.opacity(0.13) : .clear,
                    in: RoundedRectangle(cornerRadius: 16))
        .modifier(BoardDrop(session: session, group: group.id, anchor: nil))
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }

    private var title: some View {
        Text(session.groupTitle(group))
            .font(.system(size: home ? 14 : 16, weight: .semibold)).lineLimit(1)
            .truncationMode(.middle).layoutPriority(1)
            .help(session.groupTitle(group))
    }

    private var inlineGroup: some View {
        HStack(spacing: 10) {
            title
                .frame(maxWidth: 150, alignment: .leading).fixedSize(horizontal: true, vertical: false)
                .contextMenu { if session.canEditSurface { groupActions } }
            Rectangle().fill(Theme.line).frame(width: 1, height: 23)
            if group.items.isEmpty {
                emptyGroup
            } else {
                ForEach(group.items) { item in
                    BoardShortcut(session: session, item: item, group: group.id, style: .inline)
                        .id(item.id)
                }
            }
            Spacer(minLength: 0)
            controls
        }
        .padding(.horizontal, 6)
        .frame(height: 52)
    }

    @ViewBuilder private var controls: some View {
        if session.canEditSurface {
            let visible = !session.preferences.windowMode.simplified || hovered || voiceOver || session.editingLayout
            groupControls.opacity(visible ? 1 : 0).allowsHitTesting(visible)
        }
    }

    private var groupControls: some View {
        HStack(spacing: 10) {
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
                if !home {
                    Text(session.t(.boardEmpty)).foregroundStyle(Theme.muted).font(.system(size: 14))
                }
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
                    #if WINDOW_TESTS
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                        WindowTests.addAppFrames[group.id] = $0
                    }
                    #endif
                }.font(.system(size: 13, weight: .semibold))
            } else {
                Text(session.t(.empty)).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, minHeight: home ? 44 : 128)
        .background(Theme.surface.opacity(0.025), in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [4, 5]))
        }
        .padding(4)
    }
}

private struct BoardShortcut: View {
    enum Style { case regular, compact, inline }
    @ObservedObject var session: Session
    let item: BoardItem
    let group: UUID
    var style: Style = .regular
    @ViewState private var hovered = false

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
        let inline = style == .inline
        let side = min(CGFloat(session.preferences.iconSize), inline ? 42 : (style == .compact ? 54 : .infinity))
        let layout = inline ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(spacing: 0))
        let selected = session.boardCursor == item.id
        Button { session.activateShortcut(item.id) } label: {
            layout {
                symbol(side)
                    .frame(width: side, height: side)
                    .shadow(color: .black.opacity(0.2), radius: 3, y: 2)
                if session.preferences.showLabels {
                    Text(name).font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1).minimumScaleFactor(0.86).padding(.horizontal, 3)
                        .frame(maxWidth: inline ? nil : .infinity, minHeight: 18)
                        .opacity(session.preferences.labelStyle != .smart || selected || hovered ||
                                 session.editingLayout || app == nil ? 1 : 0)
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, inline ? 5 : 0)
            .frame(maxWidth: inline ? nil : .infinity)
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(Press(fill: selected ? session.tint.opacity(0.12) : .clear,
                           radius: 14, border: selected ? session.tint.opacity(0.68) : .clear))
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { hovered = $0 }
        .help(hint)
        .contextMenu { actions }
        .modifier(BoardDrop(session: session, group: group, anchor: item.id, app: app))
        #if WINDOW_TESTS
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
            WindowTests.boardItemFrames[item.id] = $0
        }
        #endif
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
            AppCommands(session: session, app: app)
            Button(session.t(.locate)) { session.locate(app.id) }
            if session.atHome && !session.readOnly {
                Button(session.t(session.favoriteIDs.contains(app.id) ? .unfavorite : .favorite)) { session.pin(app.id) }
            }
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
    @ObservedObject var session: Session
    let group: UUID
    let anchor: UUID?
    var app: Installed? = nil
    @ViewState private var hovering = false
    private static let internalID = "local.projectresume.board-shortcut"

    @ViewBuilder func body(content: Content) -> some View {
        if !session.canEditSurface {
            if app != nil {
                content.onDrop(of: [UTType.fileURL.identifier], isTargeted: $hovering, perform: receive)
                    .overlay {
                        if hovering {
                            RoundedRectangle(cornerRadius: 13).strokeBorder(session.tint, lineWidth: 2)
                                .allowsHitTesting(false)
                        }
                    }
            } else { content }
        }
        else if let anchor {
            content.onDrag {
                let provider = NSItemProvider()
                provider.registerDataRepresentation(forTypeIdentifier: Self.internalID, visibility: .ownProcess) { done in
                    done(Data(anchor.uuidString.utf8), nil)
                    return nil
                }
                // Home shortcuts retain their own drag identity for reordering.
                // Only an app shortcut offers a local URL to the Favorites strip.
                if let appURL = app?.url, session.atHome {
                    provider.registerDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier,
                                                        visibility: .ownProcess) { done in
                        done(appURL.dataRepresentation, nil)
                        return nil
                    }
                }
                return provider
            }
            .onDrop(of: app == nil ? [Self.internalID] : [Self.internalID, UTType.fileURL.identifier],
                    isTargeted: $hovering, perform: receive)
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
        guard let source = providers.first, !session.modal else { return false }
        let profile = session.profiles.selected
        let page = session.surfacePage?.id
        if source.hasItemConformingToTypeIdentifier(Self.internalID) {
            guard session.canEditSurface, providers.count == 1 else { return false }
            source.loadDataRepresentation(forTypeIdentifier: Self.internalID) { data, _ in
                guard let data, let id = UUID(uuidString: String(decoding: data, as: UTF8.self)) else { return }
                Task { @MainActor in
                    if session.profiles.selected == profile, session.surfacePage?.id == page {
                        session.moveShortcut(id, to: group, before: anchor)
                    }
                }
            }
            return true
        }
        if let app, let anchor, providers.allSatisfy({ $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) {
            // Drop providers can finish asynchronously. Keep the order and
            // deliver once, only if the original shortcut is still in place.
            Task { @MainActor in
                var files: [URL] = []
                for provider in providers {
                    let url: URL? = await withCheckedContinuation { reply in
                        _ = provider.loadTransferable(type: URL.self) { result in
                            reply.resume(returning: try? result.get())
                        }
                    }
                    guard let url else { return }
                    files.append(url)
                }
                guard session.profiles.selected == profile, session.surfacePage?.id == page,
                      let item = session.surfacePage?.shortcuts.first(where: { $0.id == anchor }),
                      case .app(let bookmark) = item.target,
                      bookmark.resolve(in: session.apps)?.id == app.id else { return }
                _ = session.documents(files, to: app.id)
            }
            return true
        }
        guard session.canEditSurface, providers.count == 1,
              !source.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else { return false }
        guard source.hasItemConformingToTypeIdentifier(UTType.url.identifier) else { return false }
        _ = source.loadTransferable(type: URL.self) { result in
            Task { @MainActor in
                guard (session.atHome || session.onBoard), session.profiles.selected == profile,
                      session.surfacePage?.id == page, !session.modal else { return }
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

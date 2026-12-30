import SwiftUI

struct BoardAddMenu: View {
    @ObservedObject var session: Session
    private var compact: Bool { session.preferences.compactHeader }

    @ViewBuilder var commands: some View {
        if session.atHome {
            Button(action: session.createFolder) {
                Label(session.t(.newFolder), systemImage: "folder.badge.plus")
            }
            DividerCommand(session: session)
            Button { session.editBoard(.favorite) } label: {
                Label(session.t(.favorite), systemImage: "star")
            }
            Divider()
            GridWidgetMenu(session: session)
            if session.preferences.hideHomeExtras {
                Button(session.t(.homeShow)) { session.preferences.hideHomeExtras = false }
            } else if session.homeState == nil {
                Button(session.t(.tryAgain), action: session.loadHome)
            } else {
                addItems
                if session.homeState?.book.pages.contains(where: \.hasHomeContent) == true ||
                    session.layout.gridWidgets?.isEmpty == false {
                    Divider()
                    Button(session.t(.homeHide)) { session.preferences.hideHomeExtras = true }
                }
            }
        } else {
            addItems
            Divider()
            Button { session.editBoard(.page) } label: {
                Label(session.t(.boardNew), systemImage: "plus.rectangle.on.rectangle")
            }
        }
    }

    var body: some View {
        Menu {
            commands
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "plus").font(.system(size: 15, weight: .medium))
                if !compact { Text(session.t(.boardAdd)).font(.system(size: 13, weight: .semibold)) }
            }
            .foregroundStyle(session.tint)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .padding(.horizontal, compact ? 0 : 11)
        .frame(minWidth: 34, minHeight: 34)
        .background(session.tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(session.tint.opacity(0.18)).allowsHitTesting(false))
        .disabled(session.atHome ? session.readOnly : !session.canEditBoards)
        .accessibilityLabel(session.t(.boardAdd))
        .help(session.t(.boardAdd))
        #if WINDOW_TESTS
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.addMenuFrame = $0 }
        #endif
    }
    @ViewBuilder private var addItems: some View {
        if !session.atHome || session.preferences.elements.groups {
            BoardAddItems(session: session, group: nil)
            Divider()
            Button { session.editBoard(.group) } label: {
                Label(session.t(.boardNewGroup), systemImage: "square.grid.3x1.below.line.grid.1x2")
            }
        } else {
            Button(session.t(.viewShowGroups)) { session.preferences.elements.groups = true }
        }
        if !session.atHome || session.preferences.elements.widgets {
            widgetMenu
        } else {
            Button(session.t(.viewShowWidgets)) { session.preferences.elements.widgets = true }
        }
    }

    private var widgetMenu: some View {
        Menu {
            ForEach(BoardWidget.allCases, id: \.self) { widget in
                Toggle(session.t(widget.title), isOn: Binding(
                    get: { session.surfacePage?.widgets.contains(widget) == true },
                    set: { _ in session.toggleWidget(widget) }
                ))
            }
            if let page = session.surfacePage, !page.widgets.isEmpty {
                Divider()
                WidgetSizeToggle(session: session, page: page)
            }
            Divider()
            Button { session.editBoard(.widgetHelp) } label: {
                Label(session.t(.boardAppleWidgets) + "…", systemImage: "iphone")
            }
        } label: { Label(session.t(.boardWidgets), systemImage: "rectangle.3.group") }
    }
}

struct WidgetSizeToggle: View {
    let session: Session
    let page: BoardPage

    var body: some View {
        Toggle(session.t(.compactWidgets), isOn: Binding(
            get: { page.usesCompactWidgets },
            set: { session.setCompactWidgets($0, on: page.id) }
        ))
    }
}

struct HomeShortcutMenu: View {
    let session: Session
    let app: Installed

    var body: some View {
        if let page = session.homePage, page.groups.count > 1 {
            Menu(session.t(.homeShortcut)) {
                ForEach(page.groups) { group in
                    Button(session.groupTitle(group)) { session.addHomeShortcut(app, group: group.id) }
                        .disabled(group.contains(app, in: session.apps))
                }
            }
        } else {
            Button(session.t(.homeShortcut)) { session.addHomeShortcut(app) }
                .disabled(session.homePage?.groups.first?.contains(app, in: session.apps) == true)
        }
    }
}

struct DividerCommand: View {
    let session: Session

    var body: some View {
        if session.canArrange && !session.dividerRows.isEmpty {
            let full = session.pageDividers.count == session.dividerRows.count
            Button { session.editDivider() } label: {
                Label(session.t(full ? .editDivider : .addDivider), systemImage: "rectangle.split.1x2")
            }
        }
    }
}

struct BoardAddItems: View {
    let session: Session
    let group: UUID?

    var body: some View {
        Button { session.editBoard(.website, group: group) } label: {
            Label(session.t(.boardAddSite), systemImage: "globe")
        }
        Button { session.editBoard(.application, group: group) } label: {
            Label(session.t(.boardAddApp), systemImage: "app.dashed")
        }
    }
}

struct BoardPageMenu: View {
    @ObservedObject var session: Session
    private var compact: Bool { session.preferences.compactHeader }

    @ViewBuilder var commands: some View {
        if let page = session.currentBoard {
            let first = session.boardState?.book.start == page.id
            ForEach(session.boardState?.book.pages ?? []) { candidate in
                Button { session.selectBoard(candidate.id) } label: {
                    if candidate.id == page.id { Label(session.boardTitle(candidate.id), systemImage: "checkmark") }
                    else { Text(session.boardTitle(candidate.id)) }
                }
            }
            if session.canEditBoards {
                Divider()
                Toggle(session.t(.boardStart), isOn: Binding(get: { first }, set: { _ in session.toggleStartBoard() }))
                Button(session.t(.boardRename)) { session.editBoard(.page, target: page.id) }
                Button(session.t(.boardNew)) { session.editBoard(.page) }
                if session.boardCount > 1 {
                    Divider()
                    Button(session.t(.shiftLeft)) { session.nudgeBoard(-1) }.disabled(session.boardNumber == 0)
                    Button(session.t(.shiftRight)) { session.nudgeBoard(1) }.disabled(session.boardNumber + 1 == session.boardCount)
                    Button(session.t(.boardDelete), role: .destructive) { session.editBoard(.deletePage, target: page.id) }
                }
            }
        }
    }

    var body: some View {
        if let page = session.currentBoard {
            let first = session.boardState?.book.start == page.id
            Menu {
                commands
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: first ? "pin.fill" : "rectangle.stack")
                        .font(.system(size: compact ? 15 : 12, weight: .medium))
                        .foregroundStyle(first ? session.tint : Theme.muted)
                    if !compact { Text(session.boardTitle(page.id)).lineLimit(1).truncationMode(.middle) }
                }
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text)
            }
            .menuStyle(.borderlessButton).menuIndicator(.visible)
            .frame(width: compact ? 46 : 182, height: 32)
            .background(Theme.surface.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
            .help(session.t(.boards) + " · " + session.boardTitle(page.id))
            .accessibilityLabel(session.boardTitle(page.id))
        }
    }
}

struct BoardDestinationMenu: View {
    enum Action {
        case add(Installed)
        case move(id: UUID, from: UUID)
    }

    let session: Session
    let action: Action

    private var title: Phrase {
        if case .add = action { return .boardTo }
        return .moveTo
    }

    var body: some View {
        let pages = session.boardState?.book.pages ?? []
        Menu(session.t(title)) {
            if case .move = action, let home = session.homePage {
                ForEach(home.groups) { group in option(home, group, title: session.groupTitle(group)) }
            } else {
                destinations(pages)
            }
        }
    }

    @ViewBuilder private func destinations(_ pages: [BoardPage]) -> some View {
        ForEach(pages) { page in
            if page.groups.count == 1, let group = page.groups.first {
                option(page, group, title: session.boardTitle(page.id))
            } else if pages.count == 1 {
                ForEach(page.groups) { group in option(page, group, title: session.groupTitle(group)) }
            } else {
                Menu(session.boardTitle(page.id)) {
                    ForEach(page.groups) { group in option(page, group, title: session.groupTitle(group)) }
                }
            }
        }
    }

    private func option(_ page: BoardPage, _ group: BoardGroup, title: String) -> some View {
        let disabled: Bool
        switch action {
        case .move(_, let from): disabled = group.id == from
        case .add(let app):
            disabled = group.contains(app, in: session.apps)
        }
        return Button(title) {
            switch action {
            case .add(let app): session.addToBoard(app, page: page.id, group: group.id)
            case .move(let id, _): session.moveShortcut(id, to: group.id)
            }
        }.disabled(disabled)
    }
}

struct BoardFooter: View {
    @ObservedObject var session: Session

    var body: some View {
        HStack(spacing: 7) {
            if let error = session.boardIssue ?? session.notice?.key {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(session.tint)
                Text(session.t(error, session.notice?.context ?? "")).foregroundStyle(session.tint).lineLimit(2)
                if error == .boardMissingApp {
                    Button(session.t(.refresh)) { session.boardIssue = nil; session.refresh() }.buttonStyle(.plain)
                }
            } else if let page = session.currentBoard {
                if session.preferences.compactHeader {
                    Text(session.boardTitle(page.id)).fontWeight(.semibold).foregroundStyle(Theme.text)
                        .lineLimit(1).frame(maxWidth: 154, alignment: .leading)
                }
                if let id = session.boardCursor, let item = page.shortcuts.first(where: { $0.id == id }) {
                    switch item.target {
                    case .site(let site):
                        Image(systemName: "arrow.up.right")
                        Text(site.address).lineLimit(1).truncationMode(.middle)
                    case .app(let bookmark):
                        Image(systemName: "return")
                        Text(bookmark.resolve(in: session.apps)?.name ?? session.t(.boardMissingApp)).lineLimit(1)
                    }
                } else {
                    Image(systemName: session.readOnly ? "lock" : "hand.draw")
                    Text(session.t(session.readOnly ? .lockedHint : .boardDragHint))
                        .lineLimit(1).minimumScaleFactor(0.82)
                }
            }
            Spacer(minLength: 4)
            if let pages = session.boardState?.book.pages, pages.count > 1 {
                turn(-1)
                let start = max(0, min(session.boardNumber - 3, pages.count - 7))
                ForEach(pages.dropFirst(start).prefix(7)) { page in
                    let selected = session.currentBoard?.id == page.id
                    Button { session.selectBoard(page.id) } label: {
                        Capsule().fill(selected ? session.tint : Theme.muted.opacity(0.42))
                            .frame(width: selected ? 20 : 6, height: 6).padding(.horizontal, 3).frame(height: 27)
                    }
                    .buttonStyle(Press())
                    .help(session.boardTitle(page.id))
                    .accessibilityLabel(session.boardTitle(page.id))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                turn(1)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Theme.muted)
        .padding(.horizontal, 6)
    }

    private func turn(_ step: Int) -> some View {
        let target = session.boardNumber + step
        return Button { session.showBoard(target) } label: {
            Image(systemName: step > 0 ? "chevron.right" : "chevron.left")
                .font(.system(size: 12, weight: .semibold)).frame(width: 29, height: 29)
        }
        .buttonStyle(Press(fill: Theme.surface.opacity(0.06)))
        .disabled(!(0..<session.boardCount).contains(target))
        .accessibilityLabel(session.t(step > 0 ? .nextPage : .previousPage))
    }
}

import SwiftUI

struct LauncherView: View {
    @ObservedObject var session: Session
    let sessionPointer: GridPointer
    @FocusState private var searching: Bool

    var body: some View {
        ZStack {
            NightSky().opacity(session.preferences.desktop.opacity)
            VStack(spacing: 0) {
                toolbar.frame(height: 71)
                navigation.frame(height: 51)
                if !session.favoriteIDs.isEmpty && !session.searching {
                    FavoriteStrip(session: session).frame(height: 46)
                }
                Color.clear.frame(height: 9)
                ApplicationGrid(session: session)
                footer.frame(height: 55)
            }
            .padding(.horizontal, 32)
            .disabled(session.modal)
            .accessibilityHidden(session.modal)
            DragPreview(pointer: sessionPointer, session: session)
            if session.showingSettings {
                Color.black.opacity(0.35).onTapGesture { session.toggleSettings() }
                SettingsView(session: session)
            } else if let action = session.editing {
                Color.black.opacity(0.52).onTapGesture { session.cancel() }
                FolderEditor(session: session, action: action)
            }
        }
        .frame(minWidth: Theme.width, maxWidth: .infinity, minHeight: Theme.height, maxHeight: .infinity)
        .foregroundStyle(Theme.text)
        .tint(session.tint)
        .gridSurface(sessionPointer)
        .environment(\.locale, Locale(identifier: session.strings.language.rawValue))
        .ignoresSafeArea()
        .onChange(of: session.focusRequest) { _, _ in searching = true }
        .onChange(of: session.group) { _, _ in searching = false }
        .onChange(of: session.modal) { _, presented in if presented { searching = false } }
    }

    private var toolbar: some View {
        ZStack {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkle").font(.system(size: 16)).foregroundStyle(session.tint)
                    Text("Apsio").font(.system(size: 22, weight: .semibold, design: .serif))
                }
                .padding(.leading, 60)
                Spacer()
                Button(action: session.createFolder) {
                    HStack(spacing: 7) {
                        Image(systemName: "folder.badge.plus").font(.system(size: 15))
                        Text(session.t(.newFolder)).font(.system(size: 13, weight: .medium))
                    }.padding(.horizontal, 12).frame(height: 34)
                }
                .buttonStyle(Press(fill: Theme.surface.opacity(0.065), radius: 11, border: Theme.line))
                .disabled(session.readOnly)
                .help(session.t(.createFolder) + "  ⌘N")
                Button(action: session.toggleSettings) {
                    Image(systemName: "gearshape").font(.system(size: 16, weight: .medium))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(Press(fill: Theme.surface.opacity(0.065), radius: 11, border: Theme.line))
                .help(session.t(.settings) + "  ⌘,")
                .accessibilityLabel(session.t(.settings))
                Menu {
                    Button(session.t(.rescan)) { Icons.clear(); session.refresh() }
                    Button(session.t(.undoLayout)) { session.history(redo: false) }.disabled(!session.canUndo)
                    Button(session.t(.redoLayout)) { session.history(redo: true) }.disabled(!session.canRedo)
                    Toggle(session.t(.lockLayout), isOn: $session.preferences.desktop.locked)
                    if session.canArrange && session.items.contains(where: Layout.isGap) {
                        Button(session.t(.compact)) { session.pack() }
                    }
                    Divider()
                    Button(session.t(.exportLayout)) { session.backupAction(false) }.disabled(session.locked)
                    Button(session.t(.importLayout)) { session.backupAction(true) }.disabled(session.readOnly)
                    if session.layout.titles[session.group] != nil && !session.readOnly {
                        Button(session.t(.renameFolderMenu)) { session.begin(.rename(session.group)) }
                        Button(session.t(.dissolveFolderMenu)) { session.begin(.dissolve(session.group)) }
                    }
                    Divider()
                    Button(session.t(.hide)) { session.hide() }
                    Button(session.t(.quit)) { NSApp.terminate(nil) }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).frame(width: 30, height: 32)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(session.t(.actions))
            }
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                TextField(session.t(.search), text: $session.query).textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($searching)
                    .accessibilityLabel(session.t(.search))
                if session.query.isEmpty {
                    Text("⌘F").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.muted)
                } else {
                    Button { session.query = ""; searching = false } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted)
                    }.buttonStyle(.plain).accessibilityLabel(session.t(.clearSearch))
                }
            }
            .padding(.horizontal, 13)
            .frame(width: 320, height: 36)
            .background(Theme.input, in: Capsule())
            .overlay(Capsule().strokeBorder(searching ? session.tint.opacity(0.55) : Theme.line).allowsHitTesting(false))
        }
        .padding(.top, 5)
    }

    private var navigation: some View {
        HStack(spacing: 7) {
            if session.searching {
                Button { session.query = ""; searching = false } label: {
                    Label(session.t(.closeSearch), systemImage: "chevron.left").padding(.horizontal, 11).frame(height: 32)
                }
                .buttonStyle(Press(fill: Theme.surface.opacity(0.08)))
            } else if let parent = session.layout.parent(of: session.group) {
                Button { session.back() } label: {
                    Image(systemName: "chevron.left").frame(width: 31, height: 31)
                }
                .buttonStyle(Press(fill: Theme.surface.opacity(0.07)))
                .help(session.t(.back) + "  Esc")
                breadcrumb(Layout.home, text: session.t(.home))
                if parent != Layout.home {
                    Image(systemName: "chevron.right").foregroundStyle(Theme.muted).font(.caption)
                    breadcrumb(parent, text: session.label(parent))
                }
                Image(systemName: "chevron.right").foregroundStyle(Theme.muted).font(.caption)
                Text(session.label(session.group)).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    .help(session.pathTitle(session.group))
            } else {
                section(Layout.home, session.t(.home), "square.grid.2x2.fill")
                section(Session.all, session.t(.all), "square.grid.3x3")
                section(Layout.rare, session.t(.rare), "archivebox")
                section(Session.recent, session.t(.recent), "sparkles")
            }
            Spacer(minLength: 8)
            if session.searching, let id = session.selection {
                Button { searching = false; session.locate(id) } label: {
                    Label(session.t(.locate), systemImage: "scope").padding(.horizontal, 10).frame(height: 30)
                }
                .buttonStyle(Press(fill: session.tint.opacity(0.1))).help(session.t(.locate) + "  ⌘↩")
            }
            if session.atHome { PageMenu(session: session) }
            Text(count).foregroundStyle(Theme.muted).font(.system(size: 12, weight: .medium)).monospacedDigit()
                .padding(.trailing, 6)
        }
    }

    private var count: String {
        let n = session.items.count
        if session.searching { return session.t(.results) + "  \(n)" }
        if n == 0 || session.grid.isEmpty { return "" }
        if session.items.contains(where: Layout.isGap) {
            return session.t(.total) + "  " + String(session.items.filter { !Layout.isGap($0) }.count)
        }
        if n <= session.pageSize { return session.t(.total) + "  \(n)" }
        let start = session.page * session.pageSize
        return "\(start + 1)–\(start + session.grid.count) \(session.t(.ofTotal)) \(n)"
    }

    private func breadcrumb(_ id: String, text: String) -> some View {
        Button { session.go(id) } label: {
            Text(text).font(.system(size: 13)).lineLimit(1).foregroundStyle(Theme.muted)
                .padding(.horizontal, 6).frame(height: 31)
        }.buttonStyle(Press(fill: session.hovering == .group(id) ? session.tint.opacity(0.25) : .clear))
            .gridTarget(.group(id))
    }

    private func section(_ id: String, _ title: String, _ icon: String) -> some View {
        let selected = session.section == id
        let hit = session.hovering == .group(id)
        let button = Button { searching = false; session.go(id) } label: {
            HStack(spacing: 7) {
                Image(systemName: icon)
                Text(title)
                if id == Layout.rare {
                    Text("\(session.children(id).filter { !Layout.isGap($0) }.count)").font(.system(size: 11, weight: .medium))
                        .monospacedDigit().frame(minWidth: 18, minHeight: 18)
                        .background(Theme.surface.opacity(0.09), in: Capsule())
                }
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(selected || hit ? session.tint : Theme.muted)
            .padding(.horizontal, 12)
            .frame(height: 33)
        }
        .buttonStyle(Press(fill: session.tint.opacity(hit ? 0.26 : (selected ? 0.105 : 0)),
                           radius: 11, border: session.tint.opacity(hit ? 0.8 : (selected ? 0.18 : 0))))
        .accessibilityAddTraits(selected ? .isSelected : [])
        return Group {
            if id == Session.all || id == Session.recent { button }
            else { button.gridTarget(.group(id)) }
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            if !session.marked.isEmpty, let first = session.orderedSelection.first {
                Text(session.t(.selectedCount, String(session.marked.count))).foregroundStyle(session.tint)
                Menu(session.t(.moveTo)) {
                    ForEach([Layout.home, Layout.rare] + session.folders, id: \.self) { place in
                        if session.orderedSelection.allSatisfy({ session.layout.canMove($0, to: place) }) {
                            Button(session.pathTitle(place)) { session.move(first, into: place) }
                        }
                    }
                    Divider()
                    Button(session.t(.toNew), action: session.createFolder)
                }.fixedSize()
                Button(session.t(.clearMarks)) { session.clearSelection() }.buttonStyle(.plain)
            } else if let notice = session.notice, session.editing == nil {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(session.tint)
                Text(session.t(notice.key, notice.context)).foregroundStyle(session.tint).lineLimit(2)
                if notice.key.isShortcutIssue {
                    Button(session.t(.settings)) { session.pane = .general; session.toggleSettings() }
                        .buttonStyle(.plain).fontWeight(.semibold)
                } else {
                    Button(session.t(.refresh)) { session.refresh() }.buttonStyle(.plain).fontWeight(.semibold)
                }
            } else {
                Image(systemName: session.hovering == nil ? "cursorarrow" : "hand.draw")
                Text(hint).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer()
            if session.pageCount > 1 {
                pageButton(-1)
                let lower = max(0, min(session.page - 3, session.pageCount - 7))
                ForEach(lower..<min(lower + 7, session.pageCount), id: \.self) { i in
                    Button { session.showPage(i) } label: {
                        Capsule().fill(session.page == i ? session.tint : Theme.muted.opacity(0.45))
                            .frame(width: session.page == i ? 20 : 6, height: 6)
                            .padding(.horizontal, 3).frame(height: 25)
                    }
                    .buttonStyle(Press(fill: session.hovering == .page(i) ? session.tint.opacity(0.25) : .clear))
                    .accessibilityLabel(session.pageTitle(i))
                    .help(session.pageTitle(i))
                    .gridTarget(.page(i))
                }
                pageButton(1)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Theme.muted)
        .padding(.horizontal, 6)
    }

    private func pageButton(_ by: Int) -> some View {
        let page = session.page + by
        return Button { session.showPage(page) } label: {
            Image(systemName: by > 0 ? "chevron.right" : "chevron.left")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 29, height: 29)
        }
        .buttonStyle(Press(fill: session.hovering == .page(page) ? session.tint.opacity(0.25) : Theme.surface.opacity(0.05)))
        .disabled(!(0..<session.pageCount).contains(page))
        .gridTarget(.pageArrow(page))
        .accessibilityLabel(by > 0 ? session.t(.nextPage) : session.t(.previousPage))
    }

    private var hint: String {
        switch session.hovering {
        case .slot: return session.t(.moveSlot)
        case .center(let id): return session.layout.titles[id] == nil ? session.t(.createFolder) : session.t(.moveToFolder, session.label(id))
        case .before, .after: return session.t(.moveHere)
        case .page(let index), .pageArrow(let index): return session.t(.moveToPage, String(index + 1))
        case .group(let id): return session.t(.moveToFolder, session.label(id))
        case nil:
            if session.preferences.desktop.locked { return session.t(.lockedHint) }
            if session.group == Session.recent && !session.searching { return session.t(.recentHint) }
            if let id = session.selection, session.searching || session.catalogView {
                return session.pathTitle(id)
            }
            if session.group == Layout.rare { return session.t(.rareHint) }
            if session.canArrange { return session.t(.dragHint) + "    ·    " + session.t(.quickHint) }
            return session.t(.menuHint)
        }
    }
}


private struct PageMenu: View {
    @ObservedObject var session: Session

    var body: some View {
        Menu {
            ForEach(0..<session.pageCount, id: \.self) { number in
                Button { session.showPage(number) } label: {
                    if session.page == number { Label(session.pageTitle(number), systemImage: "checkmark") }
                    else { Text(session.pageTitle(number)) }
                }
            }
            if !session.readOnly {
                Divider()
                Button(session.t(.renamePage)) { session.begin(.namePage(session.page)) }
                Button(session.t(.addPage)) { session.begin(.namePage(session.pageCount)) }
                if session.layout.pages?[session.page] != nil {
                    Button(session.t(.clearName)) { session.removePageTitle() }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "rectangle.stack")
                Text(session.pageTitle(session.page)).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2)
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .frame(width: 149).help(session.t(.movePages))
        .accessibilityLabel(session.pageTitle(session.page))
    }
}

private struct FavoriteStrip: View {
    @ObservedObject var session: Session

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "star.fill").foregroundStyle(session.tint)
                .accessibilityLabel(session.t(.favorites))
            ForEach(session.favoriteIDs.prefix(14), id: \.self) { id in
                if let app = session.apps[id] {
                    Button { session.activate(id) } label: {
                        Image(nsImage: Icons.image(app)).resizable().frame(width: 37, height: 37)
                    }
                    .buttonStyle(Press()).help(session.label(id)).accessibilityLabel(session.label(id))
                    .contextMenu {
                        Button(session.t(.locate)) { session.locate(id) }
                        if !session.readOnly { Button(session.t(.unfavorite)) { session.pin(id) } }
                    }
                    .dropDestination(for: URL.self) { urls, _ in session.documents(urls, to: id) }
                }
            }
            if session.favoriteIDs.count > 14 {
                Menu("+\(session.favoriteIDs.count - 14)") {
                    ForEach(session.favoriteIDs.dropFirst(14), id: \.self) { id in
                        Button(session.label(id)) { session.activate(id) }
                    }
                }.fixedSize()
            }
            Spacer()
        }
        .padding(.horizontal, 13).frame(height: 46)
        .background(session.tint.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))
    }
}

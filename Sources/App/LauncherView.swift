import SwiftUI
import Combine

struct LauncherView: View {
    @ObservedObject var session: Session
    let sessionPointer: GridPointer
    @ObservedObject var updates: UpdateChecker
    @FocusState private var searching: Bool
    @ViewState private var dragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var compact: Bool { session.preferences.compactHeader }
    private var simplified: Bool { session.preferences.windowMode.simplified }
    private var appsOnly: Bool { session.preferences.windowMode == .appsOnly }
    private var centeredPages: Bool {
        guard !session.preferences.elements.hints, session.marked.isEmpty, session.notice == nil else { return false }
        if session.atHome && !session.preferences.hideHomeExtras && session.homeState == nil { return false }
        return !(session.atHome || session.onBoard) || session.boardIssue == nil
    }

    private var gridSurface: some View {
        VStack(spacing: 0) {
            toolbar.frame(height: appsOnly ? 40 : (compact ? 54 : 71))
            if !compact { navigation.frame(height: 51) }
            if !session.searching && (session.rareSection || session.group == Session.recent) {
                SmartBar(session: session).frame(height: 40)
            }
            if session.showsQuickStrip {
                QuickStrip(session: session).frame(height: compact ? 42 : 46)
            }
            Color.clear.frame(height: compact ? 5 : 9)
            if session.onBoard {
                BoardView(session: session)
            } else {
                ApplicationGrid(session: session, pointer: sessionPointer)
            }
            if centeredPages {
                pageIndicator.frame(height: 30)
            } else if session.onBoard && session.notice == nil {
                BoardFooter(session: session).frame(height: compact ? 42 : 55)
            } else {
                footer.frame(height: compact ? 42 : 55)
            }
        }
        .padding(.horizontal, 32)
    }

    var body: some View {
        ZStack {
            LauncherBackdrop(session: session)
            Group {
                if session.folderPanel {
                    FolderPanel(session: session, pointer: sessionPointer) { actionsMenu }.transition(panelTransition)
                } else {
                    gridSurface
                }
            }
            .animation(session.preferences.motion.animation(.folders, reduceMotion: reduceMotion),
                       value: session.folderPanel)
            .disabled(session.modal)
            .accessibilityHidden(session.modal)
            DragPreview(pointer: sessionPointer, session: session)
            ZStack {
                if session.showingSettings {
                    Color.black.opacity(0.35).onTapGesture { session.toggleSettings() }
                        .transition(.opacity)
                    SettingsView(session: session, updates: updates).transition(panelTransition)
                } else if let draft = session.boardDraft {
                    Color.black.opacity(0.52).onTapGesture {
                        if draft.action != .note && draft.action != .website { session.cancelBoardEditor() }
                    }.transition(.opacity)
                    BoardEditor(session: session, draft: draft).id(draft.id).transition(panelTransition)
                } else if let action = session.editing {
                    Color.black.opacity(0.52).onTapGesture { session.cancel() }
                        .transition(.opacity)
                    FolderEditor(session: session, action: action).transition(panelTransition)
                }
            }
            .animation(session.preferences.motion.animation(.panels, reduceMotion: reduceMotion), value: session.modal)
        }
        .frame(minWidth: Theme.width, maxWidth: .infinity, minHeight: Theme.height, maxHeight: .infinity)
        .foregroundStyle(Theme.text)
        .tint(session.tint)
        .gridSurface(sessionPointer)
        .environment(\.locale, Locale(identifier: session.strings.language.rawValue))
        .ignoresSafeArea()
        .onReceive(sessionPointer.$preview.map { $0 != nil }.removeDuplicates()) { dragging = $0 }
        .onChange(of: session.focusRequest) { _, _ in searching = true }
        .onChange(of: searching) { _, focused in
            if !focused { sessionPointer.editingSearch = false }
        }
        .onChange(of: session.group) { _, _ in searching = false }
        .onChange(of: session.modal) { _, presented in
            if presented && searching { searching = false }
            if !presented { session.applyDeferredProfile() }
        }
        .onChange(of: session.hovering) { _, target in if target == nil { session.applyDeferredProfile() } }
    }

    private var panelTransition: AnyTransition {
        .opacity.combined(with: .scale(scale: 0.96))
    }

    private var toolbar: some View {
        ZStack {
            HStack(spacing: 8) {
                if compact {
                    compactNavigation
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkle").font(.system(size: 16)).foregroundStyle(session.tint)
                        Text("Apsio").font(.system(size: 22, weight: .semibold, design: .serif))
                    }
                    .padding(.leading, 60)
                }
                Spacer()
                if compact && (!simplified || session.searching) { compactContext }
                if !appsOnly && !session.editingLayout && (!simplified || !session.searching) { addControl }
                if !simplified { settingsButton }
                actionsMenu
            }
            searchField.opacity(session.editingLayout ? 0 : 1)
                .allowsHitTesting(!session.editingLayout)
                .accessibilityHidden(session.editingLayout)
            if session.editingLayout {
                LayoutTools(session: session, cursor: session.cursor)
            }
        }
        .padding(.top, compact ? 1 : 5)
    }

    private var searchField: some View {
        let visible = !appsOnly || searching || !session.query.isEmpty
        return Group {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                TextField(session.t(session.searchPrompt), text: $session.query).textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($searching)
                    .accessibilityLabel(session.t(session.searchPrompt))
                if session.query.isEmpty {
                    if !compact { Text("⌘F").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.muted) }
                } else {
                    Button { session.query = ""; searching = false } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted)
                    }.buttonStyle(.plain).accessibilityLabel(session.t(.clearSearch))
                }
            }
            .padding(.horizontal, 13)
            .frame(width: compact ? 286 : 320, height: compact ? 32 : 36)
            .background {
                Group {
                    if session.preferences.liquidGlass {
                        GlassSurface(tint: session.tint, radius: compact ? 16 : 18)
                    } else { Capsule().fill(Theme.input) }
                }.contentShape(Capsule()).onTapGesture { searching = true }
            }
            .overlay(Capsule().strokeBorder(searching ? session.tint.opacity(0.55) : Theme.line).allowsHitTesting(false))
            .opacity(visible ? 1 : 0)
            .accessibilityHidden(!visible)
            .allowsHitTesting(visible)
            .background {
                if visible {
                    Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .named("ApsioGrid")) } action: {
                        sessionPointer.searchFrame = $0
                    }
                    .onDisappear {
                        sessionPointer.searchFrame = .null
                        sessionPointer.editingSearch = false
                    }
                }
            }
            .overlay {
                // Keep the drop area measurable even for a fast drag. Covering the
                // search field temporarily leaves the grid and search focus intact.
                if session.preferences.elements.favorites && !session.showsFavoriteStrip && !session.onBoard {
                    Color.clear
                        .overlay {
                            if session.offeringFavorites {
                                Label(session.t(.favorite), systemImage: "star.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(session.tint)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(Theme.input, in: Capsule())
                            }
                        }
                        .modifier(FavoriteDropZone(session: session, compact: true))
                        .allowsHitTesting(false)
                }
            }
        }
    }

    @ViewBuilder private var addControl: some View {
        if session.onBoard || session.atHome {
            BoardAddMenu(session: session)
        } else {
            let site = session.inBoards
            let label = session.t(site ? .boardAddSite : .newFolder)
            Button(action: site ? session.startWebsite : session.createFolder) {
                HStack(spacing: 7) {
                    Image(systemName: site ? "globe" : "folder.badge.plus").font(.system(size: 15))
                    if !compact { Text(label).font(.system(size: 13, weight: .medium)) }
                }
                .padding(.horizontal, compact ? 0 : 12).frame(minWidth: 34, minHeight: 34)
            }
            .buttonStyle(toolbarStyle)
            .foregroundStyle(compact ? Theme.muted : Theme.text)
            .accessibilityLabel(label)
            .disabled(session.readOnly || (site && !session.canEditBoards))
            .help(session.t(site ? .boardAddSite : .createFolder) + "  ⌘N")
        }
    }

    private var settingsButton: some View {
        Button {
            if unreadRelease != nil { session.pane = .updates }
            session.toggleSettings()
        } label: {
            Image(systemName: "gearshape").font(.system(size: 16, weight: .medium))
                .frame(width: 34, height: 34)
        }
        .buttonStyle(toolbarStyle)
        .foregroundStyle(compact ? Theme.muted : Theme.text)
        .overlay(alignment: .topTrailing) {
            if unreadRelease != nil {
                UpdateDot(tint: session.tint).padding(2)
            }
        }
        .help(settingsHelp)
        .accessibilityLabel(settingsTitle)
    }

    private var actionsMenu: some View {
        Menu {
            if simplified { simpleCommands }
            ProfileMenu(session: session)
            if session.atHome {
                Menu {
                    PopularityMenu(session: session).pickerStyle(.inline)
                } label: { Label(session.t(.popularity), systemImage: "arrow.up.arrow.down") }
                Divider()
            }
            Button(session.t(.rescan)) { Icons.clear(); session.refresh() }
            Button(session.t(.undoLayout)) { session.history(redo: false) }.disabled(!session.canUndo)
            Button(session.t(.redoLayout)) { session.history(redo: true) }.disabled(!session.canRedo)
            Toggle(session.t(.lockLayout), isOn: $session.preferences.desktop.locked)
            if !session.onBoard {
                if !session.atHome { DividerCommand(session: session) }
                if session.canArrange && session.children(session.group).contains(where: Layout.isGap) {
                    Button(session.t(.compact)) { session.pack() }
                }
                Divider()
                Button(session.t(.exportLayout)) { session.backupAction(false) }.disabled(session.locked)
                Button(session.t(.importLayout)) { session.backupAction(true) }.disabled(session.readOnly)
                if session.layout.titles[session.group] != nil && !session.readOnly {
                    Button(session.t(.renameFolderMenu)) { session.begin(.rename(session.group)) }
                    Button(session.t(.dissolveFolderMenu)) { session.begin(.dissolve(session.group)) }
                }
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
        .help(simplified && unreadRelease != nil ? settingsHelp : session.t(.actions))
        .overlay(alignment: .topTrailing) {
            if simplified && unreadRelease != nil { UpdateDot(tint: session.tint).allowsHitTesting(false) }
        }
        #if WINDOW_TESTS
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.moreFrame = $0 }
        #endif
    }

    @ViewBuilder private var simpleCommands: some View {
        Button { session.toggleSettings() } label: {
            Label(session.t(.settingsMenu), systemImage: "gearshape")
        }
        if let release = unreadRelease {
            Button(session.t(.updateAvailable, release.version)) {
                session.pane = .updates
                session.toggleSettings()
            }
        }
        if appsOnly {
            Button(session.t(.find)) { session.focusRequest += 1 }
            Menu(session.t(.viewSections)) { sectionCommands }
            if session.atHome || session.onBoard {
                Menu(session.t(.boardAdd)) { BoardAddMenu(session: session).commands }
                    .disabled(session.atHome ? session.readOnly : !session.canEditBoards)
            } else {
                Button(session.t(session.inBoards ? .boardAddSite : .newFolder),
                       action: session.inBoards ? session.startWebsite : session.createFolder)
                    .disabled(session.readOnly || (session.inBoards && !session.canEditBoards))
            }
        }
        if session.atHome { Menu(session.t(.movePages)) { PageMenu(session: session).commands } }
        if session.onBoard { Menu(session.t(.movePages)) { BoardPageMenu(session: session).commands } }
        Divider()
    }

    private var sectionName: Phrase {
        switch session.section {
        case Session.all: return .all
        case Session.recent: return .recent
        case Layout.rare: return .rare
        case Session.boards: return .boards
        default: return .home
        }
    }

    @ViewBuilder private var sectionCommands: some View {
        sectionItem(Layout.home, .home, "square.grid.2x2")
        sectionItem(Session.all, .all, "square.grid.3x3")
        sectionItem(Layout.rare, .rare, "archivebox")
        sectionItem(Session.recent, .recent, "sparkles")
        if session.preferences.showBoards { sectionItem(Session.boards, .boards, "rectangle.3.group") }
    }

    private func sectionItem(_ id: String, _ key: Phrase, _ icon: String) -> some View {
        Button { searching = false; session.openSection(id) } label: {
            Label(session.t(key), systemImage: session.section == id ? "checkmark" : icon)
        }
    }

    private var sectionMenu: some View {
        Menu { sectionCommands } label: {
            HStack(spacing: 7) {
                Text(session.t(sectionName)).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    .foregroundStyle(Theme.text)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(session.tint)
            }
            .padding(.horizontal, 6).frame(height: 34)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(session.t(.viewSections) + " · " + session.t(sectionName))
        .help(session.t(.viewSections))
        #if WINDOW_TESTS
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.sectionsFrame = $0 }
        #endif
    }

    private var unreadRelease: Release? {
        session.preferences.automaticUpdateChecks && updates.unread ? updates.available : nil
    }

    private var settingsHelp: String {
        let label = settingsTitle + "  ⌘,"
        guard unreadRelease != nil else { return label }
        let lines = updates.highlights(in: session.strings.language.rawValue)
        return lines.isEmpty ? label : label + "\n\n" + lines.map { "• " + $0 }.joined(separator: "\n")
    }

    private var settingsTitle: String {
        if let release = unreadRelease {
            return session.t(.settings) + " · " + session.t(.updateAvailable, release.version)
        }
        return session.t(.settings)
    }

    private var toolbarStyle: Press {
        compact ? Press() : Press(fill: Theme.surface.opacity(0.065), radius: 11, border: Theme.line)
    }

    @ViewBuilder
    private var sections: some View {
        section(Layout.home, session.t(.home), "square.grid.2x2.fill")
        section(Session.all, session.t(.all), "square.grid.3x3")
        section(Layout.rare, session.t(.rare), "archivebox")
        section(Session.recent, session.t(.recent), "sparkles")
        if session.preferences.showBoards { section(Session.boards, session.t(.boards), "rectangle.3.group") }
    }

    private var compactNavigation: some View {
        HStack(spacing: 5) {
            if session.searching {
                Button { session.query = ""; searching = false } label: {
                    Image(systemName: "chevron.left").frame(width: 34, height: 34)
                }
                .buttonStyle(Press())
                .accessibilityLabel(session.t(.closeSearch))
                .help(session.t(.closeSearch) + "  Esc")
                Text(count).font(.system(size: 12, weight: .medium)).monospacedDigit()
            } else if let parent = session.parent(of: session.group) {
                folderBack(parent)
            } else if simplified {
                if dragging {
                    section(Layout.home, session.t(.home), "square.grid.2x2.fill")
                    section(Layout.rare, session.t(.rare), "archivebox")
                } else if !appsOnly || !session.atHome {
                    sectionMenu
                }
            } else {
                sections
            }
        }
        .foregroundStyle(Theme.muted)
        .frame(maxWidth: 210, alignment: .leading)
        .padding(.leading, 50)
    }

    @ViewBuilder
    private var compactContext: some View {
        if session.atHome {
            PageMenu(session: session)
        } else if session.onBoard {
            BoardPageMenu(session: session)
        } else if session.searching {
            locateButton
        }
    }

    private var locateButton: some View {
        CursorContent(cursor: session.cursor) { id in
            if let id {
                let title = session.t(session.locateTitle(id))
                Button { searching = false; session.locate(id) } label: {
                    if compact {
                        Image(systemName: "scope").font(.system(size: 16)).frame(width: 34, height: 34)
                            .foregroundStyle(session.tint)
                    } else {
                        Label(title, systemImage: "scope").padding(.horizontal, 10).frame(height: 30)
                    }
                }
                .buttonStyle(Press(fill: compact ? .clear : session.tint.opacity(0.1)))
                .accessibilityLabel(title)
                .help(title + "  ⌘↩")
            }
        }
    }

    private var navigation: some View {
        HStack(spacing: 7) {
            if session.searching {
                Button { session.query = ""; searching = false } label: {
                    Label(session.t(.closeSearch), systemImage: "chevron.left").padding(.horizontal, 11).frame(height: 32)
                }
                .buttonStyle(Press(fill: Theme.surface.opacity(0.08)))
            } else if let parent = session.parent(of: session.group) {
                folderBack(parent)
            } else {
                sections
            }
            Spacer(minLength: 8)
            if session.searching {
                keyboardHint
                Spacer(minLength: 4)
                locateButton
            }
            if session.atHome { PageMenu(session: session) }
            if session.onBoard {
                BoardPageMenu(session: session)
            } else {
                Text(count).foregroundStyle(Theme.muted).font(.system(size: 12, weight: .medium)).monospacedDigit()
                    .padding(.trailing, 6)
            }
        }
    }

    private var keyboardHint: some View {
        CursorContent(cursor: session.cursor) { id in
            if let match = session.keyboardMatch(for: id) {
                HStack(spacing: 7) {
                    Image(systemName: "keyboard")
                    Text(match.direction).foregroundStyle(Theme.muted)
                    Text(verbatim: match.text).lineLimit(1).truncationMode(.middle)
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(session.tint)
                .padding(.horizontal, 10).frame(height: 27)
                .background(session.tint.opacity(0.08), in: Capsule())
                .frame(maxWidth: 240, alignment: .leading)
                .accessibilityElement(children: .combine)
                .help(match.direction + "  ·  " + match.text)
            }
        }
    }

    private var count: String {
        let n = session.items.count
        if session.searching { return session.t(.results) + "  \(n)" }
        if n == 0 || session.grid.isEmpty { return "" }
        if n != session.itemCount { return session.t(.total) + "  " + String(session.itemCount) }
        if n <= session.pageSize { return session.t(.total) + "  \(n)" }
        let start = session.page * session.pageSize
        return "\(start + 1)–\(start + session.grid.count) \(session.t(.ofTotal)) \(n)"
    }

    // Keep the gap and padding inside the button so back works across the entire title.
    // The shortcut to Home remains a separate target in a nested folder.
    private func folderBack(_ parent: String) -> some View {
        let nested = parent != Layout.home
        let title = session.label(session.group)
        let back = session.t(.back) + " · " + session.label(parent)
        let dragging = session.hovering == .group(parent)
        return HStack(spacing: 0) {
            if nested && !compact {
                Button(action: session.back) { backArrow.frame(width: 38, height: 38) }
                    .buttonStyle(Press())
                    .accessibilityLabel(back)
                    .help(back + "  Esc")
                Button { session.go(Layout.home) } label: {
                    Text(session.t(.home)).font(.system(size: 13)).lineLimit(1)
                        .padding(.horizontal, 10).frame(height: 38)
                }
                .foregroundStyle(Theme.muted)
                .buttonStyle(Press(fill: session.hovering == .group(Layout.home) ? session.tint.opacity(0.25) : .clear))
                .gridTarget(.group(Layout.home))
            }
            Button(action: session.back) {
                HStack(spacing: compact ? 5 : 10) {
                    if compact || !nested { backArrow }
                    if !compact {
                        if nested { separator }
                        Text(session.label(parent)).font(.system(size: 13)).foregroundStyle(Theme.muted)
                        separator
                    }
                    Text(title).font(.system(size: compact ? 14 : 16, weight: .semibold))
                        .foregroundStyle(Theme.text).layoutPriority(1)
                }
                .lineLimit(1).truncationMode(.middle)
                .padding(.trailing, 12).padding(.leading, !compact && nested ? 3 : 0)
                .frame(minHeight: 38)
                .contentShape(Rectangle())
            }
            .buttonStyle(Press(fill: dragging ? session.tint.opacity(0.25) : .clear))
            .accessibilityLabel(title + " · " + back)
            .help(session.pathTitle(session.group) + "  ·  " + back + "  Esc")
            .gridTarget(.group(parent))
            if nested && compact {
                section(Layout.home, session.t(.home), "square.grid.2x2.fill")
                    .fixedSize()
            }
        }
    }

    private var backArrow: some View {
        Image(systemName: "chevron.left")
            .frame(width: compact ? 34 : 31, height: compact ? 34 : 31)
            .background(compact ? .clear : Theme.surface.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }

    private var separator: some View {
        Image(systemName: "chevron.right").foregroundStyle(Theme.muted).font(.caption)
    }

    private func section(_ id: String, _ title: String, _ icon: String) -> some View {
        let selected = session.section == id
        let hit = session.hovering == .group(id)
        let button = Button { searching = false; session.openSection(id) } label: {
            HStack(spacing: 7) {
                Image(systemName: icon)
                if !compact { Text(title).lineLimit(1).minimumScaleFactor(0.82) }
                if !compact && id == Layout.rare && session.manualCount > 0 {
                    Text("\(session.manualCount)").font(.system(size: 11, weight: .medium))
                        .monospacedDigit().frame(minWidth: 18, minHeight: 18)
                        .background(Theme.surface.opacity(0.09), in: Capsule())
                }
            }
            .font(.system(size: compact ? 15 : 13, weight: .medium))
            .foregroundStyle(selected || hit ? session.tint : Theme.muted)
            .padding(.horizontal, compact ? 0 : (session.preferences.showBoards ? 9 : 12))
            .frame(minWidth: 36, minHeight: 33)
        }
        .buttonStyle(Press(fill: session.tint.opacity(hit ? 0.26 : (selected ? 0.105 : 0)),
                           radius: 11, border: session.tint.opacity(hit ? 0.8 : (selected ? 0.18 : 0))))
        .accessibilityLabel(title)
        .help(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        return Group {
            if id == Session.all || id == Session.recent || id == Session.boards { button }
            else { button.gridTarget(.group(id)) }
        }
    }

    // Keep the drop targets still while contextual feedback is visible.
    // Marked selections and failures always use the full, actionable footer.
    private var pageIndicator: some View {
        let board = session.onBoard
        let boardPages = board ? session.boardState?.book.pages ?? [] : []
        let count = board ? boardPages.count : session.pageCount
        let current = board ? session.boardNumber : session.page
        let lower = max(0, min(current - 3, count - 7))
        return ZStack {
            if count > 1 {
                HStack(spacing: 0) {
                    ForEach(lower..<min(lower + 7, count), id: \.self) { number in
                        let title = board ? boardPages[number].name ?? session.t(.boardToday) : session.pageTitle(number)
                        Button { session.showPage(number) } label: {
                            Capsule().fill(current == number ? session.tint : Theme.muted.opacity(0.44))
                                .frame(width: current == number ? 16 : 5, height: 5)
                                .frame(width: 24, height: 26).contentShape(Rectangle())
                        }
                        .buttonStyle(Press(fill: session.hovering == .page(number) ? session.tint.opacity(0.2) : .clear))
                        .accessibilityLabel(title).help(title)
                        .accessibilityAddTraits(current == number ? .isSelected : [])
                        .gridTarget(.page(number))
                    }
                }
            }
            HStack(spacing: 6) {
                if session.searching { keyboardHint }
                if session.hovering != nil {
                    Image(systemName: "hand.draw")
                    Text(hint(for: session.selection)).lineLimit(1).truncationMode(.middle)
                }
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted)
            .frame(maxWidth: 300, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .allowsHitTesting(false)
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            if !session.marked.isEmpty, let first = session.orderedSelection.first {
                Text(session.t(.selectedCount, String(session.marked.count))).foregroundStyle(session.tint)
                Menu(session.t(.moveTo)) {
                    ForEach([Layout.home, Layout.rare] + session.folders, id: \.self) { place in
                        if session.orderedSelection.allSatisfy({ session.canMove($0, to: place) }) {
                            Button(session.pathTitle(place)) { session.move(first, into: place) }
                        }
                    }
                    Divider()
                    Button(session.t(.toNew), action: session.createFolder)
                }.fixedSize()
                Button(session.t(.clearMarks)) { session.clearSelection() }.buttonStyle(.plain)
            } else if session.atHome && !session.preferences.hideHomeExtras && session.homeState == nil {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(session.tint)
                Text(session.t(.homeUnreadable)).foregroundStyle(session.tint)
                Button(session.t(.tryAgain), action: session.loadHome).buttonStyle(.plain)
            } else if session.atHome, let problem = session.boardIssue {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(session.tint)
                Text(session.t(problem)).lineLimit(2)
                Button(session.t(.close)) { session.boardIssue = nil }.buttonStyle(.plain)
            } else if let notice = session.notice, session.editing == nil {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(session.tint)
                Text(session.t(notice.key, notice.context)).foregroundStyle(session.tint).lineLimit(2)
                if notice.key == .accessRequired {
                    Button(session.t(.settings), action: SystemActions.openAccessibility)
                        .buttonStyle(.plain).fontWeight(.semibold)
                    Button(session.t(.close)) { session.notice = nil }.buttonStyle(.plain)
                } else if notice.key.isShortcutIssue {
                    Button(session.t(.settings)) { session.pane = .general; session.toggleSettings() }
                        .buttonStyle(.plain).fontWeight(.semibold)
                } else if [.actionFailed, .tileNoSpace, .profileError, .profileNameError].contains(notice.key) {
                    Button(session.t(.close)) { session.notice = nil }.buttonStyle(.plain)
                } else {
                    Button(session.t(.refresh)) { session.refresh() }.buttonStyle(.plain).fontWeight(.semibold)
                }
            } else {
                if compact && session.searching { keyboardHint }
                Image(systemName: session.hovering == nil ? "cursorarrow" : "hand.draw")
                CursorContent(cursor: session.cursor) { id in
                    Text(hint(for: id)).lineLimit(1).minimumScaleFactor(0.8)
                }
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

    private func hint(for selection: String?) -> String {
        switch session.hovering {
        case .favorites: return session.t(.favorite)
        case .moveFavorite: return session.t(.moveHere)
        case .removeFavorite: return session.t(.unfavorite)
        case .slot: return session.t(.moveSlot)
        case .center(let id): return session.layout.titles[id] == nil ? session.t(.createFolder) : session.t(.moveToFolder, session.label(id))
        case .before, .after: return session.t(.moveHere)
        case .page(let index), .pageArrow(let index): return session.t(.moveToPage, String(index + 1))
        case .homeGroup(let id):
            let target = session.homePage?.groups.first { $0.id == id }
            return session.t(.homeGroupDrop, target.map(session.groupTitle) ?? session.t(.boardQuick))
        case .group(let id): return session.t(.moveToFolder, session.label(id))
        case nil:
            if session.preferences.desktop.locked { return session.t(.lockedHint) }
            if let id = session.boardCursor, let item = session.homePage?.shortcuts.first(where: { $0.id == id }) {
                switch item.target {
                case .app(let bookmark): return bookmark.resolve(in: session.apps)?.name ?? session.t(.boardMissingApp)
                case .site(let site): return site.address
                }
            }
            if session.homeSorted {
                let period = session.t(.popularityPeriod, String(session.preferences.popularityDays))
                if let selection, session.apps[selection] != nil {
                    return session.label(selection) + "  ·  " + session.t(.popularityCount, String(session.launchCount(selection))) + "  ·  " + period
                }
                return session.t(.popularity) + "  ·  " + period
            }
            if let id = selection, session.searching || session.catalogView {
                return session.pathTitle(id) + (session.dateLabel(id).map { "  ·  " + $0 } ?? "")
            }
            if session.group == Session.recent && !session.searching { return session.t(.recentHint) }
            if session.group == Session.suggestions && !session.searching { return session.t(.suggestionsHint) }
            if session.group == Layout.rare { return session.t(.rareHint) }
            if session.canArrange { return session.t(.dragHint) + "    ·    " + session.t(.quickHint) }
            return session.t(.menuHint)
        }
    }
}


private struct CursorContent<Content: View>: View {
    @ObservedObject var cursor: Session.Cursor
    @ViewBuilder let content: (String?) -> Content
    var body: some View { content(cursor.id) }
}

private struct SmartBar: View {
    @ObservedObject var session: Session

    var body: some View {
        let recent = session.group == Session.recent
        HStack(spacing: 10) {
            if session.rareSection {
                Picker(session.t(.rare), selection: Binding(get: { session.group }, set: session.go)) {
                    Text(session.t(.suggestions) + "  \(session.suggestedIDs.count)").tag(Session.suggestions)
                    Text(session.t(.manualRare) + "  \(session.manualCount)").tag(Layout.rare)
                }
                .labelsHidden().pickerStyle(.segmented).frame(width: 264)
                .accessibilityLabel(session.t(.rare))
                Spacer()
            }
            if recent || session.group == Session.suggestions {
                Text(session.t(recent ? .addedDate : .lastUsed)).foregroundStyle(Theme.muted)
                Picker(session.t(.timeRange), selection: recent ? $session.preferences.recentDays : $session.preferences.rareDays) {
                    ForEach(recent ? Preferences.recentPeriods : Preferences.rarePeriods, id: \.self) { days in
                        Text(session.t(.days, String(days))).tag(days)
                    }
                }
                .labelsHidden().frame(width: 102).accessibilityLabel(session.t(.timeRange))
            }
            if recent { Spacer() }
            Button { session.refresh() } label: {
                Label(session.t(.rescan), systemImage: "arrow.clockwise").padding(.horizontal, 10).frame(height: 28)
            }
            .buttonStyle(Press(fill: Theme.surface.opacity(0.055), radius: 8))
            .help(session.t(.rescan) + "  ⌘R")
        }
        .padding(.horizontal, 5)
        .font(.system(size: 12, weight: .medium))
    }
}

private struct PageMenu: View {
    @ObservedObject var session: Session
    private var compact: Bool { session.preferences.compactHeader }

    @ViewBuilder var commands: some View {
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
    }

    var body: some View {
        Menu {
            commands
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "rectangle.stack").font(.system(size: compact ? 15 : 12, weight: .medium))
                if !compact { Text(session.pageTitle(session.page)).lineLimit(1) }
                Image(systemName: "chevron.down").font(.caption2)
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .frame(width: compact ? 46 : 149, height: compact ? 34 : nil)
        .help(compact ? session.t(.movePages) + " · " + session.pageTitle(session.page) : session.t(.movePages))
        .accessibilityLabel(session.pageTitle(session.page))
    }
}

private struct FavoriteDropZone: ViewModifier {
    @ObservedObject var session: Session
    var compact = false
    @ViewState private var fileHover = false

    func body(content: Content) -> some View {
        let active = session.hovering == .favorites || fileHover
        let shape = RoundedRectangle(cornerRadius: compact ? 18 : 15, style: .continuous)
        let target = content
            .gridTarget(.favorites)
            .overlay {
                if !session.readOnly && (active || session.offeringFavorites) {
                    shape.fill(session.tint.opacity(active ? 0.19 : 0.05))
                        .overlay(shape.strokeBorder(session.tint.opacity(active ? 0.95 : 0.5),
                                                    style: StrokeStyle(lineWidth: active ? 2 : 1,
                                                                       dash: active ? [] : [5, 4])))
                        .allowsHitTesting(false)
                }
            }
        if compact || session.readOnly {
            target
        } else {
            target.contentShape(Rectangle())
                .dropDestination(for: URL.self) { urls, _ in
                    session.addFavoriteApplications(urls)
                } isTargeted: { fileHover = $0 }
        }
    }
}

private struct QuickStrip: View {
    @ObservedObject var session: Session
    @ViewState private var showOrder = false
    private var simplified: Bool { session.preferences.windowMode.simplified }
    private var iconSide: CGFloat { simplified ? 34 : 37 }
    private let spacing: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            let paired = session.showsFavoriteStrip && session.showsRecentStrip
            let width = proxy.size.width
            let leftWidth = paired ? floor((width - 1) / 2) : width
            let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
            HStack(spacing: 0) {
                if simplified { Spacer(minLength: 0) }
                if session.showsFavoriteStrip {
                    favorites(width: leftWidth)
                        .frame(width: paired && !simplified ? leftWidth : nil, alignment: .leading)
                        .modifier(FavoriteDropZone(session: session))
                        .modifier(StripBounds(section: .favorites))
                }
                if paired {
                    Rectangle().fill(Theme.surface.opacity(0.17)).frame(width: 1, height: simplified ? 21 : 26)
                }
                if session.showsRecentStrip {
                    recents
                        .frame(maxWidth: simplified ? nil : .infinity, alignment: .leading)
                        .modifier(StripBounds(section: .recents))
                }
                if simplified { Spacer(minLength: 0) }
            }
            .background(session.tint.opacity(simplified ? 0 : 0.055), in: shape)
            .overlay(shape.strokeBorder(session.tint.opacity(simplified ? 0 : 0.12)).allowsHitTesting(false))
        }
    }

    private func heading(_ title: Phrase, symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(session.tint)
            if !simplified { Text(session.t(title)).foregroundStyle(Theme.text) }
        }
        .font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize()
        .accessibilityElement(children: .ignore).accessibilityLabel(session.t(title))
        .help(session.t(title == .favorites ? .favoriteDragHint : .recentsHint))
    }

    private func favorites(width: CGFloat) -> some View {
        let ids = session.favoriteIDs
        // The small star doubles as the picker in the simplified strip.
        let capacity = max(1, Int((width - (simplified ? 65 : 164)) / (iconSide + spacing)))
        let limit = ids.count > capacity ? max(1, capacity - 2) : capacity
        return HStack(spacing: spacing) {
            if simplified && !session.readOnly {
                Button { session.editBoard(.favorite) } label: {
                    heading(.favorites, symbol: "star.fill").frame(width: 26, height: 30)
                }
                .buttonStyle(Press(radius: 8))
                .help(session.t(.favorite)).accessibilityLabel(session.t(.favorite))
            } else {
                heading(.favorites, symbol: "star.fill").padding(.trailing, 5)
            }
            ForEach(ids.prefix(limit), id: \.self) { id in
                shortcut(id, pinned: true)
            }
            if ids.count > limit {
                Menu("+\(ids.count - limit)") {
                    ForEach(ids.dropFirst(limit), id: \.self) { id in
                        Button(session.label(id)) { session.activate(id) }
                    }
                    if !session.readOnly {
                        Divider()
                        Button(session.t(.orderFavorites)) { showOrder = true }
                    }
                }.fixedSize()
                .popover(isPresented: $showOrder) { FavoriteOrder(session: session) }
            }
            if !simplified { addFavorite(expanded: ids.isEmpty) }
        }
        .padding(.horizontal, 14)
        .frame(maxHeight: .infinity)
    }

    private func addFavorite(expanded: Bool) -> some View {
        Button { session.editBoard(.favorite) } label: {
            HStack(spacing: 5) {
                Image(systemName: session.readOnly ? "lock" : "plus")
                if expanded { Text(session.t(.boardAddApp)) }
            }
            .font(.system(size: 12, weight: .medium)).lineLimit(1)
            .foregroundStyle(session.tint)
            .padding(.horizontal, expanded ? 10 : 0)
            .frame(minWidth: 29, minHeight: 29)
        }
        .buttonStyle(Press(fill: session.tint.opacity(0.09), radius: 9, border: session.tint.opacity(0.17)))
        .disabled(session.readOnly)
        .help(session.t(session.readOnly ? .lockedHint : .favorite))
        .accessibilityLabel(session.t(.favorite))
        #if WINDOW_TESTS
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.pinFrame = $0 }
        .onDisappear { WindowTests.pinFrame = nil }
        #endif
    }

    private var recents: some View {
        HStack(spacing: spacing) {
            heading(.recents, symbol: "clock.arrow.circlepath").padding(.trailing, 5)
            ForEach(session.lastOpenedIDs, id: \.self) { id in
                shortcut(id, pinned: false)
            }
            if !simplified && !session.starterIDs.isEmpty {
                Spacer(minLength: 2)
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                    Text(session.t(.suggestions)).lineLimit(1)
                }
                .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.muted)
                .help(session.t(.recentsHint))
                ForEach(session.starterIDs, id: \.self) { id in
                    shortcut(id, pinned: false, suggested: true)
                }
            } else if session.lastOpenedIDs.isEmpty {
                Text(session.t(.recentsEmpty)).font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, 14)
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder private func shortcut(_ id: String, pinned: Bool, suggested: Bool = false) -> some View {
        if let app = session.apps[id] {
            let label = suggested ? session.t(.starterApp, app.name) : app.name
            Button { session.activate(id) } label: {
                Image(nsImage: Icons.image(app)).resizable()
                    .padding(suggested ? 2 : 0).frame(width: iconSide, height: iconSide)
            }
            .buttonStyle(Press())
            .help(pinned && !session.readOnly ? label + " · " + session.t(.pinMoveHint) : label)
            .accessibilityLabel(label)
            .modifier(DocumentTarget(session: session, id: id, acceptsPins: pinned))
            .opacity(pinned && session.movingFavorite == id ? 0.30 : 1)
            .overlay {
                if pinned, case .moveFavorite(let anchor, let after) = session.hovering, anchor == id {
                    Capsule().fill(session.tint).frame(width: 3, height: 31)
                        .offset(x: (after ? 1 : -1) * (iconSide + spacing) / 2)
                        .allowsHitTesting(false)
                }
            }
            .contextMenu {
                AppCommands(session: session, app: app)
                Button(session.t(.locate)) { session.locate(id) }
                if !session.readOnly {
                    if pinned, let index = session.favoriteIDs.firstIndex(of: id) {
                        if index > 0 {
                            let left = session.favoriteIDs[index - 1]
                            Button(session.t(.shiftLeft)) { session.drop(id, on: .moveFavorite(anchor: left, after: false)) }
                        }
                        if index + 1 < session.favoriteIDs.count {
                            let right = session.favoriteIDs[index + 1]
                            Button(session.t(.shiftRight)) { session.drop(id, on: .moveFavorite(anchor: right, after: true)) }
                        }
                    }
                    Button(session.t(pinned ? .unfavorite : .favorite)) { session.pin(id) }
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                if pinned && urls.contains(where: { $0.pathExtension.lowercased() == "app" }) {
                    return session.addFavoriteApplications(urls)
                }
                return session.documents(urls, to: id)
            }
            .shortcutSource(id)
            #if WINDOW_TESTS
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.quickButtons[id] = $0 }
            #endif
        }
    }
}

// The overflow menu remains a one-click launcher. Its order editor also gives
// pins beyond the visible strip a way back to the front.
private struct FavoriteOrder: View {
    @ObservedObject var session: Session

    var body: some View {
        let ids = session.favoriteIDs
        VStack(alignment: .leading, spacing: 6) {
            Label(session.t(.favorites), systemImage: "star.fill").font(.headline)
                .padding([.top, .horizontal], 14)
            List {
                ForEach(ids, id: \.self) { id in
                    if let app = session.apps[id] {
                        HStack(spacing: 9) {
                            Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                            Image(nsImage: Icons.image(app)).resizable().frame(width: 28, height: 28)
                            Text(app.name).lineLimit(1)
                            Spacer(minLength: 4)
                            Button { session.drop(id, on: .removeFavorite) } label: {
                                Image(systemName: "minus.circle")
                            }.buttonStyle(.borderless).help(session.t(.unfavorite))
                                .accessibilityLabel(session.t(.unfavorite))
                        }
                        .contentShape(Rectangle())
                    }
                }
                .onMove { from, to in
                    guard ids == session.favoriteIDs, from.count == 1, let index = from.first,
                          ids.indices.contains(index), (0...ids.count).contains(to), to != index, to != index + 1 else { return }
                    let after = to > index
                    session.drop(ids[index], on: .moveFavorite(anchor: ids[after ? to - 1 : to], after: after))
                }
            }.listStyle(.plain)
        }.frame(width: 292, height: 330)
    }
}

private struct StripBounds: ViewModifier {
    let section: Phrase

    func body(content: Content) -> some View {
        #if WINDOW_TESTS
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.quickBars[section] = $0 }
            .onDisappear { WindowTests.quickBars[section] = nil }
        #else
        content
        #endif
    }
}

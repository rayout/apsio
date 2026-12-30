import Foundation
import Combine

struct BoardState {
    struct Location {
        let page: UUID
        let homePage: Int?
        let item: UUID
        let site: BoardSite
    }

    struct Snapshot {
        var book: BoardBook
        var selected: UUID
    }

    var movingForward = true
    private(set) var lastWidgetsPage = 0
    private(set) var lastGroupsPage = 0
    private let home: Bool
    var snapshot: Snapshot
    var past: [Snapshot] = []
    var future: [Snapshot] = []
    private(set) var sites: [String: Location] = [:]
    private(set) var searchKeys: [SearchIndex.Website] = []

    var book: BoardBook { snapshot.book }
    var number: Int { book.pages.firstIndex { $0.id == snapshot.selected } ?? 0 }
    var page: BoardPage { book.pages[number] }

    init(_ book: BoardBook, home: Bool = false) {
        self.home = home
        snapshot = Snapshot(book: book, selected: book.start ?? book.pages[0].id)
        indexSites()
    }

    mutating func indexSites() {
        lastWidgetsPage = 0
        lastGroupsPage = 0
        sites.removeAll(keepingCapacity: true)
        searchKeys.removeAll(keepingCapacity: true)
        for (index, page) in book.pages.enumerated() {
            if home && !page.widgets.isEmpty { lastWidgetsPage = index }
            if home && page.hasHomeGroups { lastGroupsPage = index }
            for group in page.groups {
                for item in group.items {
                    guard case .site(let site) = item.target, let url = BoardSite.url(site.address) else { continue }
                    sites[item.searchID] = Location(page: page.id, homePage: home ? index : nil, item: item.id, site: site)
                    searchKeys.append(.init(id: item.searchID, title: site.name, host: BoardSite.domain(url)))
                }
            }
        }
    }
}

@MainActor
final class BoardDraft: ObservableObject, Identifiable {
    enum Action: Equatable {
        case page, group, website, application, favorite, note, deletePage, deleteGroup, widgetHelp
    }

    let id = UUID()
    let action: Action
    let page: UUID?
    @Published var group: UUID?
    let target: UUID?
    @Published var name = ""
    @Published var address = "" {
        didSet {
            if oldValue != address {
                problem = nil
                if SiteIcon.origin(for: oldValue) != SiteIcon.origin(for: address) {
                    cancelIcon()
                    picture = nil
                }
            }
        }
    }
    @Published var picture: FolderPicture?
    @Published var problem: Phrase?
    @Published var loading = false
    private var task: Task<Void, Never>?

    // The Favorites picker reuses the app search without creating a Home page or a group.
    private init() {
        action = .favorite
        page = nil
        target = nil
    }

    static func favoritePicker() -> BoardDraft { BoardDraft() }

    init(_ action: Action, page: BoardPage, group: UUID?, target: UUID?) {
        self.action = action
        self.page = page.id
        self.group = group ?? page.groups[0].id
        self.target = target
        switch action {
        case .page, .deletePage:
            if target != nil { name = page.name ?? "" }
        case .group, .deleteGroup:
            name = page.groups.first { $0.id == target }?.name ?? ""
        case .note: name = page.note
        case .website:
            if let item = page.shortcuts.first(where: { $0.id == target }), case .site(let site) = item.target {
                name = site.name
                address = site.address
                picture = site.picture
            }
        case .application, .favorite, .widgetHelp: break
        }
    }

    func cancelIcon() {
        task?.cancel()
        task = nil
        loading = false
    }

    func loadIcon(_ request: @escaping (URL) async throws -> FolderPicture = SiteIcon.fetch) {
        guard let origin = SiteIcon.origin(for: address) else { return }
        receiveIcon(failure: .boardIconError) { try await request(origin) }
    }

    func importIcon(_ file: URL) {
        guard file.isFileURL, BoardSite.url(address) != nil else { return }
        receiveIcon(failure: .invalidPicture) {
            try await Task.detached(priority: .userInitiated) { try FolderPicture(file: file) }.value
        }
    }

    private func receiveIcon(failure: Phrase, _ request: @escaping () async throws -> FolderPicture) {
        guard !loading, action == .website else { return }
        problem = nil
        loading = true
        task = Task { [weak self] in
            do {
                let image = try await request()
                guard !Task.isCancelled else { return }
                self?.picture = image
            } catch {
                guard !Task.isCancelled else { return }
                self?.problem = failure == .invalidPicture ? (error as? Issue)?.key ?? failure : failure
            }
            self?.cancelIcon()
        }
    }
}

extension Session {
    var homePage: BoardPage? {
        guard atHome, let pages = homeState?.book.pages, pages.indices.contains(page) else { return nil }
        return pages[page]
    }

    // Filtering is for rendering only. Editors always operate on the full
    // book so editing a note can never erase hidden groups, or vice versa.
    var visibleHomePage: BoardPage? {
        guard var surface = homePage else { return nil }
        let visible = preferences.elements
        if !visible.groups { surface.groups = [] }
        if !visible.widgets && !surface.widgets.isEmpty { surface.widgets = [] }
        return surface.hasHomeContent ? surface : nil
    }

    var hasHomeContent: Bool { visibleHomePage != nil }
    var surfacePage: BoardPage? { atHome ? homePage : currentBoard }
    var canEditSurface: Bool { atHome ? !readOnly && homeState != nil : canEditBoards }

    func website(_ id: String) -> BoardState.Location? {
        guard id.hasPrefix("site:") else { return nil }
        return (preferences.elements.groups ? homeState?.sites[id] : nil) ?? boardState?.sites[id]
    }

    func locateTitle(_ id: String) -> Phrase {
        guard let link = website(id) else { return .locate }
        return link.homePage == nil ? .boardLocate : .homeLocate
    }

    func loadHome() {
        guard !preferences.hideHomeExtras else { return }
        do {
            applyHome(try store.loadBoards(home: true))
            if notice?.key == .homeUnreadable { notice = nil }
        } catch {
            homeState = nil
            notice = Notice(key: .homeUnreadable)
            boardSearchChanged()
        }
    }

    func applyHome(_ book: BoardBook) {
        homeState = BoardState(book, home: true)
        if atHome { clearSelection(); boardIssue = nil }
        boardSearchChanged()
    }

    // Ordinary grid page numbers remain stable. An empty placeholder occupies no screen space.
    private func prepareHomePage() {
        guard atHome, canEditSurface, homePage == nil, page < 1000, var book = homeState?.book else { return }
        while book.pages.count <= page { book.pages.append(BoardPage(widgets: [])) }
        homeState = BoardState(book, home: true)
    }

    func addHomeShortcut(_ app: Installed, group: UUID? = nil) {
        guard atHome, preferences.elements.groups, canEditSurface, !modal, apps[app.id] != nil else { return }
        prepareHomePage()
        guard let target = group ?? homePage?.groups.first?.id else { return }
        let item = BoardItem(target: .app(BoardApp(app)))
        if changeBoard({ book, index in try book.pages[index].add(item, to: target, catalog: apps) }) {
            boardCursor = item.id
        }
    }

    var inBoards: Bool { preferences.showBoards && group == Self.boards }
    var onBoard: Bool { inBoards && !searching }
    var currentBoard: BoardPage? { boardState?.page }
    var boardNumber: Int { boardState?.number ?? 0 }
    var boardCount: Int { boardState?.book.pages.count ?? 0 }
    var canEditBoards: Bool { preferences.showBoards && boardState != nil && !readOnly }

    func boardTitle(_ id: UUID) -> String {
        boardState?.book.pages.first { $0.id == id }?.name ?? t(.boardToday)
    }

    func groupTitle(_ group: BoardGroup) -> String { group.name ?? t(.boardQuick) }

    func loadBoards() {
        guard preferences.showBoards else { return }
        do {
            boardState = BoardState(try store.loadBoards())
            boardIssue = nil
        } catch {
            // Keep a damaged or newer file intact and let the rest of the launcher keep working.
            boardState = nil
        }
        boardSearchChanged()
    }

    func selectBoard(_ id: UUID) {
        guard boardState?.book.pages.contains(where: { $0.id == id }) == true else { return }
        boardCursor = nil
        boardIssue = nil
        let number = boardState?.book.pages.firstIndex { $0.id == id } ?? 0
        let forward = number >= boardNumber
        boardState?.movingForward = forward
        boardState?.snapshot.selected = id
    }

    func showBoard(_ index: Int) {
        guard onBoard, !modal, let pages = boardState?.book.pages, pages.indices.contains(index) else { return }
        selectBoard(pages[index].id)
    }

    @discardableResult
    private func changeBoard(home: Bool? = nil, _ edit: (inout BoardBook, Int) throws -> Void) -> Bool {
        let home = home ?? atHome
        if home { prepareHomePage() }
        guard home ? canEditSurface : canEditBoards,
              var state = home ? homeState : boardState else { return false }
        do {
            let previous = state.snapshot
            var book = previous.book
            let number = home ? page : state.number
            guard book.pages.indices.contains(number) else { throw Issue(.boardLimit) }
            try edit(&book, number)
            guard book != previous.book else { return true }
            try store.saveBoards(book, home: home)
            if home {
                recordHome(previous.book)
                applyHome(book)
                if page >= pageCount { showPage(pageCount - 1) }
                return true
            }
            if !book.pages.contains(where: { $0.id == previous.selected }) {
                state.snapshot.selected = book.pages[min(state.number, book.pages.count - 1)].id
            }
            state.past.append(previous)
            if state.past.count > 16 { state.past.removeFirst() }
            state.future.removeAll()
            state.snapshot.book = book
            applyBoards(state)
            return true
        } catch {
            let message = (error as? Issue)?.key ?? .saveFailed
            if let boardDraft { boardDraft.problem = message }
            else if home || onBoard { boardIssue = message }
            else { notice = Notice(key: message) }
            return false
        }
    }

    private func applyBoards(_ newState: BoardState) {
        var state = newState
        state.indexSites()
        boardState = state
        boardCursor = nil
        boardIssue = nil
        boardSearchChanged()
    }

    func boardHistory(redo: Bool) {
        guard !modal, canEditBoards, var state = boardState,
              let next = redo ? state.future.popLast() : state.past.popLast() else { return }
        do {
            try store.saveBoards(next.book)
            if redo { state.past.append(state.snapshot) }
            else { state.future.append(state.snapshot) }
            state.snapshot = next
            applyBoards(state)
        } catch { boardIssue = .saveFailed }
    }

    func editBoard(_ action: BoardDraft.Action, group: UUID? = nil, target: UUID? = nil, url: URL? = nil) {
        if action == .favorite {
            guard !readOnly, !modal, !searching, !onBoard else { return }
            boardDraft = .favoritePicker()
            return
        }
        guard (onBoard || atHome), canEditSurface, !modal else { return }
        if atHome {
            guard action != .page && action != .deletePage else { return }
            prepareHomePage()
        }
        guard let page = surfacePage else { return }
        boardIssue = nil
        let draft = BoardDraft(action, page: page, group: group, target: target)
        if let target, draft.name.isEmpty {
            if action == .page || action == .deletePage { draft.name = boardTitle(target) }
            if let entry = page.groups.first(where: { $0.id == target }) { draft.name = groupTitle(entry) }
        }
        if let url { draft.address = url.absoluteString }
        boardDraft = draft
    }

    func startWebsite() {
        guard inBoards, canEditBoards, !modal else { return }
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = text.contains(".") || text.contains("://") ? BoardSite.url(text) : nil
        if !query.isEmpty { go(Self.boards) }
        editBoard(.website, url: url)
    }

    func cancelBoardEditor() {
        guard let boardDraft else { return }
        boardDraft.cancelIcon()
        self.boardDraft = nil
    }

    func boardApps(matching term: String) -> [Installed] {
        let filter = term.trimmingCharacters(in: .whitespacesAndNewlines)
        let results = filter.isEmpty ? sorted :
            appIndex.results(for: filter, folders: [], label: label).ids.compactMap { apps[$0] }
        guard boardDraft?.action == .favorite else { return results }
        let pinned = Set(favoriteIDs)
        return results.filter { !pinned.contains($0.id) && (!filter.isEmpty || path(to: $0.id).first != Layout.rare) }
    }

    func saveBoardEditor(app: Installed? = nil) {
        guard let draft = boardDraft, !draft.loading else { return }
        if draft.action == .favorite {
            guard !readOnly else { draft.problem = .lockedHint; return }
            let candidates = boardApps(matching: draft.name)
            guard let choice = app ?? candidates.first, candidates.contains(where: { $0.id == choice.id }) else {
                draft.problem = .noResults
                return
            }
            if pin(choice.id) { cancelBoardEditor() }
            else { draft.problem = notice?.key ?? .saveFailed }
            return
        }
        guard let group = draft.group, draft.page == surfacePage?.id else { return }
        if draft.action == .widgetHelp { cancelBoardEditor(); return }
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let newID = UUID()
        var reveal: UUID?
        let saved = changeBoard { book, index in
            var page = book.pages[index]
            func checkName() throws {
                guard !name.isEmpty, name.count <= 64 else { throw Issue(.boardNameError) }
            }
            switch draft.action {
            case .widgetHelp, .favorite: return
            case .page:
                try checkName()
                if draft.target != nil {
                    page.name = name
                } else {
                    book.pages.append(BoardPage(id: newID, name: name, widgets: []))
                }
            case .group:
                try checkName()
                if let target = draft.target {
                    let g = try page.groupIndex(target)
                    page.groups[g].name = name
                } else if page.groups.count == 1, page.groups[0].items.isEmpty, page.groups[0].name == nil {
                    page.groups[0].name = name
                } else {
                    page.groups.append(BoardGroup(id: newID, name: name))
                }
            case .note:
                guard draft.name.count <= BoardPage.maxNoteLength else { throw Issue(.boardNoteLimit) }
                page.note = draft.name
            case .application:
                guard let choice = app ?? boardApps(matching: name).first, apps[choice.id] != nil else {
                    throw Issue(.noResults)
                }
                try page.add(BoardItem(id: newID, target: .app(BoardApp(choice))), to: group, catalog: apps)
                reveal = newID
            case .website:
                let link = try BoardSite(name: name, address: draft.address, picture: draft.picture)
                if let id = draft.target {
                    let pos = try book.position(of: id)
                    guard pos.page == index else { throw Issue(.layoutChanged) }
                    var item = page.groups[pos.group].items.remove(at: pos.item)
                    item.target = .site(link)
                    let g = try page.groupIndex(group)
                    if g == pos.group { page.groups[g].items.insert(item, at: pos.item) }
                    else { page.groups[g].items.append(item) }
                    reveal = id
                } else {
                    try page.add(BoardItem(id: newID, target: .site(link)), to: group)
                    reveal = newID
                }
            case .deleteGroup:
                guard let id = draft.target, page.groups.count > 1 || atHome else { throw Issue(.layoutChanged) }
                page.groups.remove(at: try page.groupIndex(id))
                if page.groups.isEmpty { page.groups = [BoardGroup()] }
            case .deletePage:
                guard book.pages.count > 1 else { throw Issue(.layoutChanged) }
                book.pages.remove(at: index)
                if book.start == page.id { book.start = nil }
                return
            }
            book.pages[index] = page
        }
        guard saved else { return }
        cancelBoardEditor()
        if draft.action == .page, draft.target == nil { selectBoard(newID) }
        boardCursor = reveal
    }

    func toggleStartBoard() {
        guard onBoard else { return }
        changeBoard { book, i in book.start = book.start == book.pages[i].id ? nil : book.pages[i].id }
    }

    func toggleWidget(_ widget: BoardWidget) {
        changeBoard { book, i in
            if book.pages[i].widgets.contains(widget) { book.pages[i].widgets.removeAll { $0 == widget } }
            else { book.pages[i].widgets.append(widget) }
        }
    }

    func setCompactWidgets(_ value: Bool, on page: UUID) {
        guard atHome || onBoard, !modal, canEditSurface, surfacePage?.id == page,
              surfacePage?.widgets.isEmpty == false else { return }
        changeBoard { book, index in book.pages[index].compactWidgets = value ? true : nil }
    }

    func chooseDisk(_ id: String?, on page: UUID) {
        guard surfacePage?.id == page, surfacePage?.widgets.contains(.disks) == true else { return }
        changeBoard { book, index in book.pages[index].preferredDisk = id }
    }

    func chooseFolder(_ url: URL, at slot: Int, on page: UUID) {
        guard !modal, canEditSurface, surfacePage?.id == page, surfacePage?.widgets.contains(.folders) == true else { return }
        changeBoard { book, index in try book.pages[index].setFolder(url, at: slot) }
    }

    func resetFolders(on page: UUID) {
        guard !modal, canEditSurface, surfacePage?.id == page, surfacePage?.widgets.contains(.folders) == true else { return }
        changeBoard { book, index in book.pages[index].resetFolders() }
    }

    func nudgeBoard(_ step: Int, group: UUID? = nil, widget: BoardWidget? = nil) {
        changeBoard { book, p in
            if let group {
                let i = try book.pages[p].groupIndex(group)
                if book.pages[p].groups.indices.contains(i + step) { book.pages[p].groups.swapAt(i, i + step) }
            } else if let widget {
                if let i = book.pages[p].widgets.firstIndex(of: widget),
                   book.pages[p].widgets.indices.contains(i + step) { book.pages[p].widgets.swapAt(i, i + step) }
            } else if onBoard, book.pages.indices.contains(p + step) {
                book.pages.swapAt(p, p + step)
            }
        }
    }

    func addToBoard(_ app: Installed, page: UUID, group: UUID) {
        guard !modal, apps[app.id] != nil else { return }
        let item = BoardItem(target: .app(BoardApp(app)))
        if changeBoard(home: false, { book, _ in
            guard let p = book.pages.firstIndex(where: { $0.id == page }) else { throw Issue(.layoutChanged) }
            try book.pages[p].add(item, to: group, catalog: apps)
        }) {
            go(Self.boards)
            selectBoard(page)
            boardCursor = item.id
        }
    }

    @discardableResult
    func moveShortcut(_ id: UUID, to group: UUID, before anchor: UUID? = nil) -> Bool {
        guard (onBoard || atHome), !modal else { return false }
        let moved = changeBoard { book, _ in try book.move(id, to: group, before: anchor, catalog: apps) }
        if moved, let state = atHome ? homeState : boardState, let pos = try? state.book.position(of: id) {
            if atHome { showPage(pos.page) }
            else { selectBoard(state.book.pages[pos.page].id) }
            boardCursor = id
        }
        return moved
    }

    func removeShortcut(_ id: UUID) {
        changeBoard { book, _ in
            let pos = try book.position(of: id)
            book.pages[pos.page].groups[pos.group].items.remove(at: pos.item)
        }
    }

    func activateShortcut(_ id: UUID) {
        guard (onBoard || atHome), !busy, !modal, let item = surfacePage?.shortcuts.first(where: { $0.id == id }) else { return }
        if atHome { clearSelection() }
        boardCursor = id
        boardIssue = nil
        switch item.target {
        case .app(let bookmark):
            guard let app = bookmark.resolve(in: apps) else { boardIssue = .boardMissingApp; return }
            activate(app.id)
        case .site(let link): visit(link)
        }
    }

    func visit(_ site: BoardSite) {
        guard !busy, !modal, (preferences.showBoards || homeState != nil), let url = BoardSite.url(site.address) else { return }
        if openWebsite(url) { hide(); reset() }
        else { notice = Notice(key: .launchFailed, context: site.name) }
    }
}

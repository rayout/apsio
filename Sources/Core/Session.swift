import Foundation
import Combine

enum Destination: Hashable {
    case before(String), after(String), center(String), group(String), page(Int), pageArrow(Int), slot(Int), homeGroup(UUID)
    case favorites
    case moveFavorite(anchor: String, after: Bool), removeFavorite
}

enum FolderAction: Equatable {
    case aliases(String), tileNote(UUID, inserting: GridWidget? = nil)
    case create(parent: String, items: [String])
    case rename(String)
    case dissolve(String)
    case namePage(Int)
    case divider(group: String, row: Int)
}

@MainActor
final class Session: ObservableObject {
    static let all = "all"
    static let recent = "recent"
    static let suggestions = "suggestions"
    static let boards = "boards"
    @Published var boardState: BoardState?
    @Published var homeState: BoardState?
    @Published var boardDraft: BoardDraft?
    @Published var boardCursor: UUID?
    @Published var boardIssue: Phrase?
    var openWebsite: (URL) -> Bool = { _ in false }
    var openFolder: (URL) -> Bool = { _ in false }
    @Published var expandedFolder: String?
    @Published var optionHeld = false
    var editingLayout: Bool { optionHeld && !readOnly && !modal && !searching }
    var folderPanel: Bool {
        guard preferences.popupFolders, !searching, expandedFolder != group,
              layout.titles[group] != nil, layout.rowTitles?[group]?.isEmpty != false else { return false }
        return (visible[group]?.count ?? 0) <= 9
    }
    var columns: Int { folderPanel ? 3 : preferences.desktop.columns }
    var rows: Int { folderPanel ? max(1, (children(group).count + 2) / 3) : preferences.desktop.rows }
    var pageSize: Int { columns * rows }
    var readOnly: Bool { locked || preferences.desktop.locked }
    var atHome: Bool { !searching && group == Layout.home }
    var catalogView: Bool { group == Self.all || group == Self.recent || group == Self.suggestions || group == Self.boards }
    var rareSection: Bool { group == Layout.rare || group == Self.suggestions }
    private var counts: [String: Int] = [:]
    var manualCount: Int { counts[Layout.rare] ?? 0 }
    var itemCount: Int { searching || catalogView ? items.count : (counts[group] ?? 0) }
    private(set) var favoriteIDs: [String] = []
    var showsRecentStrip: Bool {
        atHome && preferences.showRecents && (!preferences.windowMode.simplified || !lastOpenedIDs.isEmpty)
    }
    var showsFavoriteStrip: Bool {
        !searching && !onBoard && preferences.elements.favorites &&
            (!favoriteIDs.isEmpty || (!preferences.windowMode.simplified && showsRecentStrip))
    }
    var showsQuickStrip: Bool { showsRecentStrip || showsFavoriteStrip }
    private var lastNamedPage = 0
    var maxNamedPage: Int { atHome ? lastNamedPage : 0 }
    func pageTitle(_ number: Int) -> String {
        if atHome, let name = layout.pages?[number] { return name }
        return t(.page, String(number + 1))
    }
    typealias Opener = (Installed, @escaping @MainActor (Bool) -> Void) -> Void
    let rootStore: Store
    private(set) var store: Store
    @Published var profiles: ProfileLibrary
    @Published var profileIssue: Phrase?
    let profilesLocked: Bool
    var deferredProfileLink: URL?
    var defersProfileChange: () -> Bool = { false }
    private var hiddenAt: ContinuousClock.Instant?
    let open: Opener
    @Published private(set) var layout = Layout()
    // Both views of the catalog are published together by setCatalog.
    private(set) var apps: [String: Installed] = [:]
    private(set) var sorted: [Installed] = []
    @Published private(set) var locked = false
    // At most one request owns the current presentation. Older requests can
    // still finish and contribute to history after another shortcut press.
    private final class Launch {
        let started = Date()
        var completed = false
        var hidden = false
    }
    private var pendingLaunch: Launch?
    var busy: Bool { pendingLaunch != nil }
    var restoreAfterLaunchFailure: () -> Void = {}
    @Published private(set) var group = Layout.home
    @Published private(set) var page = 0
    // The parent chain is the back path. Remember just the folders we left,
    // including the page and focused item, independently of layout undo/redo.
    private struct FolderVisit {
        let id: String
        let page: Int
        let selection: String?
    }
    private var forwardFolders: [FolderVisit] = []
    // Arrow keys within one page only affect the cursor, its hint and the selected cells.
    @MainActor
    final class Cursor: ObservableObject {
        @Published fileprivate(set) var id: String?
    }
    let cursor = Cursor()
    private(set) var selection: String? {
        get { cursor.id }
        set { if cursor.id != newValue { cursor.id = newValue } }
    }
    @Published var focusRequest = 0
    @Published var query = "" {
        didSet {
            guard query != oldValue else { return }
            if !marked.isEmpty { marked = [] }
            if boardCursor != nil { boardCursor = nil }
            if !searching { previousPage = page }
            updateSearchResults()
            let nextPage = searching ? 0 : min(previousPage, pageCount - 1)
            if page != nextPage { page = nextPage }
            selection = searching ? searchResults.ids.first : nil
        }
    }
    @Published var editing: FolderAction?
    @Published var draft = ""
    @Published var dividerRow = 0
    @Published var decoration = FolderStyle()
    @Published private(set) var importingPicture: Task<Void, Never>?
    @Published private(set) var marked: Set<String> = []
    private enum Edit {
        case grid(Layout)
        case home(BoardBook, Int)
        var isHome: Bool { if case .home = self { return true }; return false }
    }
    private var previous: [Edit] = []
    private var following: [Edit] = []

    private func remember(_ edit: Edit) {
        previous.append(edit)
        if previous.count > 30 { previous.removeFirst() }
        following.removeAll()
    }

    func recordHome(_ book: BoardBook) {
        remember(.home(book, page))
    }
    @Published var loginEnabled = false
    @Published var loginMessage: Phrase?
    @Published var recording = false
    struct KeyIssue {
        let phrase: Phrase
        let key: KeyBinding
    }
    @Published var keyIssue: KeyIssue?
    var requestLogin: (Bool) -> Void = { _ in }
    var requestFullscreen: (Bool) -> Void = { _ in }
    var applyShortcut: (KeyBinding, Bool) -> Phrase? = { _, _ in nil }
    var backupAction: (Bool) -> Void = { _ in }
    var openDocuments: ([URL], Installed, @escaping @MainActor (Bool) -> Void) -> Void = { _, _, done in done(false) }
    var quickAccess: () -> Bool = { false }
    var runAction: (AppAction, Installed, @escaping @MainActor (Bool) -> Void) -> Void = { _, _, done in done(false) }
    private func availableEdit(in edits: [Edit]) -> Int? {
        edits.lastIndex { !$0.isHome || homeState != nil }
    }
    var canUndo: Bool { !readOnly && (onBoard ? boardState?.past.isEmpty == false : availableEdit(in: previous) != nil) }
    var canRedo: Bool { !readOnly && (onBoard ? boardState?.future.isEmpty == false : availableEdit(in: following) != nil) }
    var orderedSelection: [String] { marked.isEmpty ? [] : items.filter(marked.contains) }
    var shortcutName: String { preferences.desktop.hotkey.display(strings) }
    private var dates: AppDates
    private var popularityCounts: [String: Int] = [:]
    private var rankedHome: [String]?
    var homeProjection: GridProjection?
    var homeOrder: [String] { preferences.rankByLaunches ? rankedHome ?? children(Layout.home) : children(Layout.home) }
    var homeSorted: Bool { atHome && preferences.rankByLaunches }

    // Only the app slots change. Manual positions, gaps, folders and their contents
    // remain in Layout, so switching back never needs to restore a backup.
    func updatePopularity(now: Date = Date()) {
        guard preferences.rankByLaunches else {
            if rankedHome != nil {
                rankedHome = nil
                popularityCounts = [:]
                searchOrderDirty = true
                contentVersion &+= 1
                rebuildGridProjection()
            }
            return
        }
        let counts = dates.counts(days: preferences.popularityDays, now: now)
        guard rankedHome == nil || counts != popularityCounts else { return }
        let home = children(Layout.home)
        let candidates = home.compactMap { id -> (String, Int)? in
            guard let app = apps[id] else { return nil }
            return (id, counts[app.bundle] ?? 0)
        }
        var order = candidates.sorted { $0.1 > $1.1 }.makeIterator()
        rankedHome = home.map { id in apps[id] == nil ? id : (order.next()?.0 ?? id) }
        popularityCounts = counts
        searchOrderDirty = true
        rebuildGridProjection()
        contentVersion &+= 1
    }

    func launchCount(_ id: String) -> Int {
        guard let app = apps[id] else { return 0 }
        return popularityCounts[app.bundle] ?? 0
    }
    var runningBundles: () -> Set<String> = { [] }
    @Published private(set) var recentIDs: [String] = []
    @Published private(set) var lastOpenedIDs: [String] = []
    @Published private(set) var starterIDs: [String] = []
    @Published private(set) var suggestedIDs: [String] = []

    private func rebuildSections() {
        let now = Date()
        updatePopularity(now: now)
        let lists = dates.sections(sorted, layout: layout, preferences: preferences, now: now)
        let running = lists.suggestions.isEmpty ? [] : runningBundles()
        let candidates = lists.suggestions.filter { id in
            guard let app = apps[id] else { return false }
            return !running.contains(app.bundle)
        }
        if recentIDs != lists.recent { recentIDs = lists.recent }
        if lastOpenedIDs != lists.lastOpened { lastOpenedIDs = lists.lastOpened }
        if starterIDs != lists.starters { starterIDs = lists.starters }
        if suggestedIDs != candidates { suggestedIDs = candidates }
    }

    func perform(_ action: AppAction, on id: String) {
        guard !busy, !modal, let app = apps[id], AppAction.available(for: app) == action else { return }
        if action == .privateWindow && !quickAccess() {
            notice = Notice(key: .accessRequired)
            return
        }
        launch(app, action: action)
    }

    private func launch(_ app: Installed, documents: [URL] = [], action: AppAction? = nil) {
        let request = Launch()
        let isDrop = !documents.isEmpty
        let countLaunch = preferences.rankByLaunches
        pendingLaunch = request
        let finish: @MainActor (Bool) -> Void = { [weak self] success in
            guard let self, !request.completed else { return }
            request.completed = true
            let current = self.pendingLaunch === request
            if current { self.pendingLaunch = nil }
            defer { if current { self.applyDeferredProfile() } }
            if success {
                self.recordSearchUse(app)
                self.dates.opened(app, at: request.started, count: countLaunch && self.preferences.rankByLaunches, now: Date())
                self.rebuildSections()
            }
            guard current, !self.modal else { return }
            if success {
                if !request.hidden { self.hide() }
                self.reset()
            } else {
                self.notice = Notice(key: action != nil ? .actionFailed : (isDrop ? .dropFailed : .launchFailed), context: app.name)
                if request.hidden { self.restoreAfterLaunchFailure() }
            }
        }
        if let action { runAction(action, app, finish) }
        else if isDrop { openDocuments(documents, app, finish) }
        else { open(app, finish) }
        // A synchronous validation error keeps the original query and window.
        // Do not wait for Launch Services to finish starting a slow application.
        if pendingLaunch === request {
            request.hidden = true
            hide()
        }
    }

    func dateLabel(_ id: String) -> String? {
        guard !searching, let app = apps[id] else { return nil }
        switch group {
        case Layout.home where preferences.rankByLaunches && launchCount(id) > 0:
            return t(.popularityCount, String(launchCount(id)))
        case Self.suggestions: return dates.lastUse(app).map { $0.formatted(dateStyle) }
        case Self.recent: return dates.added(app).map { $0.formatted(dateStyle) }
        default: return nil
        }
    }

    private var dateStyle: Date.FormatStyle {
        Date.FormatStyle().day().month(.abbreviated).year(.twoDigits).locale(Locale(identifier: strings.language.rawValue))
    }

    func openSection(_ id: String) {
        if id == Layout.rare || id == Self.recent { refreshIfNeeded() }
        if id == Layout.rare {
            if rareSection { go(group) }
            else {
                go(Self.suggestions)
                if suggestedIDs.isEmpty && manualCount > 0 { go(Layout.rare) }
            }
        } else { go(id) }
    }
    struct Notice {
        let key: Phrase
        var context = ""
    }
    @Published var notice: Notice?
    @Published var showingSettings = false
    @Published var pane: Phrase = .general
    @Published var shortcutEnabled = false
    @Published var trackpadStatus: TrackpadStatus = .off
    @Published var appsGestureStatus: AppsGesture.Status = .manual
    var checkAppsGesture: () -> Void = {}
    @Published var trackpadFeedback: Phrase?
    var retryTrackpad: () -> Void = {}
    var settingsParent: Phrase? {
        switch pane {
        case .viewOptions, .interactionOptions: return .design
        case .profileSettings: return .gridOptions
        case .dockApps, .trackpad, .calendarEvents: return .general
        default: return nil
        }
    }
    var settingsDetail: Bool { settingsParent != nil }
    @Published var preferences: Preferences {
        didSet {
            guard preferences != oldValue else { return }
            contentVersion &+= 1
            if oldValue.popupFolders != preferences.popupFolders { expandedFolder = nil }
            if !preferences.optionEditing && optionHeld { optionHeld = false }
            if oldValue.desktop.columns != preferences.desktop.columns || oldValue.desktop.rows != preferences.desktop.rows ||
                oldValue.elements.widgets != preferences.elements.widgets { rebuildGridProjection() }
            if preferences.windowMode != oldValue.windowMode && preferences.windowMode == .appsOnly && inBoards {
                go(Layout.home)
            }
            if preferences.hideHomeExtras != oldValue.hideHomeExtras {
                if preferences.hideHomeExtras {
                    homeState = nil
                    if group == Layout.home { boardCursor = nil; boardIssue = nil }
                    boardSearchChanged()
                } else {
                    loadHome()
                }
                page = min(page, pageCount - 1)
            } else if preferences.elements.groups != oldValue.elements.groups ||
                      preferences.elements.widgets != oldValue.elements.widgets {
                if atHome && !preferences.elements.groups { boardCursor = nil }
                boardSearchChanged()
                page = min(page, pageCount - 1)
            }
            if preferences.showBoards != oldValue.showBoards {
                if preferences.showBoards {
                    loadBoards()
                    go(Self.boards)
                } else {
                    cancelBoardEditor()
                    if group == Self.boards { go(Layout.home) }
                    boardState = nil
                    boardCursor = nil
                    boardIssue = nil
                    boardSearchChanged()
                }
            }
            if preferences.popularityDays != oldValue.popularityDays {
                updatePopularity()
                if atHome { page = 0; clearSelection() }
            }
            let periodsChanged = preferences.recentDays != oldValue.recentDays || preferences.rareDays != oldValue.rareDays
            if periodsChanged || preferences.showRecents != oldValue.showRecents {
                rebuildSections()
                if periodsChanged && !searching && (group == Self.recent || group == Self.suggestions) {
                    page = 0
                    clearSelection()
                }
            }
            if preferences.language != oldValue.language {
                strings = Strings(preferences.language)
                localizeCatalog(sorted)
                cachedFolders = nil
                rebuildSections()
                updateSearchResults()
                page = min(page, pageCount - 1)
                if searching { selection = grid.first }
                else if let selection { reveal(selection) }
            }
            if preferences.desktop.locked { clearSelection() }
            if oldValue.desktop.columns != preferences.desktop.columns || oldValue.desktop.rows != preferences.desktop.rows ||
                oldValue.popupFolders != preferences.popupFolders || oldValue.elements.widgets != preferences.elements.widgets {
                if let selection { reveal(selection) } else { page = min(page, pageCount - 1) }
            }
            preferencesChanged(oldValue, preferences)
        }
    }
    private(set) var strings: Strings
    var preferencesChanged: (Preferences, Preferences) -> Void = { _, _ in }
    var changeShortcut: (Bool) -> Void = { _ in }
    var modal: Bool { showingSettings || editing != nil || boardDraft != nil }

    func t(_ key: Phrase, _ value: String = "") -> String { strings.text(key, value) }

    @discardableResult
    func checkShortcut(_ key: KeyBinding, activate: Bool) -> Bool {
        recording = false
        if let reason = key.restriction ?? applyShortcut(key, activate) {
            keyIssue = KeyIssue(phrase: reason, key: key)
            return false
        }
        keyIssue = nil
        if notice?.key.isShortcutIssue == true { notice = nil }
        return true
    }

    func chooseKey(_ key: KeyBinding) {
        guard checkShortcut(key, activate: shortcutEnabled) else { return }
        preferences.desktop.hotkey = key
    }

    func resetPreferences() {
        if preferences.fullscreen { requestFullscreen(false) }
        if shortcutEnabled { changeShortcut(false) }
        preferences = Preferences()
        checkShortcut(preferences.desktop.hotkey, activate: false)
    }

    func showCalendarSettings() {
        guard !modal else { return }
        toggleSettings()
        pane = .calendarEvents
    }

    func toggleSettings() {
        guard editing == nil, boardDraft == nil else { return }
        optionHeld = false
        showingSettings.toggle()
        if let settingsParent { pane = settingsParent }
        recording = false
        keyIssue = nil
        if showingSettings && !shortcutEnabled {
            checkShortcut(preferences.desktop.hotkey, activate: false)
        }
        hovering = nil
    }

    @Published var hovering: Destination?
    @Published var offeringFavorites = false
    @Published var movingFavorite: String?
    private var searchResults = SearchIndex.Results()
    func keyboardMatch(for id: String?) -> SearchIndex.Alternate? {
        searchResults.correction(for: id)
    }
    private var previousPage = 0
    private var lastScan = Date.distantPast
    private let catalogCache: CatalogCache?
    var hide: () -> Void = {}

    init(store: Store, catalog: [Installed], preferences: Preferences = Preferences(),
         cache: CatalogCache? = nil, previewLayout: Layout? = nil, library: ProfileLibrary? = nil,
         open: @escaping Opener) {
        self.preferences = preferences
        strings = Strings(preferences.language)
        rootStore = store
        let book = library ?? (try? ProfileLibrary.read(from: store))
        profilesLocked = book == nil
        profiles = book ?? ProfileLibrary()
        self.store = ProfileLibrary.destination(book?.selected ?? LayoutProfile.primary, root: store)
        catalogCache = cache
        dates = AppDates(store: store)
        self.open = open
        if let previewLayout {
            // Do not reconcile or write layout/history using possibly stale apps.
            // Leave lastScan in the distant past for the first show to refresh.
            localizeCatalog(catalog)
            layout = previewLayout
            indexLayout(rebuildTree: true)
            rebuildSections()
        } else {
            load(catalog)
        }
        if !preferences.hideHomeExtras { loadHome() }
        if preferences.showBoards { loadBoards() }
        if profilesLocked { profileIssue = .profileError }
    }

    func applyProfile(_ target: Store, layout value: Layout, home: BoardBook?, boards: BoardBook?) {
        dismissCalendar.send()
        store = target
        layout = value
        homeState = home.map { BoardState($0, home: true) }
        boardState = boards.map { BoardState($0) }
        boardIssue = nil
        expandedFolder = nil
        optionHeld = false
        locked = false
        searchIndex = nil
        previous.removeAll()
        following.removeAll()
        indexLayout(rebuildTree: true)
        rebuildSections()
        reset()
        if preferences.showBoards && boardState == nil { loadBoards() }
    }

    var searchPrompt: Phrase {
        preferences.showBoards || (preferences.elements.groups && homeState?.sites.isEmpty == false) ? .boardSearch : .search
    }

    private(set) var searching = false
    var canArrange: Bool { !readOnly && !searching && !catalogView && !homeSorted }
    var section: String { group == Self.suggestions ? Layout.rare : (path(to: group).first ?? Layout.home) }

    // Only the validated layout is persisted. Reuse its presentation data across keystrokes,
    // mouse moves and page changes rather than traversing every folder for each visible icon.
    private(set) var contentVersion = 0
    private var allIDs: [String] = []
    private var visible: [String: [String]] = [:]
    private var parents: [String: String] = [:]
    private var cachedFolders: [String]?
    private var searchIndex: SearchIndex?
    // Per installed copy, in memory only. Manual Home order still records no launch history.
    private var searchUses: [String: Int] = [:]
    private var searchOrderDirty = false

    private func recordSearchUse(_ app: Installed) {
        guard apps[app.id]?.bundle == app.bundle else { return }
        // Start from the request's snapshot. A newer Spotlight scan may
        // already include this launch, so the estimate is a lower bound.
        let uses = max(app.useCount, searchUses[app.id] ?? 0)
        if uses < Int.max { searchUses[app.id] = uses + 1 }
        searchOrderDirty = true
    }

    private func searchFrequency(_ app: Installed) -> Int {
        max(app.useCount, searchUses[app.id] ?? 0, popularityCounts[app.bundle] ?? 0)
    }

    var folders: [String] {
        if let cachedFolders { return cachedFolders }
        let ids = layout.titles.keys.map { ($0, pathTitle($0)) }.sorted {
            let comparison = $0.1.localizedStandardCompare($1.1)
            return comparison == .orderedSame ? $0.0 < $1.0 : comparison == .orderedAscending
        }.map(\.0)
        cachedFolders = ids
        return ids
    }

    private func indexLayout(rebuildTree: Bool) {
        contentVersion &+= 1
        favoriteIDs = (layout.favorites ?? []).filter { apps[$0] != nil }
        lastNamedPage = layout.pages?.keys.max() ?? 0
        guard rebuildTree else { return }
        rankedHome = nil
        cachedFolders = nil
        parents.removeAll(keepingCapacity: true)
        parents.reserveCapacity(layout.identifiers.count + layout.titles.count)
        visible = layout.contents.mapValues { items in
            items.filter { apps[$0] != nil || layout.titles[$0] != nil || Layout.isGap($0) }
        }
        for (parent, children) in layout.contents {
            for id in children { parents[id] = parent }
        }
        counts = visible.mapValues { items in
            items.reduce(into: 0) { count, id in if !Layout.isGap(id) { count += 1 } }
        }
        rebuildGridProjection()
    }

    func parent(of id: String) -> String? { parents[id] }
    func path(to id: String) -> [String] {
        var path = [id]
        while let parent = parents[path.last!] { path.append(parent) }
        return path.reversed()
    }

    func canMove(_ item: String, to group: String) -> Bool {
        guard parents[item] != nil, layout.contents[group] != nil else { return false }
        if layout.titles[item] == nil { return true }
        var node: String? = group
        while let id = node {
            if item == id { return false }
            node = parents[id]
        }
        return true
    }

    func discardSearchCache() {
        searchIndex = nil
        cachedFolders = nil
    }

    var appIndex: SearchIndex {
        if let searchIndex {
            if searchOrderDirty {
                searchIndex.updateFrequency { apps[$0].map(searchFrequency) ?? 0 }
                searchOrderDirty = false
            }
            return searchIndex
        }
        let index = SearchIndex(sorted, aliases: layout.aliases ?? [:], frequency: searchFrequency)
        searchIndex = index
        searchOrderDirty = false
        return index
    }

    private func updateSearchResults() {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        searching = !term.isEmpty
        guard searching else { searchResults = SearchIndex.Results(); return }
        let homeSites = preferences.elements.groups ? homeState?.searchKeys : nil
        let sites = (homeSites ?? []) + (boardState?.searchKeys ?? [])
        searchResults = appIndex.results(for: term, folders: folders, label: label, websites: sites)
    }

    func boardSearchChanged() {
        contentVersion &+= 1
        guard searching else { return }
        updateSearchResults()
        page = min(page, pageCount - 1)
        if selection.map({ !grid.contains($0) }) ?? true { selection = grid.first }
    }

    var items: [String] {
        if searching { return searchResults.ids }
        if group == Layout.home { return homeProjection?.items ?? homeOrder }
        if group == Self.all { return allIDs }
        if group == Self.recent { return recentIDs }
        if group == Self.suggestions { return suggestedIDs }
        return children(group)
    }
    var pageCount: Int {
        let visible = preferences.elements
        let last = atHome ? max(maxNamedPage, visible.widgets ? homeState?.lastWidgetsPage ?? 0 : 0,
                                visible.groups ? homeState?.lastGroupsPage ?? 0 : 0) : 0
        return max(1 + last, (items.count + pageSize - 1) / pageSize)
    }
    var grid: [String] { Array(items.dropFirst(page * pageSize).prefix(pageSize)) }

    // The editor stores an absolute row. The visible page uses local indices,
    // just like the cells, so a caption never consumes a slot or changes paging.
    var dividerRows: Range<Int> {
        let start = page * rows
        let count = min(pageSize, max(0, items.count - page * pageSize))
        return start..<(start + (count + columns - 1) / columns)
    }

    var pageDividers: [Int: String] {
        guard !searching, !catalogView, !homeSorted, let titles = layout.rowTitles?[group] else { return [:] }
        let visible = dividerRows
        var result: [Int: String] = [:]
        for row in visible { result[row - visible.lowerBound] = titles[row] }
        return result
    }

    func editDivider(above localRow: Int? = nil) {
        guard canArrange, !modal else { return }
        let visible = dividerRows
        let row: Int
        if let localRow {
            guard (0..<visible.count).contains(localRow) else { return }
            row = visible.lowerBound + localRow
        } else if let free = visible.first(where: { layout.rowTitles?[group]?[$0] == nil }) {
            row = free
        } else if let first = visible.first {
            row = first
        } else { return }
        begin(.divider(group: group, row: row))
    }

    func removeDivider(_ row: Int) {
        guard canArrange, dividerRows.contains(row), layout.rowTitles?[group]?[row] != nil,
              !modal || editing == .divider(group: group, row: row) else { return }
        if commit({ try $0.setDivider(nil, in: group, above: row) }) { cancel() }
    }

    func children(_ id: String) -> [String] {
        visible[id] ?? []
    }

    func label(_ id: String) -> String {
        apps[id]?.name ?? website(id)?.site.name ?? layout.title(id, strings: strings)
    }
    func pathTitle(_ id: String) -> String {
        if let match = website(id) {
            let name = match.homePage.map { layout.pages?[$0] ?? t(.page, String($0 + 1)) } ?? boardTitle(match.page)
            return name + "  ›  " + match.site.name
        }
        return path(to: id).map(label).joined(separator: "  ›  ")
    }

    private func localizeCatalog(_ catalog: [Installed]) {
        setCatalog(Catalog.localized(catalog, for: strings.language))
    }

    @discardableResult
    private func setCatalog(_ localized: [Installed]) -> Bool {
        // Usage metadata can change without invalidating the folded text keys.
        let changed = !sorted.elementsEqual(localized, by: { $0.hasSameSearchKeys(as: $1) })
        if changed || group == Self.recent || group == Self.suggestions {
            objectWillChange.send()
            contentVersion &+= 1
        }
        let updated = Dictionary(uniqueKeysWithValues: localized.lazy.map { ($0.id, $0) })
        if changed {
            allIDs = localized.map(\.id)
            searchIndex = nil
            searchUses = searchUses.filter { apps[$0.key]?.bundle == updated[$0.key]?.bundle }
        }
        sorted = localized
        apps = updated
        return changed
    }

    func load(_ catalog: [Installed]) {
        scanTask?.cancel()
        scanTask = nil
        applyCatalog(Catalog.localized(catalog, for: strings.language), preservingContext: false, reloadLayout: true)
    }

    private func applyCatalog(_ localized: [Installed], preservingContext: Bool, reloadLayout: Bool) {
        let before = layout
        var previousSelection = selection
        // The preview already loaded and validated the layout. With identical
        // membership even its first verification can skip a second disk read.
        let firstScan = lastScan == .distantPast
        let needsLayout = reloadLayout || locked || localized.count != apps.count ||
            localized.contains { apps[$0.id]?.bundle != $0.bundle }
        lastScan = Date()
        if !needsLayout && localized == sorted {
            if firstScan { dates.observe(sorted, now: lastScan) }
            rebuildSections()
        } else {
            let frequencyChanged = !sorted.elementsEqual(localized, by: { $0.useCount == $1.useCount })
            if frequencyChanged { searchOrderDirty = true }
            let searchChanged = setCatalog(localized)
            if needsLayout {
                do {
                    // Read the latest layout here, after the scan. Edits made while scanning win.
                    layout = try store.load(sorted)
                    if before.aliases != layout.aliases { searchIndex = nil }
                    if !preservingContext || locked { notice = nil }
                    locked = false
                } catch {
                    // Search and launch stay available when the layout cannot be written.
                    layout = .initial(sorted)
                    locked = true
                    notice = Notice(key: .locked)
                }
                indexLayout(rebuildTree: true)
                if before != layout { previous = []; following = [] }
            }
            dates.observe(sorted, now: lastScan)
            rebuildSections()
            // A fast first query can precede the scan of the cached catalog.
            // Refresh the default choice, but never move a user's selection.
            let rerank = frequencyChanged && (firstScan || !searchChanged) && searching && page == 0 &&
                previousSelection == searchResults.ids.first && marked.isEmpty && !modal
            if searchChanged || needsLayout || rerank {
                let oldIDs = searchResults.ids
                updateSearchResults()
                if rerank && searchResults.ids != oldIDs {
                    objectWillChange.send()
                    contentVersion &+= 1
                    previousSelection = searchResults.ids.first
                    selection = previousSelection
                }
            }
            if searchChanged && !locked { catalogCache?.save(sorted) }
        }
        if !catalogView && layout.contents[group] == nil { group = Layout.home }
        if page >= pageCount { page = pageCount - 1 }
        guard preservingContext else { clearSelection(); return }
        if !marked.isEmpty {
            let remaining = marked.intersection(items)
            if remaining != marked { marked = remaining }
        }
        if let previousSelection, items.contains(previousSelection) {
            if !grid.contains(previousSelection) { reveal(previousSelection) }
        } else if previousSelection != nil || searching {
            selection = searching ? grid.first : nil
        }
    }

    var rescan: @Sendable () -> [Installed] = { Catalog.scan() }
    private(set) var scanTask: Task<Void, Never>?
    private var reloadRequested = false

    func refreshIfNeeded(now: Date = Date(), afterPresentation: Bool = false) {
        if now.timeIntervalSince(lastScan) > 60 { refresh(manual: false, afterPresentation: afterPresentation) }
    }

    func refresh(manual: Bool = true, afterPresentation: Bool = false) {
        if scanTask != nil {
            if manual { reloadRequested = true }
            return
        }
        reloadRequested = manual
        let language = strings.language
        let scan = rescan
        scanTask = Task { [weak self] in
            // Metadata queries share services with icon lookup. Give the first
            // frames priority after idle, even when animations are turned off.
            if afterPresentation && self?.reloadRequested == false {
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            }
            guard !Task.isCancelled, self != nil else { return }
            let priority: TaskPriority = self?.reloadRequested == true ? .userInitiated : .utility
            let (catalog, localized) = await Task.detached(priority: priority) {
                let catalog = scan()
                return (catalog, Catalog.localized(catalog, for: language))
            }.value
            guard let self, !Task.isCancelled else { return }
            self.scanTask = nil
            let current = self.strings.language
            let result = current == language ? localized : Catalog.localized(catalog, for: current)
            self.applyCatalog(result, preservingContext: true, reloadLayout: self.reloadRequested)
        }
    }

    // A jump back to the start page must not animate like a manual page turn.
    // If we're already there, only the scroll position or a pending transition
    // might need resetting. Do not invalidate the entire grid in that case.
    @Published private(set) var presentation = 0
    let resetViewport = PassthroughSubject<Void, Never>()
    let dismissCalendar = PassthroughSubject<Void, Never>()
    // The popover can be the key window while the launcher is still active.
    var presentingCalendar = false

    /// Only a short, interrupted browsing session may resume. Never keep
    /// search text, selections for a move, or a dispatched launch alive.
    func rememberDismissal(at now: ContinuousClock.Instant = .now) {
        if optionHeld { optionHeld = false }
        hiddenAt = preferences.resumeSeconds > 0 && !busy && !modal && query.isEmpty && marked.isEmpty ? now : nil
    }

    func reopen(at now: ContinuousClock.Instant = .now) {
        defer { hiddenAt = nil }
        guard let since = hiddenAt, preferences.resumeSeconds > 0, now >= since,
              since.duration(to: now) <= .seconds(preferences.resumeSeconds), !busy,
              query.isEmpty, marked.isEmpty,
              catalogView || layout.contents[group] != nil else {
            reset(checkForUpdates: true)
            return
        }
        refreshIfNeeded(afterPresentation: true)
    }

    func reset(checkForUpdates: Bool = false) {
        hiddenAt = nil
        if optionHeld { optionHeld = false }
        pendingLaunch = nil
        let start = preferences.windowMode == .appsOnly ? nil : boardState?.book.start
        let target = start == nil ? Layout.home : Self.boards
        let samePage = group == target && page == 0 && query.isEmpty &&
            (start == nil || start == currentBoard?.id)
        let version = contentVersion
        cancel()
        go(target)
        if let start, currentBoard?.id != start { selectBoard(start) }
        if samePage && version == contentVersion {
            resetViewport.send()
        } else {
            presentation &+= 1
        }
        if checkForUpdates { refreshIfNeeded(afterPresentation: true) }
    }

    func go(_ destination: String) {
        enter(destination, preserveForwardPath: false)
    }

    private func enter(_ destination: String, preserveForwardPath: Bool) {
        guard [Self.all, Self.recent, Self.suggestions].contains(destination) ||
              (destination == Self.boards && preferences.showBoards) || layout.contents[destination] != nil else { return }
        if !preserveForwardPath { forwardFolders.removeAll(keepingCapacity: true) }
        if boardCursor != nil { boardCursor = nil }
        if boardIssue != nil { boardIssue = nil }
        if !marked.isEmpty { marked = [] }
        if !query.isEmpty { query = "" }
        if destination == Layout.home && preferences.rankByLaunches { updatePopularity() }
        if destination == Self.suggestions || destination == Self.recent { rebuildSections() }
        if group != destination {
            if expandedFolder != nil { expandedFolder = nil }
            group = destination
        }
        if page != 0 { page = 0 }
        selection = nil
        if hovering != nil { hovering = nil }
        if !locked && notice != nil { notice = nil }
    }

    func showPage(_ number: Int) {
        if onBoard { showBoard(number); return }
        guard (0..<pageCount).contains(number) else { return }
        if page != number { page = number; boardCursor = nil; boardIssue = nil }
        selection = nil
    }

    // Browser buttons must never dismiss the launcher or interrupt an editor.
    @discardableResult
    func navigateFolder(forward: Bool) -> Bool {
        guard !modal, !busy, query.isEmpty, !catalogView else { return false }
        if forward {
            guard let visit = forwardFolders.last else { return false }
            guard layout.titles[visit.id] != nil, parent(of: visit.id) == group else {
                forwardFolders.removeAll()
                return false
            }
            forwardFolders.removeLast()
            enter(visit.id, preserveForwardPath: true)
            if let item = visit.selection, items.contains(item) { reveal(item) }
            else { showPage(min(visit.page, pageCount - 1)) }
        } else {
            guard let parent = parent(of: group) else { return false }
            let child = group
            forwardFolders.append(FolderVisit(id: child, page: page, selection: selection))
            enter(parent, preserveForwardPath: true)
            reveal(child)
        }
        return true
    }

    func back() {
        if showingSettings { toggleSettings() }
        else if boardDraft != nil { cancelBoardEditor() }
        else if editing != nil { cancel() }
        else if !marked.isEmpty { clearSelection() }
        else if !query.isEmpty { query = "" }
        else if parent(of: group) != nil { navigateFolder(forward: false) }
        else if group != Layout.home { go(Layout.home) }
        else { hide() }
    }

    func navigate(_ by: Int) {
        if onBoard {
            boardCursor = currentBoard?.nextShortcut(boardCursor, by: by, columns: columns)
            return
        }
        let list = items
        if preferences.elements.groups, let pageContent = homePage, pageContent.hasHomeGroups, let first = pageContent.shortcuts.first {
            if let active = boardCursor {
                let next = pageContent.nextShortcut(active, by: by, columns: columns)
                if next != active || by < 0 {
                    boardCursor = next
                    return
                }
                let column = by == columns ? pageContent.lastRow(columns: columns).firstIndex { $0.id == active } ?? 0 : 0
                let visible = grid
                guard let entry = visible.indices.contains(column) && !Layout.isGap(visible[column])
                    ? visible[column] : visible.first(where: { !Layout.isGap($0) }) else { return }
                boardCursor = nil
                selection = entry
                return
            }
            if selection == nil {
                boardCursor = first.id
                return
            }
            if by < 0, let selected = selection, let index = grid.firstIndex(of: selected),
               index + by < 0 || grid[..<index].allSatisfy(Layout.isGap) {
                selection = nil
                let row = pageContent.lastRow(columns: columns)
                let column = by == -columns ? index % columns : row.count - 1
                boardCursor = row[min(column, row.count - 1)].id
                return
            }
        }
        guard !list.isEmpty else { return }
        let index = selection.flatMap { list.firstIndex(of: $0) }
        var next = max(0, min(list.count - 1, index.map { $0 + by } ?? page * pageSize))
        let step = index == nil || by >= 0 ? 1 : -1
        while list.indices.contains(next), Layout.isGap(list[next]) { next += step }
        guard list.indices.contains(next) else { return }
        if page != next / pageSize { page = next / pageSize; boardIssue = nil; boardCursor = nil }
        selection = list[next]
    }

    private func reveal(_ item: String) {
        guard let index = items.firstIndex(of: item) else { selection = nil; return }
        page = index / pageSize
        selection = item
    }

    func activate(_ item: String?) {
        if item == nil, onBoard || (atHome && boardCursor != nil) {
            if let id = boardCursor { activateShortcut(id) }
            return
        }
        guard let id = item ?? grid.first(where: { !Layout.isGap($0) }), !busy, !modal else { return }
        if let site = website(id)?.site { visit(site); return }
        if layout.titles[id] != nil { go(id); return }
        guard let app = apps[id] else { return }
        launch(app)
    }

    @discardableResult
    func commit(record: Bool = true, _ edit: (inout Layout) throws -> Void) -> Bool {
        guard !readOnly else { return false }
        do {
            var next = layout
            try edit(&next)
            if next != layout {
                try store.save(next)
                if record { remember(.grid(layout)) }
            }
            if !marked.isEmpty { marked = [] }
            let treeChanged = next.contents != layout.contents || next.titles != layout.titles ||
                next.customUtilitiesTitle != layout.customUtilitiesTitle
            let aliasesChanged = next.aliases != layout.aliases
            let widgetsChanged = next.gridWidgets != layout.gridWidgets || next.rowTitles?[Layout.home] != layout.rowTitles?[Layout.home]
            if aliasesChanged { searchIndex = nil }
            layout = next
            indexLayout(rebuildTree: treeChanged)
            if widgetsChanged && !treeChanged { rebuildGridProjection() }
            rebuildSections()
            if treeChanged || aliasesChanged { updateSearchResults() }
            if !catalogView && next.contents[group] == nil { group = Layout.home }
            notice = nil
            selection = nil
            page = min(page, pageCount - 1)
            return true
        } catch {
            notice = Notice(key: (error as? Issue)?.key ?? .saveFailed)
            return false
        }
    }

    func createFolder() {
        guard !onBoard else { return }
        begin(.create(parent: canArrange ? group : Layout.home, items: orderedSelection))
    }

    func selectIcon(_ artwork: FolderArtwork? = nil, symbol: String = "") {
        guard !readOnly, let editing, importingPicture == nil else { return }
        switch editing {
        case .create, .rename: break
        default: return
        }
        decoration = FolderStyle(color: decoration.color, symbol: artwork == nil ? String(symbol.suffix(1)) : "",
                                 artwork: artwork)
        if let key = notice?.key, [.invalidPicture, .largePicture, .largeLayout].contains(key) { notice = nil }
    }

    func importPicture(_ url: URL) {
        guard !readOnly, let editing, importingPicture == nil else { return }
        switch editing {
        case .create, .rename: break
        default: return
        }
        notice = nil
        let decode = Task.detached(priority: .userInitiated) { try FolderPicture(file: url) }
        importingPicture = Task { [weak self] in
            let result = await decode.result
            guard let self, !Task.isCancelled, self.editing == editing else { return }
            self.importingPicture = nil
            switch result {
            case .success(let image): self.selectIcon(.picture(image))
            case .failure(let error): self.notice = Notice(key: (error as? Issue)?.key ?? .invalidPicture)
            }
        }
    }

    private func stopPictureImport() {
        guard let importingPicture else { return }
        importingPicture.cancel()
        self.importingPicture = nil
    }

    func begin(_ action: FolderAction) {
        guard !readOnly, !showingSettings else { return }
        if case .divider(let parent, let row) = action {
            guard canArrange, !modal, parent == group, dividerRows.contains(row) else { return }
        }
        stopPictureImport()
        notice = nil
        editing = action
        decoration = FolderStyle()
        switch action {
        case .aliases(let id): draft = layout.aliases?[id]?.joined(separator: ", ") ?? ""
        case .tileNote(let id, _): draft = layout.gridWidgets?.first(where: { $0.id == id })?.note ?? ""
        case .create: draft = ""
        case .rename(let id), .dissolve(let id):
            draft = label(id)
            decoration = layout.styles?[id] ?? FolderStyle()
        case .namePage(let number): draft = layout.pages?[number] ?? ""
        case .divider(let parent, let row):
            dividerRow = row
            draft = layout.rowTitles?[parent]?[row] ?? ""
        }
    }

    func cancel() {
        stopPictureImport()
        if editing != nil { editing = nil }
        if !draft.isEmpty { draft = "" }
        if !locked && notice != nil { notice = nil }
    }

    func submit() {
        guard let action = editing, importingPicture == nil else { return }
        let name = draft
        var newID: String?
        let saved = commit { next in
            switch action {
            case .aliases(let id): try next.setAliases(name, for: id)
            case .tileNote(let id, let inserting):
                guard name.count <= 280 else { throw Issue(.tileNoteLimit) }
                if let tile = inserting {
                    guard tile.kind == .note, tile.id == id, atHome, preferences.elements.widgets,
                          homeProjection?.fits(tile) != false else { throw Issue(.layoutChanged) }
                    next.gridWidgets = (next.gridWidgets ?? []) + [tile]
                }
                guard let index = next.gridWidgets?.firstIndex(where: { $0.id == id && $0.kind == .note })
                else { throw Issue(.layoutChanged) }
                next.gridWidgets?[index].note = name
            case .create(let parent, let items):
                let id = try next.create(name, in: parent, items: items)
                try next.decorate(id, decoration)
                newID = id
            case .namePage(let number): try next.namePage(number, name)
            case .divider(let parent, let row):
                guard canArrange, parent == group, dividerRows.contains(row), dividerRows.contains(dividerRow)
                else { throw Issue(.badLayout) }
                try next.setDivider(name, in: parent, above: dividerRow, replacing: row)
            case .rename(let id):
                if name != label(id) { try next.rename(id, to: name) }
                try next.decorate(id, decoration)
            case .dissolve(let id): try next.dissolve(id)
            }
        }
        if saved {
            cancel()
            if case .namePage(let number) = action {
                go(Layout.home)
                showPage(number)
            }
            if let newID, let parent = parent(of: newID) {
                go(parent)
                reveal(newID)
            }
        }
    }

    func move(_ item: String, into folder: String, at position: Layout.Position = .last) {
        let ids = batch(item)
        guard commit({ try $0.moveBatch(ids, to: folder, at: position) }) else { return }
        if !searching && group == folder { reveal(item) }
    }

    func selectAndShift(_ id: String, by distance: Int) {
        selection = id
        shift(distance)
    }

    func selectForEditing(_ id: String) {
        guard editingLayout, !Layout.isGap(id), grid.contains(id) else { return }
        clearSelection()
        selection = id
    }

    func shift(_ distance: Int) {
        let order = atHome ? homeOrder : items
        guard canArrange, let id = selection, let index = order.firstIndex(of: id),
              order.indices.contains(index + distance) else { return }
        let adjacent = order[index + distance]
        move(id, into: group, at: distance > 0 ? .after(adjacent) : .before(adjacent))
    }

    func drop(_ item: String, on target: Destination) {
        hovering = nil
        guard !readOnly, !modal, parent(of: item) != nil else { return }
        let ids = batch(item)
        switch target {
        case .favorites:
            addFavorites(ids)
        case .moveFavorite(let anchor, let after):
            guard showsQuickStrip, item != anchor, favoriteIDs.contains(item), favoriteIDs.contains(anchor) else { return }
            updateFavorites { $0.moveFavorite(item, relativeTo: anchor, after: after) }
        case .removeFavorite:
            // Unlike a toggle, dropping a stale reference cannot re-pin it.
            guard showsQuickStrip, favoriteIDs.contains(item) else { return }
            updateFavorites { $0.pin(item) }
        case .slot(let slot):
            guard canArrange else { return }
            var destination = slot
            if atHome, let projection = homeProjection {
                guard let index = projection.originalIndex(slot) else { return }
                destination = index
            }
            if commit({ try $0.place(ids, in: group, at: destination, visible: atHome ? homeOrder : items) }) { reveal(item) }
        case .homeGroup(let id):
            guard atHome, let app = apps[item] else { return }
            addHomeShortcut(app, group: id)
        case .group(let folder):
            guard parent(of: item) != folder else { return }
            move(item, into: folder, at: .first)
        case .center(let other):
            guard !ids.contains(other) else { return }
            if layout.titles[other] != nil {
                move(item, into: other)
            } else if canArrange && layout.titles[item] != nil {
                move(item, into: group, at: .before(other))
            } else if canArrange && apps[item] != nil && apps[other] != nil {
                begin(.create(parent: group, items: [other] + ids))
            }
        case .before(let other), .after(let other):
            guard canArrange, !ids.contains(other) else { return }
            move(item, into: group, at: target == .before(other) ? .before(other) : .after(other))
        case .page(let number), .pageArrow(let number):
            guard canArrange, (0..<pageCount).contains(number), number != page else { return }
            let remaining = (atHome ? homeOrder : items).filter { !ids.contains($0) }
            let start = number * pageSize
            let projection = atHome ? homeProjection : nil
            guard let slot = (start..<(start + pageSize)).first(where: { projection?.occupied.contains($0) != true }) else { return }
            let target = projection?.originalIndex(slot) ?? slot
            if !remaining.indices.contains(target) || (items.indices.contains(slot) && Layout.isGap(items[slot])) {
                drop(item, on: .slot(slot))
            } else {
                move(item, into: group, at: .before(remaining[target]))
            }
        }
    }
}


extension Session {
    func batch(_ id: String) -> [String] {
        marked.contains(id) ? orderedSelection : [id]
    }

    func clearSelection() {
        if !marked.isEmpty { marked = [] }
        if boardCursor != nil { boardCursor = nil }
        selection = nil
    }

    func mark(_ id: String, range: Bool = false) {
        guard !readOnly, !modal, !Layout.isGap(id), website(id) == nil else { return }
        if boardCursor != nil { boardCursor = nil }
        let current = items
        guard let end = current.firstIndex(of: id) else { return }
        if range, let selection, let start = current.firstIndex(of: selection) {
            marked.formUnion(current[min(start, end)...max(start, end)].filter { !Layout.isGap($0) && website($0) == nil })
        } else if !marked.insert(id).inserted {
            marked.remove(id)
        }
        selection = marked.contains(id) ? id : orderedSelection.last
    }

    func locate(_ id: String) {
        if let match = website(id) {
            if let number = match.homePage { go(Layout.home); showPage(number) }
            else { go(Self.boards); selectBoard(match.page) }
            boardCursor = match.item
            return
        }
        guard let parent = parent(of: id) else { return }
        go(parent)
        reveal(id)
    }

    @discardableResult
    func pin(_ id: String) -> Bool { commit { $0.pin(id) } }

    func canAddFavorites(_ ids: [String]) -> Bool {
        !readOnly && !modal && !onBoard && !ids.isEmpty &&
        ids.allSatisfy { apps[$0] != nil && layout.identifiers[$0] != nil } &&
        ids.contains { !favoriteIDs.contains($0) }
    }

    @discardableResult
    func addFavorites(_ ids: [String]) -> Bool {
        guard canAddFavorites(ids) else { return false }
        return updateFavorites { $0.addFavorites(ids) }
    }

    @discardableResult
    private func updateFavorites(_ edit: (inout Layout) -> Void) -> Bool {
        let current = selection
        guard commit(edit) else { return false }
        if let current, items.contains(current) { selection = current }
        return true
    }

    // Only pin apps already recognized by the catalog. No scans or launches on drop.
    @discardableResult
    func addFavoriteApplications(_ urls: [URL]) -> Bool {
        guard !readOnly, !modal, !onBoard, !urls.isEmpty,
              urls.allSatisfy({ $0.isFileURL && $0.pathExtension.lowercased() == "app" })
        else { return false }
        let ids = urls.map { "app:" + $0.standardizedFileURL.resolvingSymlinksInPath().path }
        return addFavorites(ids)
    }
    func insertSpace(before id: String) { _ = commit { $0.insertSpace(before: id) } }
    func removeSpace(_ id: String) { _ = commit { $0.removeSpace(id) } }
    func pack() { _ = commit { $0.pack(group) } }
    func removePageTitle() { _ = commit { try $0.namePage(page, nil) } }

    func history(redo: Bool) {
        if onBoard { boardHistory(redo: redo); return }
        guard !modal, !readOnly, let index = availableEdit(in: redo ? following : previous) else { return }
        let next = redo ? following[index] : previous[index]
        let original: Edit
        switch next {
        case .grid(let value):
            original = .grid(layout)
            guard commit(record: false, { $0 = value }) else { return }
        case .home(let book, let number):
            guard let homeState else { return }
            original = .home(homeState.book, number)
            do { try store.saveBoards(book, home: true) }
            catch { notice = Notice(key: .saveFailed); return }
            applyHome(book)
            go(Layout.home)
            showPage(min(number, pageCount - 1))
        }
        if redo { following.remove(at: index); previous.append(original) }
        else { previous.remove(at: index); following.append(original) }
    }

    @discardableResult
    func restore(_ data: Data) -> Bool {
        guard !readOnly else { return false }
        do {
            var restored = try Layout.restoring(data, apps: sorted)
            // A layout import can reposition a note that is still on this Mac.
            // Do not replace its text with data from the import.
            let notes = Dictionary(uniqueKeysWithValues: (layout.gridWidgets ?? [])
                .filter { $0.kind == .note }.map { ($0.id, $0.note) })
            restored.gridWidgets = restored.gridWidgets?.map { item in
                var tile = item
                if tile.kind == .note { tile.note = notes[tile.id] ?? "" }
                return tile
            }
            guard commit({ $0 = restored }) else { return false }
            go(Layout.home)
            return true
        } catch {
            notice = Notice(key: .badBackup)
            return false
        }
    }

    func documents(_ urls: [URL], to id: String) -> Bool {
        guard !modal, !busy, let app = apps[id], !urls.isEmpty,
              urls.allSatisfy({ $0.isFileURL && $0.pathExtension.lowercased() != "app" })
        else { return false }
        launch(app, documents: urls)
        return true
    }
}

import Foundation
import Combine

enum Destination: Hashable {
    case before(String), after(String), center(String), group(String), page(Int), pageArrow(Int), slot(Int)
}

enum FolderAction: Equatable {
    case create(parent: String, items: [String])
    case rename(String)
    case dissolve(String)
    case namePage(Int)
}

@MainActor
final class Session: ObservableObject {
    static let all = "all"
    static let recent = "recent"
    var columns: Int { preferences.desktop.columns }
    var rows: Int { preferences.desktop.rows }
    var pageSize: Int { columns * rows }
    var readOnly: Bool { locked || preferences.desktop.locked }
    var atHome: Bool { !searching && group == Layout.home }
    var catalogView: Bool { group == Self.all || group == Self.recent }
    var favoriteIDs: [String] { (layout.favorites ?? []).filter { apps[$0] != nil } }
    var maxNamedPage: Int { atHome ? (layout.pages?.keys.max() ?? 0) : 0 }
    func pageTitle(_ number: Int) -> String {
        if atHome, let name = layout.pages?[number] { return name }
        return t(.page, String(number + 1))
    }
    typealias Opener = (Installed, @escaping @MainActor (Bool) -> Void) -> Void
    let store: Store
    let open: Opener
    @Published private(set) var layout = Layout()
    @Published private(set) var apps: [String: Installed] = [:]
    @Published private(set) var sorted: [Installed] = []
    @Published private(set) var locked = false
    @Published private(set) var busy = false
    @Published private(set) var group = Layout.home
    @Published private(set) var page = 0
    @Published private(set) var selection: String?
    @Published var focusRequest = 0
    @Published var query = "" {
        didSet {
            guard query != oldValue else { return }
            marked = []
            if oldValue.isEmpty { previousPage = page }
            updateSearchResults()
            page = query.isEmpty ? min(previousPage, pageCount - 1) : 0
            selection = searching ? grid.first : nil
        }
    }
    @Published var editing: FolderAction?
    @Published var draft = ""
    @Published var decoration = FolderStyle()
    @Published private(set) var marked: Set<String> = []
    @Published private var previous: [Layout] = []
    @Published private var following: [Layout] = []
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
    var canUndo: Bool { !readOnly && !previous.isEmpty }
    var canRedo: Bool { !readOnly && !following.isEmpty }
    var orderedSelection: [String] { items.filter(marked.contains) }
    var shortcutName: String { preferences.desktop.hotkey.display(strings) }
    var recentIDs: [String] {
        let since = Date().addingTimeInterval(-30 * 24 * 3600)
        return sorted.filter { ($0.added ?? .distantPast) >= since }
            .sorted { ($0.added ?? .distantPast) > ($1.added ?? .distantPast) }.map(\.id)
    }
    struct Notice {
        let key: Phrase
        var context = ""
    }
    @Published var notice: Notice?
    @Published var showingSettings = false
    @Published var pane: Phrase = .general
    @Published var shortcutEnabled = false
    @Published var preferences: Preferences {
        didSet {
            guard preferences != oldValue else { return }
            if preferences.language != oldValue.language {
                strings = Strings(preferences.language)
                localizeCatalog(sorted)
                updateSearchResults()
                page = min(page, pageCount - 1)
                if searching { selection = grid.first }
                else if let selection { reveal(selection) }
            }
            if preferences.desktop.locked { clearSelection() }
            if oldValue.desktop.columns != columns || oldValue.desktop.rows != rows {
                if let selection { reveal(selection) } else { page = min(page, pageCount - 1) }
            }
            preferencesChanged(oldValue, preferences)
        }
    }
    private(set) var strings: Strings
    var preferencesChanged: (Preferences, Preferences) -> Void = { _, _ in }
    var changeShortcut: (Bool) -> Void = { _ in }
    var modal: Bool { showingSettings || editing != nil }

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

    func toggleSettings() {
        guard editing == nil else { return }
        showingSettings.toggle()
        recording = false
        keyIssue = nil
        if showingSettings && !shortcutEnabled {
            checkShortcut(preferences.desktop.hotkey, activate: false)
        }
        hovering = nil
    }

    @Published var hovering: Destination?
    private var searchResults: [String] = []
    private var previousPage = 0
    private var lastScan = Date.distantPast
    var hide: () -> Void = {}

    init(store: Store, catalog: [Installed], preferences: Preferences = Preferences(), open: @escaping Opener) {
        self.preferences = preferences
        strings = Strings(preferences.language)
        self.store = store
        self.open = open
        load(catalog)
    }

    var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var canArrange: Bool { !readOnly && !searching && !catalogView }
    var section: String { layout.path(to: group).first ?? Layout.home }
    var folders: [String] {
        layout.titles.keys.sorted { pathTitle($0).localizedStandardCompare(pathTitle($1)) == .orderedAscending }
    }
    // Resolve once per query or catalog/layout edit. The grid and its menus ask for items repeatedly.
    private func updateSearchResults() {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { searchResults = []; return }
        let english = term.replacingOccurrences(of: "colour", with: "color", options: .caseInsensitive)
        var exact: [String] = [], prefix: [String] = [], partial: [String] = []
        func add(_ id: String, name: String, alias: String = "", alternatives: [String] = []) {
            if name.localizedCaseInsensitiveCompare(term) == .orderedSame ||
                alias.localizedCaseInsensitiveCompare(english) == .orderedSame ||
                alternatives.contains(where: { $0.localizedCaseInsensitiveCompare(term) == .orderedSame }) {
                exact.append(id)
            } else if name.range(of: term, options: [.anchored, .caseInsensitive]) != nil ||
                        alias.range(of: english, options: [.anchored, .caseInsensitive]) != nil {
                prefix.append(id)
            } else {
                partial.append(id)
            }
        }
        for item in sorted where item.matches(term, english: english) {
            add(item.id, name: item.name, alias: item.englishName, alternatives: Array(item.names.values))
        }
        for id in folders where label(id).localizedStandardContains(term) {
            add(id, name: label(id))
        }
        searchResults = exact + prefix + partial
    }

    var items: [String] {
        if searching { return searchResults }
        if group == Self.all { return sorted.map(\.id) }
        if group == Self.recent { return recentIDs }
        return children(group)
    }
    var pageCount: Int { max(1 + maxNamedPage, (items.count + pageSize - 1) / pageSize) }
    var grid: [String] { Array(items.dropFirst(page * pageSize).prefix(pageSize)) }

    func children(_ id: String) -> [String] {
        layout.contents[id, default: []].filter { apps[$0] != nil || layout.titles[$0] != nil || Layout.isGap($0) }
    }

    func label(_ id: String) -> String { apps[id]?.name ?? layout.title(id, strings: strings) }
    func pathTitle(_ id: String) -> String { layout.path(to: id).map(label).joined(separator: "  ›  ") }

    private func localizeCatalog(_ catalog: [Installed]) {
        sorted = Catalog.localized(catalog, for: strings.language)
        apps = Dictionary(uniqueKeysWithValues: sorted.map { ($0.id, $0) })
    }

    func load(_ catalog: [Installed]) {
        let before = layout
        localizeCatalog(catalog)
        lastScan = Date()
        do {
            layout = try store.load(sorted)
            locked = false
            notice = nil
        } catch {
            // Search and launch stay available when the layout cannot be written.
            layout = .initial(sorted)
            locked = true
            notice = Notice(key: .locked)
        }
        updateSearchResults()
        if before != layout { previous = []; following = [] }
        marked = []
        if !catalogView && layout.contents[group] == nil { group = Layout.home }
        page = min(page, pageCount - 1)
        selection = nil
    }

    var rescan: () -> [Installed] = { Catalog.scan() }
    func refresh() { load(rescan()) }

    func reset(checkForUpdates: Bool = false) {
        cancel()
        go(Layout.home)
        if checkForUpdates && Date().timeIntervalSince(lastScan) > 60 { refresh() }
    }

    func go(_ destination: String) {
        guard destination == Self.all || destination == Self.recent || layout.contents[destination] != nil else { return }
        marked = []
        query = ""
        group = destination
        page = 0
        selection = nil
        hovering = nil
        if !locked { notice = nil }
    }

    func showPage(_ number: Int) {
        guard (0..<pageCount).contains(number) else { return }
        page = number
        selection = nil
    }

    func back() {
        if showingSettings { toggleSettings() }
        else if editing != nil { cancel() }
        else if !marked.isEmpty { clearSelection() }
        else if !query.isEmpty { query = "" }
        else if let parent = layout.parent(of: group) {
            let child = group
            go(parent)
            reveal(child)
        } else if group != Layout.home { go(Layout.home) }
        else { hide() }
    }

    func navigate(_ by: Int) {
        let list = items
        guard !list.isEmpty else { return }
        let index = selection.flatMap { list.firstIndex(of: $0) }
        var next = max(0, min(list.count - 1, index.map { $0 + by } ?? page * pageSize))
        let step = index == nil || by >= 0 ? 1 : -1
        while list.indices.contains(next), Layout.isGap(list[next]) { next += step }
        guard list.indices.contains(next) else { return }
        page = next / pageSize
        selection = list[next]
    }

    private func reveal(_ item: String) {
        guard let index = items.firstIndex(of: item) else { selection = nil; return }
        page = index / pageSize
        selection = item
    }

    func activate(_ item: String?) {
        guard let id = item ?? grid.first(where: { !Layout.isGap($0) }), !busy, !modal else { return }
        if layout.titles[id] != nil { go(id); return }
        guard let app = apps[id] else { return }
        busy = true
        open(app) { [weak self] success in
            guard let self else { return }
            self.busy = false
            if success {
                self.hide()
                self.reset()
            } else {
                self.notice = Notice(key: .launchFailed, context: app.name)
            }
        }
    }

    @discardableResult
    private func commit(record: Bool = true, _ edit: (inout Layout) throws -> Void) -> Bool {
        guard !readOnly else { return false }
        do {
            var next = layout
            try edit(&next)
            if next != layout {
                try store.save(next)
                if record {
                    previous.append(layout)
                    if previous.count > 30 { previous.removeFirst() }
                    following.removeAll()
                }
            }
            marked = []
            layout = next
            updateSearchResults()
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
        begin(.create(parent: canArrange ? group : Layout.home, items: orderedSelection))
    }

    func begin(_ action: FolderAction) {
        guard !readOnly, !showingSettings else { return }
        notice = nil
        editing = action
        decoration = FolderStyle()
        switch action {
        case .create: draft = ""
        case .rename(let id), .dissolve(let id):
            draft = label(id)
            decoration = layout.styles?[id] ?? FolderStyle()
        case .namePage(let number): draft = layout.pages?[number] ?? ""
        }
    }

    func cancel() {
        editing = nil
        draft = ""
        if !locked { notice = nil }
    }

    func submit() {
        guard let action = editing else { return }
        let name = draft
        var newID: String?
        let saved = commit { next in
            switch action {
            case .create(let parent, let items):
                let id = try next.create(name, in: parent, items: items)
                next.decorate(id, decoration)
                newID = id
            case .namePage(let number): try next.namePage(number, name)
            case .rename(let id):
                try next.rename(id, to: name)
                next.decorate(id, decoration)
            case .dissolve(let id): try next.dissolve(id)
            }
        }
        if saved {
            cancel()
            if case .namePage(let number) = action {
                go(Layout.home)
                showPage(number)
            }
            if let newID, let parent = layout.parent(of: newID) {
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

    func shift(_ distance: Int) {
        guard canArrange, let id = selection, let index = items.firstIndex(of: id),
              items.indices.contains(index + distance) else { return }
        let adjacent = items[index + distance]
        move(id, into: group, at: distance > 0 ? .after(adjacent) : .before(adjacent))
    }

    func drop(_ item: String, on target: Destination) {
        hovering = nil
        guard !readOnly, !modal, layout.parent(of: item) != nil else { return }
        let ids = batch(item)
        switch target {
        case .slot(let slot):
            guard canArrange else { return }
            if commit({ try $0.place(ids, in: group, at: slot, visible: items) }) { reveal(item) }
        case .group(let folder):
            guard layout.parent(of: item) != folder else { return }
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
            let remaining = items.filter { !ids.contains($0) }
            let slot = number * pageSize
            if !remaining.indices.contains(slot) || (items.indices.contains(slot) && Layout.isGap(items[slot])) {
                drop(item, on: .slot(slot))
            } else {
                move(item, into: group, at: .before(remaining[slot]))
            }
        }
    }
}


extension Session {
    func batch(_ id: String) -> [String] {
        marked.contains(id) ? orderedSelection : [id]
    }

    func clearSelection() { marked = []; selection = nil }

    func mark(_ id: String, range: Bool = false) {
        guard !readOnly, !modal, !Layout.isGap(id) else { return }
        let current = items
        guard let end = current.firstIndex(of: id) else { return }
        if range, let selection, let start = current.firstIndex(of: selection) {
            marked.formUnion(current[min(start, end)...max(start, end)].filter { !Layout.isGap($0) })
        } else if !marked.insert(id).inserted {
            marked.remove(id)
        }
        selection = marked.contains(id) ? id : orderedSelection.last
    }

    func locate(_ id: String) {
        guard let parent = layout.parent(of: id) else { return }
        go(parent)
        reveal(id)
    }

    func pin(_ id: String) { _ = commit { $0.pin(id) } }
    func insertSpace(before id: String) { _ = commit { $0.insertSpace(before: id) } }
    func removeSpace(_ id: String) { _ = commit { $0.removeSpace(id) } }
    func pack() { _ = commit { $0.pack(group) } }
    func removePageTitle() { _ = commit { try $0.namePage(page, nil) } }

    func history(redo: Bool) {
        guard !modal, !readOnly, let next = redo ? following.last : previous.last else { return }
        let original = layout
        guard commit(record: false, { $0 = next }) else { return }
        if redo { following.removeLast(); previous.append(original) }
        else { previous.removeLast(); following.append(original) }
    }

    @discardableResult
    func restore(_ data: Data) -> Bool {
        guard !readOnly else { return false }
        do {
            let restored = try Layout.restoring(data, apps: sorted)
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
        busy = true
        openDocuments(urls, app) { [weak self] success in
            guard let self else { return }
            self.busy = false
            if success { self.hide(); self.reset() }
            else { self.notice = Notice(key: .dropFailed, context: app.name) }
        }
        return true
    }
}

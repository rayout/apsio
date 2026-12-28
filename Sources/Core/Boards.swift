import Foundation

/// A shortcut never owns the application and never changes its place in Layout.
struct BoardApp: Codable, Equatable {
    let pathID: String
    let bundle: String

    init(_ app: Installed) {
        pathID = app.id
        bundle = app.bundle
    }

    func resolve(in apps: [String: Installed]) -> Installed? {
        if let app = apps[pathID], app.bundle == bundle { return app }
        // Only follow an app after a move when there is exactly one possible match.
        guard !bundle.isEmpty else { return nil }
        var result: Installed?
        for app in apps.values where app.bundle == bundle {
            if result != nil { return nil }
            result = app
        }
        return result
    }

    var fallback: String {
        URL(fileURLWithPath: String(pathID.dropFirst(4))).deletingPathExtension().lastPathComponent
    }
}

struct BoardSite: Codable, Equatable {
    var name: String
    var address: String
    var picture: FolderPicture?

    static func url(_ input: String) -> URL? {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, raw.utf8.count <= 4096,
              raw.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              !raw.contains("\\"), !raw.hasPrefix("/") else { return nil }
        let explicit = raw.lowercased().hasPrefix("http://") || raw.lowercased().hasPrefix("https://")
        if !explicit {
            let authority = raw.prefix { !"/?#".contains($0) }
            if let colon = authority.firstIndex(of: ":"), !authority.hasPrefix("[") {
                let name = authority[..<colon]
                guard name.contains(".") || name.lowercased() == "localhost" else { return nil }
            }
        }
        let text = explicit ? raw : "https://" + raw
        guard let components = URLComponents(string: text),
              ["https", "http"].contains(components.scheme?.lowercased() ?? ""),
              components.user == nil, components.password == nil,
              let domain = components.host, !domain.isEmpty,
              !domain.hasPrefix("."), !domain.contains(".."),
              domain.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              domain.rangeOfCharacter(from: CharacterSet(charactersIn: "/@?#%\\")) == nil,
              components.port.map({ (1...65535).contains($0) }) ?? true,
              let url = components.url, url.host != nil, url.absoluteString.utf8.count <= 4096 else { return nil }
        return url
    }

    static func domain(_ url: URL) -> String {
        let host = url.host(percentEncoded: false) ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    init(name: String, address: String, picture: FolderPicture? = nil) throws {
        guard let url = Self.url(address) else { throw Issue(.boardInvalidURL) }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = title.isEmpty ? String(Self.domain(url).prefix(64)) : title
        self.address = url.absoluteString
        self.picture = picture
    }
}

struct BoardItem: Codable, Equatable, Identifiable {
    enum Target: Codable, Equatable {
        case app(BoardApp)
        case site(BoardSite)
    }

    var id = UUID()
    var target: Target
    var searchID: String { "site:" + id.uuidString }
}

struct BoardGroup: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String?
    var items: [BoardItem] = []

    func contains(_ app: Installed, in catalog: [String: Installed]) -> Bool {
        items.contains { item in
            guard case .app(let reference) = item.target else { return false }
            return reference.resolve(in: catalog)?.id == app.id
        }
    }

    func checkApp(_ item: BoardItem, in catalog: [String: Installed]) throws {
        if case .app(let reference) = item.target, let app = reference.resolve(in: catalog),
           contains(app, in: catalog) { throw Issue(.boardDuplicate) }
    }
}

enum BoardWidget: String, Codable, CaseIterable {
    // The full calendar keeps the original week identifier so existing
    // pages show it in place and remain readable by earlier releases.
    case clock, week, note, disks, folders

    var title: Phrase {
        switch self {
        case .clock: return .boardClock
        case .week: return .boardWeek
        case .note: return .boardNote
        case .disks: return .boardDisks
        case .folders: return .folderWidget
        }
    }
}

struct BoardPage: Codable, Equatable, Identifiable {
    static let maxNoteLength = 500

    var id = UUID()
    var name: String?
    // Keep the 0.6 widget array readable if the user reopens an older copy of
    // Apsio. Extras use a separate optional position, never a new required key.
    private var widgetKeys: [String] = []
    private var diskPosition: Int?
    private var folderPosition: Int?
    // Absent on existing pages. Size is a per-page choice shared by all cards.
    var compactWidgets: Bool?
    var usesCompactWidgets: Bool { compactWidgets == true }
    var preferredDisk: String?
    // Keep absolute paths private to the page. Unset slots follow the current
    // user's standard directories. No filesystem reads during page rendering.
    private(set) var folderPaths: [String?]?
    var note = ""
    var groups = [BoardGroup()]
    private enum CodingKeys: String, CodingKey {
        case id, name, widgetKeys = "widgets", diskPosition, preferredDisk, folderPosition, folderPaths, note, groups, compactWidgets
    }

    init(id: UUID = UUID(), name: String? = nil, widgets: [BoardWidget] = [.clock, .week, .note]) {
        self.id = id
        self.name = name
        self.widgets = widgets
    }

    var widgets: [BoardWidget] {
        get {
            var list = widgetKeys.compactMap(BoardWidget.init(rawValue:))
            if let diskPosition { list.insert(.disks, at: min(max(0, diskPosition), list.count)) }
            if let folderPosition { list.insert(.folders, at: min(max(0, folderPosition), list.count)) }
            return list
        }
        set {
            folderPosition = newValue.firstIndex(of: .folders)
            let legacy = newValue.filter { $0 != .folders }
            diskPosition = legacy.firstIndex(of: .disks)
            // Round-trip unknown identifiers without showing empty cards or losing other widgets.
            let unknown = widgetKeys.enumerated().filter { BoardWidget(rawValue: $0.element) == nil }
            widgetKeys = legacy.filter { $0 != .disks }.map(\.rawValue)
            for (index, key) in unknown { widgetKeys.insert(key, at: min(index, widgetKeys.count)) }
        }
    }

    static let standardFolders = [URL.downloadsDirectory, URL.desktopDirectory, URL.documentsDirectory]

    var folderURLs: [URL] {
        Self.standardFolders.enumerated().map { index, fallback in
            guard let paths = folderPaths, paths.indices.contains(index), let path = paths[index] else { return fallback }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
    }

    private static func validPath(_ path: String) -> Bool {
        path.hasPrefix("/") && !path.hasPrefix("//") && path.utf8.count <= 4096 &&
        !path.utf8.contains(0) && !path.split(separator: "/").contains(where: { $0 == ".." || $0 == "." })
    }

    mutating func setFolder(_ url: URL, at index: Int) throws {
        guard Self.standardFolders.indices.contains(index), url.isFileURL,
              url.host == nil || url.host == "" || url.host == "localhost",
              Self.validPath(url.path) else { throw Issue(.missingFolder) }
        let paths = folderURLs.map(\.path)
        if paths[index] == url.path { return }
        guard !paths.contains(url.path) else { throw Issue(.duplicateFolder) }
        var saved = folderPaths ?? Array(repeating: nil, count: paths.count)
        saved[index] = Self.standardFolders[index].path == url.path ? nil : url.path
        folderPaths = saved.allSatisfy { $0 == nil } ? nil : saved
    }

    mutating func resetFolders() { folderPaths = nil }

    var validWidgets: Bool {
        (folderPaths.map { $0.count == Self.standardFolders.count && $0.compactMap { $0 }.allSatisfy(Self.validPath) } ?? true) &&
        widgetKeys.count <= 64 && widgetKeys.allSatisfy { !$0.isEmpty && $0.utf8.count <= 128 } &&
        Set(widgetKeys).count == widgetKeys.count && Set(widgets).count == widgets.count &&
        (diskPosition.map { (0...widgetKeys.count).contains($0) } ?? true) &&
        (folderPosition.map { (0...(widgetKeys.count + (diskPosition == nil ? 0 : 1))).contains($0) } ?? true) &&
        (preferredDisk.map { !$0.isEmpty && $0.utf8.count <= 256 } ?? true)
    }

    var shortcuts: [BoardItem] { groups.flatMap(\.items) }
    var hasHomeGroups: Bool { groups.count > 1 || groups.first?.name != nil || groups.first?.items.isEmpty == false }
    var hasHomeContent: Bool { !widgets.isEmpty || hasHomeGroups }

    func groupIndex(_ id: UUID) throws -> Int {
        guard let i = groups.firstIndex(where: { $0.id == id }) else { throw Issue(.layoutChanged) }
        return i
    }

    mutating func add(_ item: BoardItem, to group: UUID, catalog: [String: Installed] = [:]) throws {
        let index = try groupIndex(group)
        try groups[index].checkApp(item, in: catalog)
        groups[index].items.append(item)
    }

    func lastRow(columns: Int) -> [BoardItem] {
        guard let items = groups.last(where: { !$0.items.isEmpty })?.items else { return [] }
        return Array(items.suffix((items.count - 1) % columns + 1))
    }

    func nextShortcut(_ current: UUID?, by step: Int, columns: Int) -> UUID? {
        let rows = groups.flatMap { group in
            stride(from: 0, to: group.items.count, by: columns).map {
                Array(group.items[$0..<min($0 + columns, group.items.count)])
            }
        }
        let items = rows.flatMap { $0 }
        guard let current, let i = items.firstIndex(where: { $0.id == current }) else { return items.first?.id }
        if abs(step) == 1 { return items[min(items.count - 1, max(0, i + step))].id }
        guard let row = rows.firstIndex(where: { $0.contains { $0.id == current } }),
              let column = rows[row].firstIndex(where: { $0.id == current }) else { return nil }
        let next = row + step.signum()
        guard rows.indices.contains(next) else { return current }
        return rows[next][min(column, rows[next].count - 1)].id
    }
}

/// A distinct, opt-in file keeps personal notes and links out of shared grid backups.
struct BoardBook: Codable, Equatable {
    var version = 1
    var pages = [BoardPage()]
    var start: UUID?

    static let maxBytes = 8_000_000

    func validate(home: Bool = false) throws {
        guard version == 1, !pages.isEmpty,
              start == nil || pages.contains(where: { $0.id == start }) else { throw Issue(.boardUnreadable) }
        guard pages.count <= (home ? 1000 : 64) else { throw Issue(.boardLimit) }
        if home, start != nil { throw Issue(.boardUnreadable) }
        var ids = Set<UUID>()
        func checkName(_ name: String?) throws {
            if let name, name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                name.count > 64 || name.rangeOfCharacter(from: .newlines) != nil { throw Issue(.boardNameError) }
        }
        for page in pages {
            try checkName(page.name)
            guard ids.insert(page.id).inserted, !page.groups.isEmpty, page.validWidgets else {
                throw Issue(.boardUnreadable)
            }
            guard page.groups.count <= 64 else { throw Issue(.boardLimit) }
            guard page.note.count <= BoardPage.maxNoteLength else { throw Issue(.boardNoteLimit) }
            for group in page.groups {
                try checkName(group.name)
                guard ids.insert(group.id).inserted else { throw Issue(.boardUnreadable) }
                guard group.items.count <= 256 else { throw Issue(.boardLimit) }
                var targets = Set<String>()
                for item in group.items {
                    guard ids.insert(item.id).inserted else { throw Issue(.boardUnreadable) }
                    let key: String
                    switch item.target {
                    case .app(let app):
                        guard app.pathID.hasPrefix("app:/"), app.pathID.lowercased().hasSuffix(".app"),
                              app.pathID.utf8.count <= 8192, app.bundle.utf8.count <= 1024
                        else { throw Issue(.boardUnreadable) }
                        key = app.pathID
                    case .site(let site):
                        try checkName(site.name)
                        guard let url = BoardSite.url(site.address), url.absoluteString == site.address else {
                            throw Issue(.boardInvalidURL)
                        }
                        key = site.address
                    }
                    guard targets.insert(key).inserted else { throw Issue(.boardDuplicate) }
                }
            }
        }
    }

    func position(of id: UUID) throws -> (page: Int, group: Int, item: Int) {
        for (p, page) in pages.enumerated() {
            for (g, group) in page.groups.enumerated() {
                if let i = group.items.firstIndex(where: { $0.id == id }) { return (p, g, i) }
            }
        }
        throw Issue(.layoutChanged)
    }

    mutating func move(_ id: UUID, to target: UUID, before anchor: UUID? = nil, catalog: [String: Installed]) throws {
        let from = try position(of: id)
        guard let p = pages.firstIndex(where: { $0.groups.contains { $0.id == target } }) else {
            throw Issue(.layoutChanged)
        }
        let g = try pages[p].groupIndex(target)
        guard anchor != id else { return }
        let sameGroup = from.page == p && from.group == g
        let item = pages[from.page].groups[from.group].items[from.item]
        if !sameGroup { try pages[p].groups[g].checkApp(item, in: catalog) }
        let items = pages[p].groups[g].items
        var insertion = items.count
        if let anchor {
            guard let i = items.firstIndex(where: { $0.id == anchor }) else { throw Issue(.layoutChanged) }
            insertion = i
        }
        if sameGroup && from.item < insertion { insertion -= 1 }
        pages[from.page].groups[from.group].items.remove(at: from.item)
        pages[p].groups[g].items.insert(item, at: insertion)
    }
}

extension Store {
    var boardsFile: URL { directory.appendingPathComponent("boards.json") }

    var homeFile: URL { directory.appendingPathComponent("home.json") }

    func loadBoards(home: Bool = false) throws -> BoardBook {
        let url = home ? homeFile : boardsFile
        guard FileManager.default.fileExists(atPath: url.path) else {
            return home ? BoardBook(pages: [BoardPage(widgets: [])]) : BoardBook()
        }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let bytes = try file.read(upToCount: BoardBook.maxBytes + 1), bytes.count <= BoardBook.maxBytes else {
            throw Issue(.boardUnreadable)
        }
        let book = try JSONDecoder().decode(BoardBook.self, from: bytes)
        try book.validate(home: home)
        return book
    }

    func saveBoards(_ book: BoardBook, home: Bool = false) throws {
        try book.validate(home: home)
        let bytes = try JSONEncoder().encode(book)
        guard bytes.count <= BoardBook.maxBytes else { throw Issue(.boardLimit) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try bytes.write(to: home ? homeFile : boardsFile, options: .atomic)
    }
}

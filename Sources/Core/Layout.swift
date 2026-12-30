import Foundation

struct Issue: LocalizedError {
    let key: Phrase?
    let message: String
    init(_ message: String) { self.message = message; key = nil }
    init(_ key: Phrase) { self.key = key; message = key.rawValue }
    var errorDescription: String? { message }
}

enum Accent: String, CaseIterable, Codable {
    case honey, lilac, sea, coral, sky, rose, lime
}

struct Layout: Codable, Equatable {
    static let home = "home", rare = "rare"
    static let backupByteLimit = 16_000_000
    private(set) var version = 1
    private(set) var favorites: [String]?
    private(set) var aliases: [String: [String]]?
    var gridWidgets: [GridWidget]?
    private(set) var pages: [Int: String]?
    // Row captions are independent of app IDs and slots, including on restore.
    // An absolute row can move to another page when the grid height changes.
    private(set) var rowTitles: [String: [Int: String]]?
    private(set) var styles: [String: FolderStyle]?
    private(set) var customUtilitiesTitle: Bool?
    private(set) var contents: [String: [String]] = [home: [], rare: []]
    private(set) var titles: [String: String] = [:]
    private(set) var identifiers: [String: String] = [:]

    static func initial(_ apps: [Installed]) -> Layout {
        var layout = Layout()
        let first = ["Safari", "Messages", "Mail", "Calendar", "Notes", "Photos", "Music",
                     "App Store", "Digital Color Meter", "Grapher", "Screenshot",
                     "Calculator", "Terminal", "System Settings", "Finder"]
        var remaining = apps
        func take(_ name: String, to parent: String) {
            if let index = remaining.firstIndex(where: { $0.englishName == name && $0.bundle.hasPrefix("com.apple.") }) {
                layout.contents[parent]!.append(remaining.remove(at: index).id)
            }
        }
        for name in first { take(name, to: home) }
        let tools = remaining.filter { $0.id.hasPrefix("app:/System/Applications/Utilities/") }
        if !tools.isEmpty {
            let id = "folder:utilities"
            layout.titles[id] = "Утилиты"
            layout.contents[id] = tools.map(\.id)
            layout.contents[home]!.append(id)
        }
        let grouped = Set(tools.map(\.id))
        layout.contents[home]!.append(contentsOf: remaining.lazy.map(\.id).filter { !grouped.contains($0) })
        layout.identifiers = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0.bundle) })
        return layout
    }

    // Missing apps keep their places. Transfer a moved bundle only if both sides are unambiguous.
    mutating func reconcile(_ apps: [Installed]) {
        let old = Dictionary(grouping: identifiers.keys, by: { identifiers[$0]! })
        let available = Dictionary(grouping: apps, by: \.bundle)
        let current = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0.bundle) })
        var destinations = [String: String]()
        var next = [String: String]()
        for (id, bundle) in identifiers {
            let destination: String
            if current[id] == bundle {
                destination = id
            } else if old[bundle]?.count == 1, let matches = available[bundle], matches.count == 1 {
                destination = matches[0].id
            } else if current[id] == nil {
                destination = id
            } else {
                continue
            }
            destinations[id] = destination
            next[destination] = bundle
        }
        // Remap in a single pass so swaps and reuse of a path cannot transfer the old slot to another app.
        contents = contents.mapValues { list in
            list.compactMap { titles[$0] != nil || Self.isGap($0) ? $0 : destinations[$0] }
        }
        for app in apps where next[app.id] == nil {
            contents[Self.home]!.append(app.id)
            next[app.id] = app.bundle
        }
        favorites = favorites?.compactMap { destinations[$0] }
        remapAliases(destinations, keepingUnknown: false)
        identifiers = next
    }

    func validate() throws {
        let error = Issue(.badLayout)
        let roots: Set = [Self.home, Self.rare]
        guard version == 1, Set(contents.keys) == Set(titles.keys).union(roots),
              titles.allSatisfy({ $0.key.hasPrefix("folder:") && !$0.value.isEmpty }),
              identifiers.keys.allSatisfy({ $0.hasPrefix("app:") }) else { throw error }
        let pinned = favorites ?? []
        guard Set(pinned).count == pinned.count, pinned.allSatisfy({ identifiers[$0] != nil }),
              (styles ?? [:]).allSatisfy({ titles[$0.key] != nil && $0.value.valid }),
              (pages ?? [:]).allSatisfy({ (0..<1000).contains($0.key) && !$0.value.isEmpty && $0.value.count <= 50 })
        else { throw error }
        let widgets = gridWidgets ?? []
        guard widgets.count <= GridWidget.limit, Set(widgets.map(\.id)).count == widgets.count,
              widgets.allSatisfy(\.valid),
              (aliases ?? [:]).allSatisfy({ id, names in
                  identifiers[id] != nil && names.count <= 12 && names.allSatisfy(Self.validAlias)
              })
        else { throw error }
        for (group, captions) in rowTitles ?? [:] {
            guard contents[group] != nil, captions.allSatisfy({ row, name in
                Self.validDivider(row, name)
            }) else { throw error }
        }
        var pending = Array(roots), seen = Set<String>(), gaps = 0
        while let node = pending.popLast() {
            guard seen.insert(node).inserted else { throw error }
            if let children = contents[node] { pending.append(contentsOf: children) }
            else if Self.isGap(node) { gaps += 1 }
            else if identifiers[node] == nil { throw error }
        }
        guard seen.count == contents.count + identifiers.count + gaps else { throw error }
    }

    func parent(of item: String) -> String? { contents.first { $0.value.contains(item) }?.key }

    func path(to item: String) -> [String] {
        var nodes = [item]
        while let parent = parent(of: nodes.last!), !nodes.contains(parent) { nodes.append(parent) }
        return nodes.reversed()
    }

    func title(_ id: String, strings: Strings = Strings(.ru)) -> String {
        if id == Self.home { return strings.text(.home) }
        if id == Self.rare { return strings.text(.rare) }
        if id == "folder:utilities", titles[id] == "Утилиты", customUtilitiesTitle != true {
            return strings.text(.utilities)
        }
        return titles[id] ?? ""
    }

    func canMove(_ item: String, to group: String) -> Bool {
        contents[group] != nil && parent(of: item) != nil && !path(to: group).contains(item)
    }

    enum Position { case first, last, before(String), after(String) }

    mutating func move(_ item: String, to group: String, at position: Position = .last) throws {
        guard canMove(item, to: group), let source = parent(of: item) else {
            throw Issue(.folderLoop)
        }
        var list = contents[group]!.filter { $0 != item }
        let index: Int
        switch position {
        case .first: index = 0
        case .last: index = list.count
        case .before(let other), .after(let other):
            if other == item { return }
            guard let location = list.firstIndex(of: other) else { throw Issue(.layoutChanged) }
            if case .after = position { index = location + 1 } else { index = location }
        }
        list.insert(item, at: index)
        contents[source]?.removeAll { $0 == item }
        contents[group] = list
    }

    @discardableResult
    mutating func create(_ name: String, in group: String, items: [String] = []) throws -> String {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw Issue(.missingName) }
        guard var list = contents[group], Set(items).count == items.count,
              items.allSatisfy({ canMove($0, to: group) }) else { throw Issue(.chooseAnother) }
        let id = "folder:" + UUID().uuidString
        let index = items.first.flatMap { list.firstIndex(of: $0) } ?? 0
        list.insert(id, at: index)
        contents[group] = list
        titles[id] = title
        contents[id] = []
        for item in items { try move(item, to: id) }
        return id
    }

    mutating func rename(_ folder: String, to name: String) throws {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard titles[folder] != nil, !title.isEmpty else { throw Issue(.missingName) }
        if folder == "folder:utilities" { customUtilitiesTitle = true }
        titles[folder] = title
    }

    mutating func dissolve(_ folder: String) throws {
        guard let section = parent(of: folder), let items = contents[folder],
              let index = contents[section]?.firstIndex(of: folder) else { throw Issue(.chooseFolder) }
        contents[section]?.replaceSubrange(index...index, with: items)
        contents.removeValue(forKey: folder)
        titles.removeValue(forKey: folder)
        styles?.removeValue(forKey: folder)
        rowTitles?.removeValue(forKey: folder)
        if rowTitles?.isEmpty == true { rowTitles = nil }
    }
}


extension Layout {
    static func isGap(_ value: String) -> Bool { value.hasPrefix("gap:") }
    private static func gap() -> String { "gap:" + UUID().uuidString }

    mutating func pin(_ item: String) {
        guard identifiers[item] != nil else { return }
        var values = favorites ?? []
        if values.contains(item) { values.removeAll { $0 == item } } else { values.append(item) }
        favorites = values.isEmpty ? nil : values
    }

    // Dropping is additive. A repeated drop must never toggle an existing pin.
    mutating func addFavorites(_ items: [String]) {
        var values = favorites ?? []
        var seen = Set(values)
        for id in items where identifiers[id] != nil && seen.insert(id).inserted {
            values.append(id)
        }
        favorites = values.isEmpty ? nil : values
    }

    // Both anchors are stable IDs. A missing app keeps its pin even while hidden.
    mutating func moveFavorite(_ id: String, relativeTo anchor: String, after: Bool) {
        guard id != anchor, var list = favorites, let source = list.firstIndex(of: id) else { return }
        list.remove(at: source)
        guard let index = list.firstIndex(of: anchor) else { return }
        list.insert(id, at: index + (after ? 1 : 0))
        favorites = list
    }

    mutating func namePage(_ number: Int, _ title: String?) throws {
        guard (0..<1000).contains(number) else { throw Issue(.badLayout) }
        var names = pages ?? [:]
        if let title {
            let name = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(50))
            guard !name.isEmpty else { throw Issue(.needsPageName) }
            names[number] = name
        } else {
            names.removeValue(forKey: number)
        }
        pages = names.isEmpty ? nil : names
    }

    private static func validDivider(_ row: Int, _ name: String) -> Bool {
        (0..<60_000).contains(row) && !name.isEmpty && name.count <= 50 &&
            name == name.trimmingCharacters(in: .whitespacesAndNewlines) &&
            name.rangeOfCharacter(from: .newlines) == nil
    }

    mutating func setDivider(_ title: String?, in group: String, above row: Int, replacing source: Int? = nil) throws {
        guard contents[group] != nil, (0..<60_000).contains(row) else { throw Issue(.badLayout) }
        var all = rowTitles ?? [:]
        var captions = all[group] ?? [:]
        if let title {
            let name = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(50))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard Self.validDivider(row, name) else { throw Issue(.dividerNeedsName) }
            if let source, source != row {
                guard captions[row] == nil else { throw Issue(.badLayout) }
                captions[source] = nil
            }
            captions[row] = name
        } else {
            captions[row] = nil
        }
        all[group] = captions.isEmpty ? nil : captions
        rowTitles = all.isEmpty ? nil : all
    }

    mutating func decorate(_ id: String, _ style: FolderStyle) throws {
        guard titles[id] != nil, styles?[id] != style else { return }
        var updated = styles ?? [:]
        updated[id] = style == FolderStyle() ? nil : style
        styles = updated.isEmpty ? nil : updated
        // Refuse the edit before committing a bitmap that would prevent a portable backup.
        if case .picture = style.artwork { _ = try backup() }
    }

    mutating func insertSpace(before item: String) {
        guard let group = parent(of: item), let slot = contents[group]?.firstIndex(of: item) else { return }
        contents[group]?.insert(Self.gap(), at: slot)
    }

    mutating func removeSpace(_ id: String) {
        guard Self.isGap(id), let group = parent(of: id) else { return }
        contents[group]?.removeAll { $0 == id }
    }

    mutating func pack(_ group: String) { contents[group]?.removeAll(where: Self.isGap) }

    // Work in visible coordinates. Missing apps keep their entries between visible slots.
    mutating func place(_ ids: [String], in group: String, at index: Int, visible: [String]) throws {
        guard index >= 0, index < 60_000, var list = contents[group], !ids.isEmpty,
              Set(ids).count == ids.count, ids.allSatisfy({ canMove($0, to: group) }) else {
            throw Issue(.layoutChanged)
        }
        let visibleSet = Set(visible)
        let slots = list.indices.filter { visibleSet.contains(list[$0]) }
        let unavailable = list.count - slots.count
        for item in ids {
            if let i = list.firstIndex(of: item) { list[i] = Self.gap() }
            else if let origin = parent(of: item) { contents[origin]?.removeAll { $0 == item } }
        }
        var next = index
        for id in ids {
            while next < slots.count && !Self.isGap(list[slots[next]]) { next += 1 }
            if next < slots.count { list[slots[next]] = id }
            else {
                while list.count < next + unavailable {
                    list.append(Self.gap())
                }
                list.append(id)
            }
            next += 1
        }
        while let last = list.last, Self.isGap(last) { list.removeLast() }
        contents[group] = list
    }

    mutating func moveBatch(_ ids: [String], to group: String, at position: Position) throws {
        guard !ids.isEmpty, Set(ids).count == ids.count, ids.allSatisfy({ canMove($0, to: group) })
        else { throw Issue(.folderLoop) }
        var ordered = ids
        switch position {
        case .first, .after: ordered.reverse()
        case .before, .last: break
        }
        for id in ordered { try move(id, to: group, at: position) }
    }

    private mutating func remap(_ mapping: [String: String]) {
        contents = contents.mapValues { $0.map { mapping[$0] ?? $0 } }
        favorites = favorites?.map { mapping[$0] ?? $0 }
        remapAliases(mapping, keepingUnknown: true)
        var result: [String: String] = [:]
        for (id, bundle) in identifiers { result[mapping[id] ?? id] = bundle }
        identifiers = result
    }

    // Keep application identifiers for portability, without exporting home-directory paths.
    func backup() throws -> Data {
        try validate()
        var copy = self
        // A portable layout can be shared. Keep the note's location and
        // identifier, but keep its contents on this Mac like the board notes.
        copy.gridWidgets = gridWidgets?.map { tile in
            var value = tile
            value.note = ""
            return value
        }
        var mapping: [String: String] = [:]
        for (index, id) in identifiers.keys.sorted().enumerated() {
            mapping[id] = "app:portable-\(index)"
        }
        copy.remap(mapping)
        try copy.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        let data = try encoder.encode(copy)
        guard data.count <= Self.backupByteLimit else { throw Issue(.largeLayout) }
        return data
    }

    static func restoring(_ data: Data, apps: [Installed]) throws -> Layout {
        guard data.count <= Self.backupByteLimit else { throw Issue(.badBackup) }
        var value = try JSONDecoder().decode(Layout.self, from: data)
        try value.validate()
        var available = Dictionary(grouping: apps, by: \.bundle)
        var mapping: [String: String] = [:]
        for id in value.identifiers.keys.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
            guard let bundle = value.identifiers[id], var matches = available[bundle], !matches.isEmpty else { continue }
            matches.sort { $0.id < $1.id }
            let index = matches.firstIndex(where: { $0.id == id }) ?? 0
            mapping[id] = matches.remove(at: index).id
            available[bundle] = matches
        }
        value.remap(mapping)
        try value.validate()
        value.reconcile(apps)
        try value.validate()
        return value
    }
}

extension Layout {
    static func validAlias(_ text: String) -> Bool {
        !text.isEmpty && text.count <= 50 && text.rangeOfCharacter(from: .controlCharacters) == nil &&
            text.rangeOfCharacter(from: .newlines) == nil && !text.contains(",")
    }

    mutating func setAliases(_ text: String, for id: String) throws {
        guard identifiers[id] != nil else { throw Issue(.layoutChanged) }
        var seen = Set<String>()
        let values = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        guard values.count <= 12 && values.allSatisfy(Self.validAlias) else { throw Issue(.aliasLimit) }
        var result = aliases ?? [:]
        result[id] = values.isEmpty ? nil : values
        aliases = result.isEmpty ? nil : result
    }

    private mutating func remapAliases(_ mapping: [String: String], keepingUnknown: Bool) {
        guard let existing = aliases else { return }
        var result: [String: [String]] = [:]
        for (key, names) in existing {
            if let destination = mapping[key] { result[destination] = names }
            else if keepingUnknown { result[key] = names }
        }
        aliases = result.isEmpty ? nil : result
    }
}

/// Independent of app IDs and real gaps. A cell coordinate belongs to one
/// Home page. Resizing changes only the projection, never the saved anchor.
struct GridWidget: Identifiable, Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case calendar, note, disk
        var width: Int { self == .disk ? 1 : 2 }
        var height: Int { self == .calendar ? 2 : 1 }
        var title: Phrase {
            switch self {
            case .calendar: return .tileCalendar
            case .note: return .tileNote
            case .disk: return .tileDisk
            }
        }
        var symbol: String {
            switch self {
            case .calendar: return "calendar"
            case .note: return "note.text"
            case .disk: return "internaldrive"
            }
        }
        var dimensions: String { "\(width)×\(height)" }
    }
    static let limit = 128
    var id = UUID()
    var kind: Kind
    var page: Int
    var row: Int
    var column: Int
    var note = ""
    var valid: Bool {
        (0..<1000).contains(page) && (0..<6).contains(row) && (0..<10).contains(column) &&
            note.count <= 280 && (kind == .note || note.isEmpty)
    }
}

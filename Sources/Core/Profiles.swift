import Foundation

/// The primary layout retains its original paths. New profiles use UUIDs only.
/// Names and optional Shortcuts links are never interpreted as file paths.
struct LayoutProfile: Codable, Equatable, Identifiable {
    static let primary = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
    var id = UUID()
    var name: String?
    var linkID: UUID?

    #if WINDOW_TESTS
    private static let prefix = "apsio-window-tests://profile/"
    #else
    private static let prefix = "apsio://profile/"
    #endif
    var link: URL? { linkID.flatMap { URL(string: Self.prefix + $0.uuidString.lowercased()) } }

    static func token(_ url: URL) -> UUID? {
        guard let token = UUID(uuidString: url.lastPathComponent),
              url.absoluteString.lowercased() == prefix + token.uuidString.lowercased() else { return nil }
        return token
    }
}

struct ProfileLibrary: Codable, Equatable {
    var version = 1
    var entries: [LayoutProfile] = [LayoutProfile(id: LayoutProfile.primary)]
    var selected = LayoutProfile.primary
    var active: LayoutProfile { entries.first { $0.id == selected } ?? LayoutProfile(id: LayoutProfile.primary) }

    static func file(_ root: Store) -> URL { root.directory.appendingPathComponent("profiles.json") }
    static func destination(_ id: UUID, root: Store) -> Store {
        guard id != LayoutProfile.primary else { return root }
        return Store(directory: root.directory.appendingPathComponent("Profiles", isDirectory: true)
            .appendingPathComponent(id.uuidString, isDirectory: true))
    }

    static func read(from root: Store) throws -> Self {
        let path = file(root)
        guard FileManager.default.fileExists(atPath: path.path) else { return ProfileLibrary() }
        let file = try FileHandle(forReadingFrom: path)
        defer { try? file.close() }
        guard let bytes = try file.read(upToCount: 131_073), bytes.count <= 131_072 else { throw Issue(.profileError) }
        let value = try JSONDecoder().decode(Self.self, from: bytes)
        try value.validate()
        let current = destination(value.selected, root: root)
        guard value.selected == LayoutProfile.primary || FileManager.default.fileExists(atPath: current.file.path)
        else { throw Issue(.profileError) }
        return value
    }

    func validate() throws {
        let keys = entries.map(\.id)
        let links = entries.compactMap(\.linkID)
        guard version == 1, (1...32).contains(keys.count), keys.first == LayoutProfile.primary,
              Set(keys).count == keys.count, Set(links).count == links.count, keys.contains(selected)
        else { throw Issue(.profileError) }
        for item in entries {
            if item.id == LayoutProfile.primary && item.name == nil { continue }
            guard let name = item.name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  name.count <= 40, name.rangeOfCharacter(from: .controlCharacters) == nil,
                  name.rangeOfCharacter(from: .newlines) == nil else { throw Issue(.profileNameError) }
        }
    }

    func save(to root: Store) throws {
        try validate()
        try FileManager.default.createDirectory(at: root.directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(self)
        guard data.count <= 131_072 else { throw Issue(.profileError) }
        try data.write(to: Self.file(root), options: .atomic)
    }

    func resolve(_ url: URL) -> UUID? {
        guard let token = LayoutProfile.token(url) else { return nil }
        return entries.first { $0.linkID == token }?.id
    }
}

@MainActor
extension Session {
    func profileName(_ profile: LayoutProfile) -> String { profile.name ?? t(.profileMain) }

    @discardableResult
    private func profileChange(_ edit: (inout ProfileLibrary) throws -> Void) -> Bool {
        guard !profilesLocked, !busy, editing == nil, boardDraft == nil else { return false }
        do {
            var next = profiles
            try edit(&next)
            try next.validate()
            let target = ProfileLibrary.destination(next.selected, root: rootStore)
            let changed = next.selected != profiles.selected
            var nextLayout: Layout?
            var nextHome: BoardBook?
            var nextBoards: BoardBook?
            if changed {
                // Commit the selection only after every required file can be read.
                guard FileManager.default.fileExists(atPath: target.file.path) else { throw Issue(.profileError) }
                nextLayout = try target.load(sorted)
                if !preferences.hideHomeExtras { nextHome = try target.loadBoards(home: true) }
                if preferences.showBoards { nextBoards = try target.loadBoards() }
            }
            try next.save(to: rootStore)
            profiles = next
            if let nextLayout {
                applyProfile(target, layout: nextLayout, home: nextHome, boards: nextBoards)
            }
            profileIssue = nil
            return true
        } catch {
            profileIssue = (error as? Issue)?.key ?? .profileError
            if !showingSettings { notice = Notice(key: profileIssue ?? .profileError) }
            return false
        }
    }

    @discardableResult
    func selectProfile(_ id: UUID) -> Bool {
        guard profiles.entries.contains(where: { $0.id == id }) else { return false }
        if profiles.selected == id { return true }
        return profileChange { $0.selected = id }
    }

    func activateProfileLink(_ url: URL) {
        guard let id = profiles.resolve(url) else { return }
        if modal || busy || hovering != nil || presentingCalendar || defersProfileChange() {
            deferredProfileLink = url
            return
        }
        deferredProfileLink = nil
        selectProfile(id)
    }

    func applyDeferredProfile() {
        guard let url = deferredProfileLink else { return }
        deferredProfileLink = nil
        activateProfileLink(url)
    }

    @discardableResult
    func saveProfile(_ name: String, editing id: UUID? = nil, duplicate: Bool = true) -> Bool {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !readOnly else { return false }
        var newDirectory: URL?
        let saved = profileChange { library in
            guard !library.entries.contains(where: {
                $0.id != id && profileName($0).localizedCaseInsensitiveCompare(title) == .orderedSame
            }) else { throw Issue(.profileNameError) }
            if let id {
                guard let index = library.entries.firstIndex(where: { $0.id == id }) else { throw Issue(.profileError) }
                library.entries[index].name = title
                return
            }
            let entry = LayoutProfile(name: title)
            library.entries.append(entry)
            library.selected = entry.id
            try library.validate()
            let target = ProfileLibrary.destination(entry.id, root: rootStore)
            let manager = FileManager.default
            try manager.createDirectory(at: target.directory.deletingLastPathComponent(), withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
            try manager.createDirectory(at: target.directory, withIntermediateDirectories: false,
                                        attributes: [.posixPermissions: 0o700])
            newDirectory = target.directory
            try target.save(duplicate ? layout : Layout.initial(sorted))
            if duplicate {
                for home in [true, false] {
                    if FileManager.default.fileExists(atPath: (home ? store.homeFile : store.boardsFile).path) {
                        try target.saveBoards(store.loadBoards(home: home), home: home)
                    }
                }
            }
        }
        // A failed copy must not leave an unlisted folder containing personal
        // notes. Only a directory freshly created by this call can be removed.
        if !saved, let newDirectory { try? FileManager.default.removeItem(at: newDirectory) }
        return saved
    }

    func enableProfileLink(_ enabled: Bool, for id: UUID) {
        profileChange { library in
            guard let index = library.entries.firstIndex(where: { $0.id == id }) else { throw Issue(.profileError) }
            library.entries[index].linkID = enabled ? UUID() : nil
        }
    }

    func trashProfile(_ id: UUID) {
        guard !readOnly, id != LayoutProfile.primary, id != profiles.selected,
              profiles.entries.contains(where: { $0.id == id }) else { return }
        let previous = profiles
        guard profileChange({ $0.entries.removeAll { $0.id == id } }) else { return }
        let location = ProfileLibrary.destination(id, root: rootStore)
        do {
            try FileManager.default.trashItem(at: location.directory, resultingItemURL: nil)
        } catch {
            profileChange { $0 = previous }
            profileIssue = .profileError
        }
    }
}

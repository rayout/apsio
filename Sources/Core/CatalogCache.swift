import Foundation

/// A disposable first frame. The saved layout is authoritative for identity and
/// placement. Spotlight usage dates, icons, launches and documents stay out of it.
struct CatalogCache: Sendable {
    static let standard = CatalogCache(directory: URL.cachesDirectory
        .appendingPathComponent("local.projectresume.launcher", isDirectory: true))

    let directory: URL
    var file: URL { directory.appendingPathComponent("catalog-v1.json") }
    private static let limit = 8 * 1024 * 1024
    private static let writer = DispatchQueue(label: "Apsio.catalog-cache", qos: .utility)

    struct Start: Sendable {
        let apps: [Installed]
        let previewLayout: Layout?
    }

    private struct Entry: Codable {
        let path: String
        let bundle: String
        let name: String
        let names: [String: String]
    }

    private struct Snapshot: Codable {
        let version: Int
        let language: String
        let entries: [Entry]
    }

    func start(in store: Store, scan: () -> [Installed]) -> Start {
        if let preview = try? read(in: store) { return preview }
        return Start(apps: scan(), previewLayout: nil)
    }

    private func read(in store: Store) throws -> Start? {
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, (1...Self.limit).contains(size) else { return nil }
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        guard let data = try input.read(upToCount: Self.limit + 1), data.count == size else { return nil }
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
        guard snapshot.version == 1, snapshot.language == Language.system.resolved.rawValue,
              !snapshot.entries.isEmpty else { return nil }
        let layout = try store.readLayout()
        guard snapshot.entries.count <= layout.identifiers.count else { return nil }
        var seen = Set<String>()
        var apps = [Installed]()
        for entry in snapshot.entries {
            guard entry.path.hasPrefix("/"), !entry.path.contains("\0"),
                  !entry.name.isEmpty, !entry.bundle.isEmpty,
                  !entry.bundle.hasPrefix("local.projectresume.launcher") else { return nil }
            let url = URL(fileURLWithPath: entry.path, isDirectory: true)
            guard url.pathExtension.lowercased() == "app", url.standardizedFileURL.path == entry.path else { return nil }
            let item = Installed(url: url, bundle: entry.bundle, name: entry.name, names: entry.names)
            guard seen.insert(item.id).inserted, layout.identifiers[item.id] == item.bundle else { return nil }
            apps.append(item)
        }
        return Start(apps: apps, previewLayout: layout)
    }

    func save(_ apps: [Installed]) {
        guard !apps.isEmpty else { return }
        Self.writer.async {
            let entries = apps.map { Entry(path: $0.url.path, bundle: $0.bundle, name: $0.name, names: $0.names) }
            let snapshot = Snapshot(version: 1, language: Language.system.resolved.rawValue, entries: entries)
            guard let data = try? JSONEncoder().encode(snapshot), data.count <= Self.limit else { return }
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
                try data.write(to: file, options: .atomic)
            } catch {
                // Storage pressure or a read-only cache must never lock the launcher.
            }
        }
    }

    static func flush() { writer.sync {} }
}

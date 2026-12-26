import Foundation

struct Store {
    let directory: URL
    var file: URL { directory.appendingPathComponent("layout.json") }
    static let standard = Store(directory: URL.applicationSupportDirectory
        .appendingPathComponent("Apsio", isDirectory: true))

    func readLayout() throws -> Layout {
        let saved = try JSONDecoder().decode(Layout.self, from: Data(contentsOf: file))
        try saved.validate()
        return saved
    }

    func load(_ apps: [Installed]) throws -> Layout {
        if !FileManager.default.fileExists(atPath: file.path) {
            let first = Layout.initial(apps)
            try save(first)
            return first
        }
        let saved = try readLayout()
        var updated = saved
        updated.reconcile(apps)
        if updated != saved { try save(updated) }
        return updated
    }

    func save(_ layout: Layout) throws {
        try layout.validate()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(layout).write(to: file, options: .atomic)
    }
}
